import Foundation
import SwiftUI

struct Batch {
    var stories: [Story]
    var notice: String?
    var reused = false
}

// Keep the subscription key and its outcome together across the suspension.
// The key also identifies empty and failed responses with no article to inspect.
private struct FeedArrival {
    let key: String
    let result: Result<Batch, Error>
}

protocol ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch
}

enum Network {
    static let feeds: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 13
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    static func download(_ url: URL, timeout: Double = 8) async throws -> Data {
        try Task.checkCancellation()
        let request = URLRequest(url: url, timeoutInterval: timeout)
        let (data, response) = try await feeds.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https" else { throw FetchError.malformed }
        guard (200..<300).contains(http.statusCode) else { throw FetchError.badStatus(http.statusCode) }
        guard data.count <= 4_000_000 else { throw FetchError.oversized }
        try Task.checkCancellation()
        return data
    }
}

struct PublicFeed: ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        if source == .bili { return try await PersonalVideos.load() }
        guard let url = source.url else { throw FetchError.malformed }
        let data = try await Network.download(url)
        return Batch(stories: try RSSReader.parse(data, source: source))
    }
}

enum Snapshot {
    static func path(named file: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(file)
    }
    static func load(from url: URL) throws -> Library {
        guard FileManager.default.fileExists(atPath: url.path) else { return Library() }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: url))
    }
    static func save(_ value: Library, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@MainActor
final class ReadingStore: ObservableObject {
    @Published private(set) var library: Library
    @Published private(set) var refreshing = false
    @Published private(set) var storageIssue: String?
    @Published var background = BackgroundStatus()
    @Published var banner: String?
    @Published var selection: Story?
    @Published private(set) var discovery: [Story] = []
    @Published private(set) var attempted = false
    private var toastTask: Task<Void, Never>?
    private let file: URL
    let people: PeopleStore
    let personal: PersonalShelf
    private let feeds: ReadingFeed
    private var protectedSnapshot = false
    // The store owns a single in-flight request. Pull-to-refresh views can
    // disappear (or cancel their waiter) without cancelling a manual job.
    private var running: Task<Bool, Never>?
    private var requested = Set<Source>()
    private var checksAll = false
    private var wantsFeedback = false
    @Published private(set) var interrupted = false
    var retryWhenActive = false

    init(file: URL = Snapshot.path(named: "library-v1.json"), feeds: ReadingFeed = PublicFeed(), people: PeopleStore? = nil, personal: PersonalShelf? = nil) {
        self.personal = personal ?? PersonalShelf(file: file.appendingPathExtension("personal"))
        self.people = people ?? PeopleStore(file: file.appendingPathExtension("authors"))
        self.file = file
        self.feeds = feeds
        do {
            library = try Snapshot.load(from: file)
            library.pinExistingPlan(at: .now)
        } catch {
            library = Library()
            protectedSnapshot = true
            storageIssue = "本地资料暂时无法读取，原文件已保留。解锁手机后重新打开。"
        }
        self.people.connect(library.subscriptionsActive)
        self.personal.connect(library.subscriptionsActive)
        rebuildDiscovery()
    }

    private func persist() {
        guard !protectedSnapshot else { return }
        do {
            try Snapshot.save(library, to: file)
            storageIssue = nil
        } catch {
            storageIssue = "更改暂时无法保存，请检查本机剩余空间。"
        }
    }

    private func rebuildDiscovery() {
        // Keep long reading histories out of the ranking loop while preserving each source.
        let now = Date()
        let bySource = Dictionary(grouping: library.enabledStories.filter { $0.published <= now }, by: \.source)
        let items = bySource.values.flatMap { group in
            group.sorted { $0.published > $1.published }.prefix(40)
        }
        discovery = Curator.order(items, library.preferences, now: now, count: items.count)
    }

    var failures: Int {
        library.preferences.enabled.filter { library.statusFor($0).failed }.count
    }
    var notices: Int {
        library.preferences.enabled.filter { library.statusFor($0).notice != nil }.count
    }
    var cachedOnly: Bool {
        !library.preferences.enabled.isEmpty && failures == library.preferences.enabled.count
    }
    var statusTitle: String {
        if !library.subscriptionsActive { return "本机手册" }
        let enabled = library.preferences.enabled
        if enabled.isEmpty { return "订阅已暂停" }
        if refreshing { return "正在更新" }
        if interrupted { return "检查中断" }
        guard let success = library.lastSuccess else { return attempted ? "更新失败" : "准备更新" }
        if cachedOnly { return library.enabledStories.isEmpty ? "更新失败" : "缓存 · " + success.brief() }
        if failures > 0 { return "\(failures) 个源失败" }
        if notices > 0 { return "部分更新" }
        return success.brief() + " 更新"
    }

    var listStatus: String {
        guard library.subscriptionsActive, !refreshing, !interrupted, !library.preferences.enabled.isEmpty,
              let report = library.lastReport else { return statusTitle }
        let stamp = Calendar.current.isDateInToday(report.finished) ? report.finished.display("HH:mm:ss") : report.finished.display("MM/dd HH:mm")
        if cachedOnly {
            return library.enabledStories.isEmpty ? stamp + " · 更新失败，无缓存" : "缓存 · " + stamp + " 检查失败"
        }
        if failures > 0 || notices > 0 { return stamp + " · " + statusTitle }
        return stamp + (report.added == 0 ? " · 暂无新增" : " · 新增 \(report.added) 条")
    }

    func notify(_ text: String) {
        toastTask?.cancel()
        banner = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.banner = nil }
        }
    }

    // First launch may preview a feed while slower requests are still running.
    // An explicit user action preserves this article even if syncing stops.
    private func retainPreview(_ item: Story) {
        if library.stories[item.id] == nil { library.stories[item.id] = item }
    }

    func queue(_ item: Story, quietly: Bool = false) {
        retainPreview(item)
        library.toggleList(item, at: .now)
        persist()
        if !quietly { notify(library.mark(item).inList ? "已加入今日清单" : "已移出清单") }
    }
    func later(_ item: Story, quietly: Bool = false) {
        retainPreview(item)
        library.toggleLater(item, at: .now)
        persist()
        if !quietly { notify(library.mark(item).later == nil ? "已移出稍后" : "已移到稍后") }
    }
    func read(_ item: Story) {
        retainPreview(item)
        library.toggleRead(item, at: .now)
        persist()
    }
    func save(_ item: Story) {
        retainPreview(item)
        library.toggleSave(item, at: .now)
        persist()
    }

    func update(_ preferences: Preferences) {
        guard preferences != library.preferences else { return }
        let activated = library.preferences.disabled.subtracting(preferences.disabled)
        library.preferences = preferences
        library.plan(at: .now, reselect: true)
        rebuildDiscovery()
        persist()
        if !activated.isEmpty { Task { await refresh(only: activated, origin: .subscriptions) } }
    }

    func chooseSubscriptions(_ enabled: Bool, includeAuthors: Bool = false) {
        guard !protectedSnapshot, library.subscriptionConsent != enabled else { return }
        let previous = library.subscriptionConsent
        if !enabled { running?.cancel() }
        library.subscriptionConsent = enabled
        people.connect(enabled)
        personal.connect(enabled)
        if enabled && includeAuthors { people.configure(articles: true, social: people.data.allowSocial) }
        if !enabled {
            for article in Handbook.articles { library.stories[article.id] = article }
            library.plan(at: .now)
        } else if previous == false {
            // Do not carry automatically chosen handbook articles into a fresh
            // online plan. Keep every explicit mark and all previous days.
            for item in library.unread where item.isLocal {
                if let date = library.mark(item).autoDay, Calendar.current.isDateInToday(date) {
                    library.marks[item.id]?.autoDay = nil
                    library.marks[item.id]?.autoRank = nil
                    library.marks[item.id]?.queued = nil
                }
            }
            library.plan(at: .now)
        }
        rebuildDiscovery()
        persist()
        if enabled {
            Task { await refresh(origin: .subscriptions) }
            Task { await people.refresh() }
            Task { await personal.refresh() }
        }
    }

    func eraseLocalData() async throws {
        guard !protectedSnapshot else { throw AssistantError.storage }
        if let job = running { job.cancel(); _ = await job.value }
        try people.erase()
        try personal.erase()
        try Vault.eraseAll()
        try Snapshot.save(Library(), to: file)
        selection = nil
        library = Library()
        attempted = false
        interrupted = false
        retryWhenActive = false
        storageIssue = nil
        banner = nil
        rebuildDiscovery()
        await Artwork.shared.removeAll()
    }

    func reselectToday() {
        library.plan(at: .now, reselect: true)
        persist()
        if storageIssue == nil { notify("已按当前偏好重新精选") }
    }

    func setConnection(_ connection: Connection?) {
        library.connection = connection
        persist()
    }

    func activate(at date: Date = Date()) async {
        guard library.subscriptionsActive else { return }
        async let news: Void = activateLibrary(at: date)
        async let authors = people.refresh(at: date)
        async let shelf = personal.refresh(at: date)
        _ = await (news, authors, shelf)
    }

    private func activateLibrary(at date: Date) async {
        guard !refreshing, library.subscriptionsActive, !library.preferences.enabled.isEmpty else { return }
        if !attempted || retryWhenActive || library.needsRefresh(date) {
            retryWhenActive = false
            await refresh()
        }
    }

    @discardableResult
    func refresh(only: Set<Source>? = nil, origin: RefreshOrigin = .automatic) async -> Bool {
        guard !Task.isCancelled else { return false }
        if protectedSnapshot {
            guard var restored = try? Snapshot.load(from: file) else { return false }
            restored.pinExistingPlan(at: .now)
            library = restored
            protectedSnapshot = false
        }
        guard library.subscriptionsActive else {
            if origin.manual { notify("自动联网已关闭，可在设置中开启订阅") }
            return false
        }
        let sources = library.preferences.enabled.filter { only?.contains($0) ?? true }
        guard !sources.isEmpty else {
            if origin.manual { notify("订阅已暂停") }
            return false
        }
        requested.formUnion(sources)
        checksAll = checksAll || only == nil
        wantsFeedback = wantsFeedback || origin.manual
        if let running {
            let completed = await running.value
            return completed && !Task.isCancelled
        }

        let job = Task { @MainActor in
            refreshing = true
            attempted = true
            interrupted = false
            toastTask?.cancel()
            banner = nil
            defer {
                requested.removeAll()
                wantsFeedback = false
                checksAll = false
                running = nil
                refreshing = false
            }
            return await self.collect(origin: origin)
        }
        running = job
        let completed: Bool
        if origin.manual {
            // SwiftUI can cancel the refreshable action on a redraw. Wait for
            // the actual request, regardless of this waiter's view lifetime.
            completed = await job.value
        } else {
            // The background expiration handler must still cancel its own job.
            completed = await withTaskCancellationHandler {
                await job.value
            } onCancel: { job.cancel() }
        }
        return completed && !Task.isCancelled
    }

    private func collect(origin: RefreshOrigin) async -> Bool {
        let feed = feeds
        let history = Array(library.stories.values)
        let firstLoad = discovery.isEmpty
        var results: [String: FeedArrival] = [:]
        var preview: [Story] = []
        // A newly enabled source can join a running request. Each source is
        // fetched at most once, even when a second control requests a refresh.
        while !Task.isCancelled {
            let batch = requested.filter { results[$0.id] == nil }
            if batch.isEmpty { break }
            await withTaskGroup(of: FeedArrival.self) { group in
                for source in batch {
                    let key = source.rawValue
                    if source == .bili && feed is PublicFeed,
                       let next = library.statusFor(source).nextCheck, next > .now {
                        let previous = library.statusFor(source)
                        results[key] = FeedArrival(key: key, result: .success(Batch(stories: [], notice: previous.notice, reused: true)))
                        continue
                    }
                    group.addTask {
                        do {
                            let response = try await feed.fetch(source, previous: history)
                            return FeedArrival(key: key, result: .success(response))
                        } catch {
                            return FeedArrival(key: key, result: .failure(error))
                        }
                    }
                }
                for await arrival in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    results[arrival.key] = arrival
                    if firstLoad, case .success(let response) = arrival.result {
                        preview.append(contentsOf: response.stories)
                        var seen = Set<String>()
                        let visible = preview.filter {
                            !library.preferences.disabled.contains($0.source) && seen.insert($0.id).inserted
                        }
                        discovery = Curator.order(visible, library.preferences, now: .now, count: visible.count)
                    }
                }
            }
        }
        let enabled = library.preferences.enabled.filter { requested.contains($0) }
        guard !Task.isCancelled, !enabled.isEmpty, enabled.allSatisfy({ results[$0.id] != nil }) else {
            return interrupt()
        }

        // Start from the latest library, including any reads, bookmarks or
        // preferences changed while the network was pending. Commit just once.
        let finished = Date()
        var next = library
        let newDay = next.lastAttempt.map { !Calendar.current.isDate($0, inSameDayAs: finished) } ?? true
        var added = 0, failures = 0, incomplete = 0
        for source in enabled {
            guard let arrival = results[source.id] else { return interrupt() }
            var status = next.statusFor(source)
            if case .success(let batch) = arrival.result, batch.reused {
                if status.failed { failures += 1 }
                else { incomplete += 1 }
                continue
            }
            status.lastAttempt = finished
            switch arrival.result {
            case .success(let response):
                if source == .bili && feed is PublicFeed { status.nextCheck = finished.addingTimeInterval(10800) }
                status.failed = false
                status.lastSuccess = finished
                status.count = response.stories.count
                status.notice = response.notice
                if response.notice != nil { incomplete += 1 }
                added += next.merge(response.stories, at: finished)
                next.lastSuccess = finished
            case .failure(let error):
                if case AuthorFailure.quota(let date) = error { status.nextCheck = date }
                status.failed = true
                status.notice = Self.errorText(error)
                failures += 1
            }
            next.status[source.id] = status
        }
        let anySuccess = failures < enabled.count
        if checksAll { next.lastAttempt = finished }
        next.lastNew = added
        if anySuccess || newDay { next.plan(at: finished) }
        let report = RefreshReport(id: UUID(), origin: origin, finished: finished, total: enabled.count,
                                   failed: failures, incomplete: incomplete, added: added,
                                   hasCache: !next.enabledStories.isEmpty)
        next.lastReport = report
        guard !Task.isCancelled else { return interrupt() }
        do {
            try Snapshot.save(next, to: file)
            storageIssue = nil
        } catch {
            storageIssue = "刷新结果暂时无法保存，请检查本机剩余空间。"
            return interrupt()
        }
        library = next
        rebuildDiscovery()
        if wantsFeedback { notify(report.message) }
        return anySuccess
    }

    private func interrupt() -> Bool {
        interrupted = true
        retryWhenActive = true
        rebuildDiscovery()
        if wantsFeedback { notify("检查未完成，已保留原记录") }
        return false
    }

    static func errorText(_ error: Error) -> String {
        if case AuthorFailure.quota(let reset) = error { return "来源限流至 " + reset.display("MM/dd HH:mm") }
        if case AuthorFailure.denied = error { return "来源不允许访问" }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost: return "网络不可用"
            case .timedOut: return "连接超时"
            default: return "暂时无法连接（\(url.errorCode)）"
            }
        }
        if let feed = error as? FetchError { return feed.localizedDescription }
        return "当前无法完成更新"
    }
}
