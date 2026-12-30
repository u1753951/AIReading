import Foundation
import SwiftUI

struct AuthorResult: Codable {
    var binding: String
    var attempted: Date?
    var success: Date?
    var retryAfter: Date?
    var expires: Date?
    var problem: String?
    var note: String?
    var examined = 0
    var posts = [AuthorPost]()

    func due(at date: Date, manual: Bool) -> Bool {
        if let retryAfter, date < retryAfter { return false }
        if let expires { return date >= expires }
        guard !manual, let attempted, date >= attempted, Calendar.current.isDate(date, inSameDayAs: attempted) else { return true }
        return date.timeIntervalSince(attempted) >= (problem == nil ? 3600 : 600)
    }
}

struct AuthorPreferences: Codable {
    var followed = Set<String>()
    var blocked = Set<String>()
    var hidden = Set<String>()
    var enabled = false
    var allowSocial = false
    var allowMirror: Bool?
    var mirrorRetry: Date?
    var results = [String:AuthorResult]()
}

@MainActor
final class PeopleStore: ObservableObject {
    @Published private(set) var data = AuthorPreferences()
    @Published private(set) var active = false
    @Published private(set) var busy = false
    @Published private(set) var problem: String?
    @Published private(set) var message: String?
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
    var mirrorEnabled: Bool { data.enabled && data.allowSocial && data.allowMirror == true }
    private func selected(_ kind: AuthorPlatform) -> Bool {
        kind == .mirror ? mirrorEnabled : !kind.social || data.allowSocial
    }
    var channels: [AuthorChannel] { directory.channels.filter { selected($0.source.kind) } }
    var mirrorCount: Int { directory.channels.filter { $0.source.kind == .mirror }.count }
    var canRefresh: Bool { enabled && !channels.isEmpty }
    var failedCount: Int { channels.filter { data.results[$0.id]?.problem != nil }.count }
    var follows: [ReaderAuthor] { directory.authors.filter { data.followed.contains($0.id) } }
    var posts: [AuthorPost] {
        let rows = channels.flatMap { channel -> [AuthorPost] in
            guard let state = data.results[channel.id], let success = state.success,
                  Date().timeIntervalSince(success) < (channel.source.kind.social ? 86400 : 7 * 86400)
            else { return [] }
            return state.posts.filter { post in
                post.platform != .mirror || Date().timeIntervalSince(post.mirrorInfo?.observed ?? .distantPast) < 86400
            }
        }
        // X status IDs are global. Suppress conflicting attributions even if one author is hidden.
        var owners = [String:Set<String>]()
        for post in rows where post.platform == .mirror || post.platform == .x {
            owners[post.originalID, default: []].insert(post.authorID)
        }
        return AuthorContent.unique(rows.filter {
            !data.blocked.contains($0.authorID) && !data.hidden.contains($0.id) &&
            (![.mirror, .x].contains($0.platform) || owners[$0.originalID]?.count == 1)
        })
    }

    func canOpen(_ source: AuthorSource) -> Bool { enabled && selected(source.kind) }
    func connect(_ allowed: Bool) {
        if !allowed { cancel() }
        active = allowed
    }

    func configure(articles: Bool, social: Bool, mirror: Bool? = nil) {
        guard active || !articles else { return }
        cancel()
        let previous = data.allowMirror == true
        data.enabled = articles
        data.allowSocial = articles && social
        data.allowMirror = data.allowSocial && (mirror ?? previous)
        reconcile(at: .now)
        persist()
    }

    func follow(_ id: String) {
        guard directory.author(id) != nil, !data.blocked.contains(id) else { return }
        if !data.followed.insert(id).inserted { data.followed.remove(id) }
        persist()
    }

    func block(_ id: String) {
        if !data.blocked.insert(id).inserted { data.blocked.remove(id) }
        persist()
    }

    func hide(_ post: AuthorPost) { data.hidden.insert(post.id); persist() }
    func resetHidden() { data.hidden.removeAll(); persist() }

    func erase() throws {
        connect(false)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        data = AuthorPreferences()
        damaged = false
        problem = nil
    }

    // Never prune follow IDs, even if a publisher leaves and returns in another release.
    private func reconcile(at date: Date) {
        // Keep only the cooldown metadata if a mirror is turned off then re-enabled.
        let live = Dictionary(uniqueKeysWithValues: directory.channels.filter {
            selected($0.source.kind) || $0.source.kind == .mirror
        }.map { ($0.id, $0.source) })
        data.results = data.results.filter { live[$0.key]?.binding == $0.value.binding }
        for key in Array(data.results.keys) {
            guard let source = live[key] else { continue }
            if source.kind == .mirror && !mirrorEnabled {
                data.results[key]?.posts = []
                data.results[key]?.success = nil
                continue
            }
            guard let success = data.results[key]?.success else { continue }
            let lifetime: TimeInterval = source.kind.social ? 86400 : 7 * 86400
            data.results[key]?.posts.removeAll {
                date.timeIntervalSince($0.mirrorInfo?.observed ?? success) >= lifetime || $0.platform != source.kind ||
                (source.kind == .mirror && ($0.mirrorInfo == nil || !AuthorContent.safe($0.text))) ||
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
        let pending = channels.filter {
            if $0.source.kind == .mirror, let limit = data.mirrorRetry, limit > date { return false }
            return data.results[$0.id]?.due(at: date, manual: manual) ?? true
        }
        guard !pending.isEmpty else {
            if manual { message = "尚在缓存或限流期，可在来源状态查看下次检查时间。" }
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
                var mirrors = pending.filter { $0.source.kind == .mirror }.makeIterator()
                var stopMirror = false
                func submit(_ channel: AuthorChannel) {
                    group.addTask {
                        do {
                            try Task.checkCancellation()
                            return (channel, .success(try await service.fetch(channel, now: date)))
                        } catch { return (channel, .failure(error)) }
                    }
                }
                for channel in pending where channel.source.kind != .mirror { submit(channel) }
                // At most two anonymous requests per mirror host, independent of local follows.
                for _ in 0..<2 { if let next = mirrors.next() { submit(next) } }
                for await (channel, result) in group {
                    guard !Task.isCancelled, self.revision == token, self.enabled else { group.cancelAll(); break }
                    var status = self.data.results[channel.id] ?? AuthorResult(binding: channel.source.binding)
                    status.attempted = date
                    status.retryAfter = nil
                    status.expires = nil
                    let isMirror = channel.source.kind == .mirror
                    switch result {
                    case .success(let batch):
                        completed += 1
                        status.problem = nil
                        status.success = date
                        status.examined = batch.examined
                        status.note = batch.notice
                        if isMirror {
                            let newest = Set(batch.posts.map(\.originalID))
                            let retained = status.posts.filter { !newest.contains($0.originalID) }
                            status.posts = Array(AuthorContent.unique(batch.posts + retained).prefix(60))
                            status.expires = date.addingTimeInterval(batch.ttl ?? 2400)
                        } else {
                            let records = batch.notice == nil || channel.source.kind.social ? batch.posts : batch.posts + status.posts
                            status.posts = Array(AuthorContent.unique(records).prefix(40))
                        }
                    case .failure(let error):
                        if isMirror {
                            status.expires = date.addingTimeInterval(600)
                            if case AuthorFailure.quota(let reset) = error {
                                status.expires = reset
                                self.data.mirrorRetry = max(self.data.mirrorRetry ?? reset, reset)
                                stopMirror = true
                            } else if case AuthorFailure.denied = error {
                                self.data.mirrorRetry = max(self.data.mirrorRetry ?? date, date.addingTimeInterval(3600))
                                stopMirror = true
                            } else if let urlError = error as? URLError, [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost].contains(urlError.code) {
                                self.data.mirrorRetry = max(self.data.mirrorRetry ?? date, date.addingTimeInterval(600))
                                stopMirror = true
                            }
                        }
                        if case AuthorFailure.quota(let reset) = error {
                            status.retryAfter = reset
                            status.problem = "限流至 " + reset.display("MM/dd HH:mm")
                        } else if case AuthorFailure.denied = error { status.problem = "访问受限，请核查授权" }
                        else if case AuthorFailure.missing = error { status.problem = "来源失效，待复核" }
                        else if error is AuthorFailure || error is DecodingError { status.problem = "格式或作者未通过核验" }
                        else { status.problem = ReadingStore.errorText(error) }
                    }
                    self.data.results[channel.id] = status
                    if isMirror {
                        if stopMirror {
                            while let waiting = mirrors.next() {
                                var queued = self.data.results[waiting.id] ?? AuthorResult(binding: waiting.source.binding)
                                queued.problem = "镜像暂停，等待网络或访问限制恢复"
                                queued.retryAfter = self.data.mirrorRetry
                                self.data.results[waiting.id] = queued
                            }
                        } else if let next = mirrors.next() { submit(next) }
                    }
                }
            }
            guard self.revision == token, self.enabled else { return false }
            self.persist()
            let added = self.posts.filter { !old.contains($0.id) }
            let new = added.count
            let ai = added.filter(\.relevant).count
            if Task.isCancelled { self.message = "检查中断，已保留可用记录"; return false }
            let failed = self.failedCount
            let note: String
            let change = new == ai ? "新增 \(new) 条" : "新增 \(new) 条 · AI \(ai) 条"
            if failed == 0 { note = change }
            else if failed == self.channels.count { note = self.posts.isEmpty ? "更新失败，暂无缓存" : "更新失败 · 正在显示缓存" }
            else { note = "\(failed) 个来源失败 · " + change }
            let deferred = manual && self.mirrorEnabled && !pending.contains { $0.source.kind == .mirror }
            self.message = date.display("HH:mm") + " · " + note + (deferred ? " · 镜像仍在缓存或等待期" : "")
            return completed > 0
        }
        job = task
        if manual { return await task.value }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}
