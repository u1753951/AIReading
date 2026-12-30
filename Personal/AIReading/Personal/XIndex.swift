import SwiftUI

// Manual link discovery only. Index entries have no reliable authorship/quote flag
// or original text, so they cannot become AuthorPost values or model inputs.
enum XIndex {
    static let list = URL(string:"https://api.bestblogs.dev/openapi/v3/preview/content?type=TWITTER&days=30&limit=20&locale=zh")!

    static func fetch(directory: AuthorDirectory, get: (URL) async throws -> Data = AuthorHTTP.get) async throws -> [PersonalLink] {
        let access = try JSONDecoder().decode(PersonalVideos.Envelope.self,from:try await get(PersonalVideos.access))
        guard access.success, let data = access.data, data.usage.tier == "GUEST",
              data.scopes?.contains("catalog:read") == true else { throw AuthorFailure.denied }
        guard data.usage.remaining > 0 else {
            throw AuthorFailure.quota(AuthorClient.time(data.usage.resetAt) ?? Date().addingTimeInterval(21600))
        }
        try Task.checkCancellation()
        let response = try await get(list)
        return try parse(response,directory:directory,now:Date())
    }

    static func parse(_ data: Data, directory: AuthorDirectory, now: Date) throws -> [PersonalLink] {
        struct Response: Decodable {
            struct Payload: Decodable {
                struct Selection: Decodable { let items: [Indexed] }
                let result: Selection
            }
            struct Indexed: Decodable {
                let type, originalUrl, contentId, sourceName, author, publishedAt, title, summary: String?
            }
            let success: Bool
            let data: Payload
        }
        let result = try JSONDecoder().decode(Response.self,from:data)
        guard result.success else { throw AuthorFailure.invalid }
        var seen = Set<String>()
        return result.data.result.items.compactMap { row -> PersonalLink? in
            guard row.type == "TWITTER", let key = row.contentId, let url = row.originalUrl?.https,
                  let date = row.publishedAt.flatMap(AuthorClient.time), date <= now,
                  let person = directory.authors.first(where: { $0.name == row.author }),
                  let channel = person.sources.first(where: { $0.kind == .x }),
                  row.sourceName == person.name + "(@" + channel.handle + ")",
                  channel.accepts(url,externalID:key), seen.insert(key).inserted else { return nil }
            let tags = (row.title ?? "") + " " + (row.summary ?? "")
            guard AuthorContent.safe(tags), AuthorContent.isAI(tags) else { return nil }
            return PersonalLink(url:url,label:"@" + channel.handle + " · X ↗",date:date)
        }
    }
}

struct ManualIndexView: View {
    @ObservedObject var shelf: PersonalShelf
    @ObservedObject var people: PeopleStore
    @State private var links = [PersonalLink]()
    @State private var task: Task<Void,Never>?
    @State private var message = ""
    var body: some View {
        Section {
            if people.enabled && people.data.allowSocial && shelf.enabled {
                Button("查找 X 直链 · 使用访客额度") {
                    guard shelf.canQueryIndex else { message = "为节省访客额度，6 小时内只检查一次。"; return }
                    shelf.recordIndexQuery()
                    task = Task {
                        defer { task = nil }
                        do {
                            let found = try await XIndex.fetch(directory: people.directory)
                            guard !Task.isCancelled, shelf.enabled, people.enabled, people.data.allowSocial else { return }
                            links = found
                            message = found.isEmpty ? "当前索引未匹配。索引不完整，请到原平台核实。" : "仅为索引线索，作者、原文及是否转发请在 X 核实。"
                        } catch { message = ReadingStore.errorText(error) }
                    }
                }.disabled(task != nil)
                if task != nil { ProgressView() }
                if !message.isEmpty { Text(message).font(.footnote) }
                ForEach(links) { item in
                    Link(item.label + " · " + item.date.display("MM-dd HH:mm"), destination:item.url)
                }
            } else { Text("需联网并开启社交原帖 · 18+").foregroundStyle(.secondary) }
        } header: { Text("BestBlogs · X 原链线索") } footer: {
            Text("手动查看近 30 天至多 20 条公开索引。按索引摘要筛选 AI，核对署名、账号和原链格式。不上传关注、不加入人物动态。可能需要登录原站。")
        }.onDisappear { task?.cancel() }.onChange(of: shelf.enabled) { if !shelf.enabled { task?.cancel(); links = [] } }
    }
}
