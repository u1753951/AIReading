import SwiftUI
import BackgroundTasks

#if DEBUG
private struct OfflineTestFeed: ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        throw URLError(.notConnectedToInternet)
    }
}
#endif

@MainActor
enum AppSession {
    static var testing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITest") ||
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }
    static let store: ReadingStore = {
        #if DEBUG
        if testing {
            let file = Snapshot.path(named: "isolated-tests.json")
            if ProcessInfo.processInfo.arguments.contains("-CleanTest") { try? FileManager.default.removeItem(at: file) }
            let sidecar = file.appendingPathExtension("authors")
            if ProcessInfo.processInfo.arguments.contains("-CleanTest") { try? FileManager.default.removeItem(at: sidecar); try? FileManager.default.removeItem(at: file.appendingPathExtension("personal")) }
            if ProcessInfo.processInfo.arguments.contains("-SimulateOffline") {
                return ReadingStore(file: file, feeds: OfflineTestFeed(),
                                    people: PeopleStore(file: sidecar, service: AuthorClient(get: { _ in throw URLError(.notConnectedToInternet) })),
                                    personal: PersonalShelf(file: file.appendingPathExtension("personal"), get: { _ in throw URLError(.notConnectedToInternet) }))
            }
            return ReadingStore(file: file)
        }
        #endif
        return ReadingStore()
    }()
    static let refreshID = (Bundle.main.bundleIdentifier ?? "app.shidu.digest") + ".refresh"

    static func schedule(force: Bool = false, for target: ReadingStore? = nil) {
        let store = target ?? self.store
        guard store.library.subscriptionsActive, store.people.canRefresh || !store.personal.items.sources.isEmpty || !store.library.preferences.enabled.isEmpty else { return }
        store.background.submit(identifier: refreshID, now: Date(), force: force) {
            try BGTaskScheduler.shared.submit($0)
        }
    }

    static func resume() async {
        #if DEBUG
        // Only the isolated UI target may move the freshness check past midnight.
        if testing, ProcessInfo.processInfo.arguments.contains("-ResumeNextDay"), store.attempted {
            await store.activate(at: Date().addingTimeInterval(86_400))
            return
        }
        #endif
        await store.activate()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: AppSession.refreshID, using: .main) { task in
            Task { @MainActor in
                await BackgroundRefresh.handle(store: AppSession.store, schedule: {
                    AppSession.schedule(force: true)
                }, onExpiration: { cancel in
                    task.expirationHandler = cancel
                }, complete: { success in
                    task.setTaskCompleted(success: success)
                })
            }
        }
        AppSession.store.background.registered = registered
        return true
    }
}

@main
struct AIReadingApp: App {
    @Environment(\.scenePhase) private var phase
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = AppSession.store

    private var isUnitTest: Bool {
        AppSession.testing && !ProcessInfo.processInfo.arguments.contains("-UITest")
    }
    var body: some Scene {
        WindowGroup {
            if !isUnitTest {
                Group {
                    if store.library.subscriptionConsent == nil {
                        ConsentView()
                    } else {
                        RootView()
                    }
                }
                    .environmentObject(store)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .tint(.jade)
                    .task(id: phase) {
                        guard phase == .active else { return }
                        while !Task.isCancelled {
                            do { try await Task.sleep(for: .seconds(300)) } catch { return }
                            guard !Task.isCancelled else { return }
                            await store.activate()
                        }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                        if phase == .active { Task { await store.activate() } }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                        if phase == .active { Task { await store.activate() } }
                    }
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            guard !isUnitTest else { return }
            if phase == .active { Task { await AppSession.resume() } }
            if phase == .background { AppSession.schedule() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            DiscoverView()
                .tabItem { Label("发现", systemImage: "square.grid.2x2.fill") }.tag(0)
            ReadingListView()
                .tabItem { Label("清单", systemImage: "checklist") }.tag(1)
            GuideView()
                .tabItem { Label("智能整理", systemImage: "sparkles") }.tag(2)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }.tag(3)
        }
        .sheet(item: $store.selection) { item in
            StoryView(story: item)
                .environmentObject(store)
        }
        .overlay(alignment: .bottom) {
            if let banner = store.banner {
                Text(banner).font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal, 12)
                    .shadow(color: .black.opacity(0.1), radius: 9, y: 5)
                    .padding(.bottom, 82).allowsHitTesting(false).transition(.opacity)
                    .accessibilityIdentifier("toast")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let issue = store.storageIssue { Label(issue, systemImage: "exclamationmark.triangle.fill").font(.footnote).padding(8).foregroundStyle(.orange) }
        }
        .animation(.easeOut(duration: 0.18), value: store.banner)
    }
}
