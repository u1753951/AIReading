import Foundation

// Personal edition only. Read the guest API's metadata, never scrape BestBlogs
// HTML, request summaries, or infer an original link from a ranking.
enum PersonalVideos {
    static let access = URL(string: "https://api.bestblogs.dev/openapi/v3/preview/access")!
    static let list = URL(string: "https://api.bestblogs.dev/openapi/v3/preview/content?type=VIDEO&days=14&limit=20&language=zh_CN&locale=zh")!
    struct Envelope: Decodable {
        let success: Bool
        let data: Payload?
        struct Payload: Decodable {
            let usage: Usage
            let scopes: [String]?
            let result: Selection?
        }
        struct Usage: Decodable { let tier: String; let remaining, limit: Int; let resetAt: String }
        struct Selection: Decodable { let items: [Item] }
        struct Item: Decodable {
            let type, contentId, title, author, publishedAt, originalUrl, readUrl: String?
        }
    }
    static func load(get: (URL) async throws -> Data = AuthorHTTP.get) async throws -> Batch {
        let accessResponse = try JSONDecoder().decode(Envelope.self, from: try await get(access))
        guard accessResponse.success, let license = accessResponse.data, license.usage.tier == "GUEST",
              license.scopes?.contains("catalog:read") == true else { throw AuthorFailure.denied }
        guard license.usage.remaining > 0 else {
            throw AuthorFailure.quota(AuthorClient.time(license.usage.resetAt) ?? Date().addingTimeInterval(10800))
        }
        try Task.checkCancellation()
        let payload = try await get(list)
        try Task.checkCancellation()
        return try videos(payload, now: Date())
    }
    static func videos(_ data: Data, now: Date) throws -> Batch {
        let response = try JSONDecoder().decode(Envelope.self, from: data)
        guard response.success, let result = response.data, let rows = result.result?.items else { throw FetchError.malformed }
        var seen = Set<URL>()
        let stories = rows.compactMap { row -> Story? in
            guard row.type == "VIDEO", let title = row.title?.plain, title.aiHeadline, AuthorContent.safe(title),
                  let author = row.author?.trimmed, !author.isEmpty,
                  let url = row.originalUrl?.https, AuthorSource.safe(url), url.host == "www.bilibili.com",
                  url.path.matches("^/video/BV[A-Za-z0-9]{10}$"), url.query == nil,
                  let date = row.publishedAt.flatMap(AuthorClient.time), date <= now,
                  now.timeIntervalSince(date) < 60 * 86400, seen.insert(url).inserted else { return nil }
            let index = row.readUrl?.https.flatMap { link in
                AuthorSource.safe(link) && ["dujian.net","www.bestblogs.dev"].contains(link.host ?? "") &&
                    link.path == "/content/" + (row.contentId ?? "") ? link : nil
            }
            return Story(source: .bili, title: String(title.prefix(230)), author: author,
                         published: date, link: url, indexPage: index, indexOnly: true)
        }
        let quota = result.usage
        let info = "BestBlogs 访客索引 · \(stories.count) 条直链 · 余 \(quota.remaining)/\(quota.limit) 次 · 3 小时内复用"
        return Batch(stories: stories, notice: info)
    }
}
