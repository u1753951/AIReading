import Foundation
import SwiftUI

struct Batch {
    var stories: [Story]
    var notice: String?
}

// Keep the subscription key and its outcome together across the suspension.
// The key also identifies empty and failed responses with no article to inspect.
private struct FeedArrival {
    let key: String
    let result: Result<Batch, Error>
}

protocol ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch
    func offline(_ source: Source, error: Error, at date: Date) -> [Story]
}

extension ReadingFeed {
    func offline(_ source: Source, error: Error, at date: Date) -> [Story] { [] }
}

private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let url = request.url
        completionHandler(url?.scheme == "https" && url?.host == task.originalRequest?.url?.host
                          && url?.user == nil && url?.password == nil && url?.port == nil ? request : nil)
    }
}

enum Network {
    static let feeds: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 27
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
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
    func offline(_ source: Source, error: Error, at date: Date) -> [Story] {
        TalkFeed.offline(source, error: error, at: date)
    }
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        guard let url = source.url else { throw FetchError.malformed }
        // Public Crossref requests are serialised by the single refresh job.
        if source == .papers {
            try await Task.sleep(for: .milliseconds(1100))
            let data = try await Network.download(url, timeout: 22)
            return Batch(stories: try PaperFeed.parse(data))
        }
        let data = try await Network.download(url, timeout: 24)
        let rows = try TalkFeed.parse(data, source: source, previous: previous)
        return Batch(stories: rows)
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

    init(file: URL = Snapshot.path(named: "cn-library-v1.json"), feeds: ReadingFeed = PublicFeed(), people: PeopleStore? = nil) {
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
        self.people.onChange = { [weak self] in
            guard let self else { return }
            self.reconcileColumns()
            self.library.plan(at: .now)
            self.rebuildDiscovery()
            self.persist()
        }
        reconcileColumns()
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
        if enabled.isEmpty { return people.enabled ? "中文订阅" : "订阅已暂停" }
        if refreshing { return "正在更新" }
        if interrupted { return "检查中断" }
        guard let success = library.lastSuccess else { return attempted ? "更新失败" : "准备更新" }
        if cachedOnly { return !library.enabledStories.contains(where: { !$0.isLocal && $0.source != .column }) ? "更新失败" : "缓存 · " + success.brief() }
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

    func startOnline(catalog: Bool) {
        guard library.subscriptionConsent == nil else { return }
        library.preferences.disabled = catalog ? [] : Set(Source.subscriptions)
        chooseSubscriptions(true, includeAuthors: true)
    }

    func chooseSubscriptions(_ enabled: Bool, includeAuthors: Bool = false) {
        guard !protectedSnapshot, library.subscriptionConsent != enabled else { return }
        let previous = library.subscriptionConsent
        if !enabled { running?.cancel() }
        library.subscriptionConsent = enabled
        people.connect(enabled)
        for item in Handbook.articles + Workshop.lessons { library.stories[item.id] = item }
        if includeAuthors || !enabled { people.configure(articles: enabled && includeAuthors, notify: false) }
        reconcileColumns()
        if !enabled {
            library.plan(at: .now, reselect: true)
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
        if enabled && library.preferences.enabled.isEmpty && !includeAuthors { library.plan(at: .now) }
        rebuildDiscovery()
        persist()
        if enabled {
            Task { await refresh(origin: .subscriptions) }
            Task { await people.refresh() }
        }
    }

    func eraseLocalData() async throws {
        guard !protectedSnapshot else { throw CocoaError(.fileWriteNoPermission) }
        if let job = running { job.cancel(); _ = await job.value }
        try people.erase()
        try Snapshot.save(Library(), to: file)
        selection = nil
        library = Library()
        attempted = false
        interrupted = false
        retryWhenActive = false
        storageIssue = nil
        banner = nil
        rebuildDiscovery()
    }

    func reselectToday() {
        library.plan(at: .now, reselect: true)
        persist()
        if storageIssue == nil { notify("已按当前偏好重新精选") }
    }

    func canOpen(_ story: Story) -> Bool {
        guard library.subscriptionsActive, !story.isLocal else { return false }
        if story.source == .column {
            return people.enabled && people.posts.contains { $0.link == story.link }
        }
        return library.preferences.enabled.contains(story.source)
    }

    /// The directory and its cache own author data. Only copy the currently visible
    /// titles into discovery. Keep private marks when an author is muted or retired.
    private func reconcileColumns() {
        guard !protectedSnapshot else { return }
        let columns = people.posts.compactMap { people.article($0) }
        let keys = Set(columns.map(\.id))
        library.visibleColumns = people.enabled ? keys : []
        for key in Array(library.stories.keys) where library.stories[key]?.source == .column && !keys.contains(key) {
            if library.marks[key]?.untouched ?? true { library.stories.removeValue(forKey: key) }
        }
        _ = library.merge(columns, at: .now)
    }

    func refreshDiscovery() async {
        async let columns = people.refresh(manual: true)
        async let catalog = refresh(origin: .discover)
        _ = await (catalog, columns)
    }

    func configureAuthors(_ enabled: Bool) {
        guard library.subscriptionsActive else { return }
        people.configure(articles: enabled)
        if enabled { Task { await people.refresh() } }
    }

    func activate(at date: Date = Date()) async {
        guard library.subscriptionsActive else { return }
        async let news: Void = activateLibrary(at: date)
        async let authors = people.refresh(at: date)
        _ = await (news, authors)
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
            if origin.manual && !people.enabled { notify("订阅已暂停") }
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
            status.lastAttempt = finished
            switch arrival.result {
            case .success(let response):
                status.failed = false
                status.lastSuccess = finished
                status.count = response.stories.count
                status.notice = response.notice
                if response.notice != nil { incomplete += 1 }
                added += next.merge(response.stories, at: finished)
                next.lastSuccess = finished
            case .failure(let error):
                status.failed = true
                status.notice = Self.errorText(error)
                // Keep offline references distinct from a successful network
                // response, a last-success timestamp or newly downloaded rows.
                if status.lastSuccess == nil, source.medium == .video {
                    let existing = next.stories.values.filter { $0.source == source }
                    if existing.isEmpty {
                        let local = feed.offline(source, error: error, at: finished)
                        _ = next.merge(local, at: finished)
                    }
                    if next.stories.values.contains(where: { $0.source == source && $0.bundledReference == true }) {
                        status.notice = (status.notice ?? "连接失败") + " · 使用随附题录"
                    }
                }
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
                                   hasCache: next.enabledStories.contains { !$0.isLocal && $0.source != .column })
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
