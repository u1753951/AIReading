import SwiftUI

struct PersonalLink: Codable, Identifiable, Equatable {
    let url: URL
    let label: String
    let date: Date
    var id: String { url.absoluteString }

    var needsSocialConsent: Bool {
        let host = url.host?.lowercased() ?? ""
        let social = ["x.com","twitter.com","facebook.com","fb.com","weibo.com","weibo.cn",
                      "xiaohongshu.com","xhslink.com","bsky.app","threads.net","mastodon.social"]
        return url.path.hasPrefix("/@") || social.contains { host == $0 || host.hasSuffix("." + $0) }
    }
    static func validate(_ string: String, feed: Bool) -> URL? {
        guard let url = string.https, AuthorSource.safe(url), let host = url.host?.lowercased(),
              host.matches(#"^[a-z0-9][a-z0-9.-]*\.[a-z]{2,}$"#),
              !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.hasSuffix(".internal"),
              url.query == nil, url.path.count > 1, !url.path.contains("..") else { return nil }
        if feed {
            let excluded = ["x.com","twitter.com","weibo.com","facebook.com","xiaohongshu.com","bilibili.com","bestblogs.dev","dujian.net"]
            guard !excluded.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        }
        return url
    }

    static func articles(_ data: Data, feed: URL, now: Date) throws -> [PersonalLink] {
        let feedXML = try AuthorXML.read(data)
        var seen = Set<URL>(), valid = 0
        let entries = feedXML.rows.compactMap { row -> PersonalLink? in
            guard let title = row["title"]?.plain, !title.isEmpty, let link = row["link"]?.https,
                  AuthorSource.safe(link), link.host == feed.host, link != feed, link.path.count > 1,
                  link.query == nil, let time = row["published"] ?? row["pubDate"],
                  let date = AuthorClient.time(time), date <= now, seen.insert(link).inserted else { return nil }
            valid += 1
            guard AuthorContent.safe(title), AuthorContent.isAI(title + " " + (row["description"] ?? row["summary"] ?? row["content"] ?? "").plain.prefix(420)) else { return nil }
            return PersonalLink(url: link, label: String(title.prefix(160)), date: date)
        }
        guard valid > 0 else { throw AuthorFailure.invalid }
        return Array(entries.sorted { $0.date > $1.date }.prefix(20))
    }
}

struct PersonalSource: Identifiable, Codable {
    let url: URL
    var id: String { url.absoluteString }
    var last: Date?
    var issue: String?
    var retry: Date?
    var articles = [PersonalLink]()
}

@MainActor
final class PersonalShelf: ObservableObject {
    struct ShelfData: Codable {
        var sources = [PersonalSource]()
        var saved = [PersonalLink]()
        var indexAttempt: Date?
    }
    @Published private(set) var items = ShelfData()
    @Published private(set) var enabled = false
    @Published private(set) var busy = false
    @Published var issue: String?
    let file: URL
    private var task: Task<Bool,Never>?
    private var session = 0
    private var damaged = false
    private let get: (URL) async throws -> Data
    init(file: URL, get: @escaping (URL) async throws -> Data = AuthorHTTP.get) {
        self.file = file
        self.get = get
        if FileManager.default.fileExists(atPath: file.path) {
            do { items = try JSONDecoder().decode(ShelfData.self, from: Data(contentsOf: file)) }
            catch { damaged = true; issue = "个人订阅暂时无法读取，已保留原文件。" }
        }
    }
    func connect(_ on: Bool) {
        enabled = on && !damaged
        if !on { session += 1; task?.cancel(); task = nil; busy = false }
    }
    var canQueryIndex: Bool { enabled && Date().timeIntervalSince(items.indexAttempt ?? .distantPast) > 21600 }
    func recordIndexQuery() { items.indexAttempt = .now; save() }
    func erase() throws {
        connect(false)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        items = ShelfData(); issue = nil; damaged = false
    }
    private func save() {
        guard !damaged else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: file, options: [.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var flags = URLResourceValues(), destination = file
            flags.isExcludedFromBackup = true
            try destination.setResourceValues(flags)
            issue = nil
        } catch { issue = "保存失败，请检查设备空间。" }
    }
    func add(_ text: String, feed: Bool, label: String = "") -> Bool {
        guard !damaged else { return false }
        guard let url = PersonalLink.validate(text, feed: feed) else {
            issue = "需要公开可用的 HTTPS 直链，请去掉参数和密钥。社交平台网页不能用作订阅源。"
            return false
        }
        if feed {
            guard items.sources.count < 12, !items.sources.contains(where: { $0.url == url }) else {
                issue = "该地址已添加或已达 12 个订阅。"; return false
            }
            items.sources.append(PersonalSource(url: url))
        } else {
            items.saved.removeAll { $0.url == url }
            items.saved.insert(PersonalLink(url: url, label: String(label.trimmed.prefix(160)), date: .now), at: 0)
        }
        save()
        return issue == nil
    }
    func remove(_ url: URL, feed: Bool) {
        if feed { items.sources.removeAll { $0.url == url } }
        else { items.saved.removeAll { $0.url == url } }
        save()
    }
    @discardableResult
    func refresh(manual: Bool = false, at date: Date = .now) async -> Bool {
        guard enabled && !Task.isCancelled else { return false }
        if let task { return await task.value }
        let selected = items.sources.filter {
            guard PersonalLink.validate($0.id, feed: true) != nil, ($0.retry ?? .distantPast) <= date else { return false }
            return manual || date.timeIntervalSince($0.last ?? .distantPast) >= ($0.issue == nil ? 3600 : 600)
        }
        guard !selected.isEmpty else { return false }
        busy = true
        let token = session, loader = get
        let work = Task { @MainActor in
            defer { if token == self.session { self.busy = false; self.task = nil } }
            var count = 0
            await withTaskGroup(of: PersonalSource.self) { group in
                for feed in selected {
                    group.addTask { [feed] in
                        var result = feed
                        do {
                            try Task.checkCancellation()
                            let raw = try await loader(feed.url)
                            result.articles = try PersonalLink.articles(raw, feed: feed.url, now: date)
                            result.issue = nil; result.retry = nil
                        } catch {
                            result.issue = await ReadingStore.errorText(error)
                            if case AuthorFailure.quota(let date) = error { result.retry = date }
                        }
                        result.last = date
                        return result
                    }
                }
                for await entry in group {
                    guard self.enabled, self.session == token, !Task.isCancelled else { group.cancelAll(); break }
                    if let index = self.items.sources.firstIndex(where: { $0.id == entry.id }) {
                        self.items.sources[index] = entry
                        if entry.issue == nil { count += 1 }
                    }
                }
            }
            guard self.session == token else { return false }
            self.save()
            return count > 0
        }
        task = work
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }
}

struct PersonalShelfView: View {
    @ObservedObject var shelf: PersonalShelf
    @ObservedObject var people: PeopleStore
    @State private var feed = true
    @State private var address = ""
    @State private var label = ""
    @State private var confirming = false

    var body: some View {
        List {
            Section {
                Picker("添加方式", selection: $feed) {
                    Text("订阅源").tag(true)
                    Text("原链收藏").tag(false)
                }.pickerStyle(.segmented)
                TextField(feed ? "HTTPS · RSS 或 Atom" : "粘贴原帖或视频直链", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("shelf.address")
                if !feed { TextField("本机备注（可选）", text: $label) }
                Button(feed ? "添加订阅" : "保存原链") {
                    if feed { confirming = true } else { commit() }
                }.disabled(address.trimmed.isEmpty || shelf.busy).accessibilityIdentifier("shelf.add")
                if let issue = shelf.issue { Text(issue).foregroundStyle(.orange).font(.footnote) }
            } footer: {
                Text("仅添加获准订阅的公开来源，勿输入凭证。只保留同站 AI 条目。手动收藏不抓取内容，不计入已核验的作者动态。")
            }
            if !shelf.enabled { Text("联网已关闭。可保存地址，恢复联网后再更新。") }
            ManualIndexView(shelf:shelf, people:people)
            if !shelf.items.saved.isEmpty {
                Section("本机收藏 · 手动打开") {
                    ForEach(shelf.items.saved) { item in
                        link(item, manual: true)
                            .swipeActions { Button("移除", role: .destructive) { shelf.remove(item.url, feed: false) } }
                    }
                }
            }
            ForEach(shelf.items.sources) { source in
                Section {
                    Text(source.id).font(.footnote).foregroundStyle(.secondary)
                    if let note = source.issue { Text(note + " · 保留上次内容").foregroundStyle(.orange) }
                    if let date = source.last {
                        Text("最近检查 " + date.display("MM-dd HH:mm") + " · \(source.articles.count) 篇").font(.caption)
                    }
                    ForEach(source.articles) { item in
                        link(item, manual: false)
                            .swipeActions { Button("收藏") { _ = shelf.add(item.id, feed: false, label: item.label) }.tint(.jade) }
                    }
                    Button("取消订阅", role: .destructive) { shelf.remove(source.url, feed: true) }
                }
            }
        }.navigationTitle("个人订阅与原链").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("刷新") { Task { await shelf.refresh(manual: true) } }
                    .disabled(!shelf.enabled || shelf.busy || shelf.items.sources.isEmpty)
            }
            .alert("允许此站点自动更新？", isPresented: $confirming) {
                Button("添加") { commit() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("联网开启时，包含后台在内会直接请求 \(address) 。站点可见 IP 和路径。左滑文章可本机收藏。")
            }
    }
    private func commit() {
        if shelf.add(address, feed: feed, label: label) {
            address = ""; label = ""
            if feed { Task { await shelf.refresh() } }
        }
    }
    @ViewBuilder private func link(_ item: PersonalLink, manual: Bool) -> some View {
        let title = item.label.isEmpty ? item.id : item.label
        let restricted = manual && item.needsSocialConsent && (!people.enabled || !people.data.allowSocial)
        let available = shelf.enabled && !restricted
        VStack(alignment: .leading, spacing: 4) {
            if available { Link(destination: item.url) { Text(verbatim: title) } }
            else { Text(verbatim: title) }
            Text((item.url.host ?? "") + " · " + item.date.display("yyyy-MM-dd HH:mm")).font(.caption).foregroundStyle(.secondary)
            if restricted { Text("打开社交原链需先在人物订阅开启 18+ 访问。").font(.caption) }
        }
    }
}
