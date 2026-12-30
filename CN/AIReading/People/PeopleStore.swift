import Foundation
import SwiftUI

struct AuthorResult: Codable {
    var binding: String
    var attempted: Date?
    var success: Date?
    var retryAfter: Date?
    var problem: String?
    var note: String?
    var examined = 0
    var posts = [AuthorPost]()

    func due(at date: Date, manual: Bool) -> Bool {
        if let retryAfter, date < retryAfter { return false }
        guard !manual, let attempted, date >= attempted, Calendar.current.isDate(date, inSameDayAs: attempted) else { return true }
        return date.timeIntervalSince(attempted) >= (problem == nil ? 3600 : 600)
    }
}

struct AuthorPreferences: Codable {
    var followed = Set<String>()
    var blocked = Set<String>()
    var hidden = Set<String>()
    var enabled = false
    var results = [String:AuthorResult]()
}

@MainActor
final class PeopleStore: ObservableObject {
    @Published private(set) var data = AuthorPreferences()
    @Published private(set) var active = false
    @Published private(set) var busy = false
    @Published private(set) var problem: String?
    @Published private(set) var message: String?
    var onChange: (() -> Void)?
    let directory: AuthorDirectory
    private let file: URL
    private let service: AuthorRequesting
    private var job: Task<Bool,Never>?
    private var revision = 0
    private var damaged = false

    init(file: URL, directory: AuthorDirectory = .packaged, service: AuthorRequesting = AuthorClient()) {
        self.file = file
        self.directory = directory
        self.service = service
        if FileManager.default.fileExists(atPath: file.path) {
            do { data = try JSONDecoder().decode(AuthorPreferences.self, from: Data(contentsOf: file)) }
            catch { damaged = true; problem = "订阅记录无法读取。原文件已保留，请解锁后重试。" }
        }
        reconcile(at: .now)
    }

    var enabled: Bool { active && data.enabled && !damaged }
    var channels: [AuthorChannel] { directory.channels }
    var canRefresh: Bool { enabled && !channels.isEmpty }
    var failedCount: Int { channels.filter { data.results[$0.id]?.problem != nil }.count }
    var follows: [ReaderAuthor] { directory.authors.filter { data.followed.contains($0.id) } }
    var posts: [AuthorPost] {
        let rows = channels.flatMap { channel -> [AuthorPost] in
            guard let state = data.results[channel.id], state.success != nil else { return [] }
            return state.posts
        }
        return AuthorContent.unique(rows.filter { !data.blocked.contains($0.authorID) && !data.hidden.contains($0.id) })
    }

    func canOpen(_ source: AuthorSource) -> Bool { enabled && source.valid }

    func article(_ post: AuthorPost) -> Story? {
        guard let person = directory.author(post.authorID), let source = person.sources.first,
              source.accepts(post.link, externalID: post.originalID) else { return nil }
        return Story(source: .column, title: post.text, author: person.name, published: post.published, link: post.link,
                     excerpt: source.label + " · " + source.attribution + " · " + source.licenseName)
    }

    func connect(_ allowed: Bool) {
        if !allowed { cancel() }
        active = allowed
    }

    func configure(articles: Bool, notify: Bool = true) {
        guard active || !articles else { return }
        cancel()
        data.enabled = articles
        reconcile(at: .now)
        persist()
        if notify { onChange?() }
    }

    func follow(_ id: String) {
        guard directory.author(id) != nil, !data.blocked.contains(id) else { return }
        if !data.followed.insert(id).inserted { data.followed.remove(id) }
        persist()
    }

    func block(_ id: String) {
        if !data.blocked.insert(id).inserted { data.blocked.remove(id) }
        persist()
        onChange?()
    }

    func hide(_ post: AuthorPost) { data.hidden.insert(post.id); persist(); onChange?() }
    func resetHidden() { data.hidden.removeAll(); persist(); onChange?() }

    func erase() throws {
        connect(false)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        data = AuthorPreferences()
        damaged = false
        problem = nil
    }

    // Never prune follow IDs, even if a publisher leaves and returns in another release.
    private func reconcile(at date: Date) {
        let live = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0.source) })
        data.results = data.results.filter { live[$0.key]?.binding == $0.value.binding }
        for key in Array(data.results.keys) {
            guard let source = live[key], data.results[key]?.success != nil else { continue }
            data.results[key]?.posts.removeAll {
                !AuthorContent.isAI($0.text) || !AuthorContent.safe($0.text) || $0.platform != source.kind ||
                $0.authorID + "/" + $0.platform.rawValue != key || !source.accepts($0.link, externalID: $0.originalID)
            }
        }
    }

    private func persist() {
        guard !damaged else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            var path = file
            try path.setResourceValues(flags)
            problem = nil
        } catch { problem = "人物订阅保存失败，请检查设备空间。更改可能无法保留。" }
    }

    private func cancel() {
        revision += 1
        job?.cancel()
        job = nil
        busy = false
        message = nil
    }

    @discardableResult
    func refresh(manual: Bool = false, at date: Date = .now) async -> Bool {
        guard canRefresh, !Task.isCancelled else { return false }
        if let job { return await job.value && !Task.isCancelled }
        reconcile(at: date)
        let pending = channels.filter { data.results[$0.id]?.due(at: date, manual: manual) ?? true }
        guard !pending.isEmpty else {
            if manual { message = "已限流，请按来源提示稍后再试。" }
            return false
        }
        let token = revision
        let service = self.service
        let old = Set(posts.map(\.id))
        busy = true
        message = nil
        let task = Task { @MainActor in
            defer { if self.revision == token { self.job = nil; self.busy = false } }
            var completed = 0
            typealias Arrival = (AuthorChannel, Result<AuthorBatch,Error>)
            await withTaskGroup(of: Arrival.self) { group in
                for channel in pending {
                    group.addTask {
                        do {
                            try Task.checkCancellation()
                            return (channel, .success(try await service.fetch(channel, now: date)))
                        } catch { return (channel, .failure(error)) }
                    }
                }
                for await (channel, result) in group {
                    guard !Task.isCancelled, self.revision == token, self.enabled else { group.cancelAll(); break }
                    var status = self.data.results[channel.id] ?? AuthorResult(binding: channel.source.binding)
                    status.attempted = date
                    status.retryAfter = nil
                    switch result {
                    case .success(let batch):
                        completed += 1
                        status.problem = nil
                        status.success = date
                        status.examined = batch.examined
                        status.note = batch.notice
                        let records = batch.posts + status.posts
                        status.posts = Array(AuthorContent.unique(records).prefix(40))
                    case .failure(let error):
                        if case AuthorFailure.quota(let reset) = error {
                            status.retryAfter = reset
                            status.problem = "限流至 " + reset.display("MM/dd HH:mm")
                        } else if case AuthorFailure.denied = error { status.problem = "访问受限，请核查授权" }
                        else if case AuthorFailure.missing = error { status.problem = "来源失效，待复核" }
                        else if error is AuthorFailure || error is DecodingError { status.problem = "格式或作者未通过核验" }
                        else { status.problem = ReadingStore.errorText(error) }
                    }
                    self.data.results[channel.id] = status
                }
            }
            guard self.revision == token, self.enabled else { return false }
            self.persist()
            self.onChange?()
            let new = Set(self.posts.map(\.id)).subtracting(old).count
            if Task.isCancelled { self.message = "检查中断，已保留可用记录"; return false }
            let failed = self.failedCount
            let note: String
            if failed == 0 { note = "新增 \(new) 条" }
            else if failed == self.channels.count { note = self.posts.isEmpty ? "更新失败，暂无缓存" : "更新失败 · 正在显示缓存" }
            else { note = "\(failed) 个来源失败 · 新增 \(new) 条" }
            self.message = date.display("HH:mm") + " · " + note
            return completed > 0
        }
        job = task
        if manual { return await task.value }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}
