import Foundation

enum AuthorFailure: Error {
    case invalid, denied, quota(Date), missing, notConnected
}

struct AuthorHTTP {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static let client: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 13
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func check(_ response: HTTPURLResponse, now: Date) throws {
        switch response.statusCode {
        case 200: return
        case 401, 403: throw AuthorFailure.denied
        case 404, 410: throw AuthorFailure.missing
        case 429:
            let retry = response.value(forHTTPHeaderField: "Retry-After") ?? ""
            let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset") ?? ""
            let date = FeedTools.parseDate(retry) ?? ISO8601DateFormatter().date(from: reset)
                ?? Double(reset).map { Date(timeIntervalSince1970: $0) }
            throw AuthorFailure.quota(max(now.addingTimeInterval(60), date ?? now.addingTimeInterval(Double(retry) ?? 3600)))
        default: throw FetchError.badStatus(response.statusCode)
        }
    }

    static func get(_ url: URL) async throws -> Data {
        guard AuthorSource.safe(url) else { throw AuthorFailure.invalid }
        try Task.checkCancellation()
        let (data, response) = try await client.data(for: URLRequest(url: url, timeoutInterval: 9))
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == url else { throw AuthorFailure.invalid }
        try check(http, now: Date())
        guard data.count < 3_000_000 else { throw FetchError.oversized }
        return data
    }
}

protocol AuthorRequesting {
    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch
}

struct AuthorClient: AuthorRequesting {
    var get: (URL) async throws -> Data = AuthorHTTP.get

    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        guard channel.source.valid, let url = channel.source.feed else { throw AuthorFailure.notConnected }
        let data = try await get(url)
        switch channel.source.kind {
        case .mirror: return try MirrorRSS.parse(data, for: channel, now: now)
        case .mastodon: return try Self.social(data, channel: channel, now: now)
        case .blog: return try AuthorXML.read(data).batch(channel, now: now)
        case .essays: return try await essays(data, channel: channel, now: now)
        case .x, .facebook, .weibo, .red: return try Self.authorized(data, channel: channel, now: now)
        case .site: throw AuthorFailure.notConnected
        }
    }

    static func time(_ s: String) -> Date? {
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: s) { return date }
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: s) ?? FeedTools.parseDate(s)
    }

    static func social(_ data: Data, channel: AuthorChannel, now: Date) throws -> AuthorBatch {
        let config = channel.source
        guard let records = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw AuthorFailure.invalid }
        var dropped = 0
        let posts = records.compactMap { item -> AuthorPost? in
            guard let account = item["account"] as? [String: Any], account["id"] as? String == config.account,
                  account["url"] as? String == config.page.absoluteString, account["bot"] as? Bool == false,
                  account["indexable"] as? Bool != false, let key = item["id"] as? String,
                  let link = (item["url"] as? String)?.https, config.accepts(link, externalID: key),
                  let timestamp = item["created_at"] as? String, let published = time(timestamp), published <= now
            else { dropped += 1; return nil }
            guard item["visibility"] as? String == "public", item["sensitive"] as? Bool == false,
                  item["spoiler_text"] as? String == "", item["reblog"] is NSNull, item["in_reply_to_id"] is NSNull,
                  (item["quote"] == nil || item["quote"] is NSNull), let raw = item["content"] as? String,
                  !raw.matches(#"(?i)<blockquote|quote-inline"#) else { return nil }
            let body = raw.replacingOccurrences(of: #"(?is)<a\b[^>]*>.*?</a>"#, with: " … ", options: .regularExpression).plain
            guard !body.matches(#"(?i)^(RT\b|RE:|via @|转发|轉發|[“"「>])"#),
                  AuthorContent.safe(body), AuthorContent.isAI(body) else { return nil }
            return AuthorPost(authorID: channel.person, platform: .mastodon, originalID: key, link: link,
                              published: published, text: String(body.prefix(166)) + (body.count > 166 ? "…" : ""))
        }
        if dropped > 0 && dropped == records.count { throw AuthorFailure.invalid }
        return AuthorBatch(posts: AuthorContent.unique(posts), examined: records.count,
                           notice: dropped == 0 ? nil : "跳过 \(dropped) 条未能核验的记录")
    }

    // The app only reads approved, short-lived HTTPS snapshots. Provider credentials
    // and transformation of raw provider records stay outside the application.
    static func authorized(_ data: Data, channel: AuthorChannel, now: Date) throws -> AuthorBatch {
        struct Snapshot: Decodable {
            struct Item: Decodable {
                let authorID, id, text, published, relation: String
                let link: URL
                let sensitive: Bool
            }
            let schema: Int
            let platform: AuthorPlatform
            let account, person, generated: String
            let items: [Item]
        }
        let s = try JSONDecoder().decode(Snapshot.self, from: data)
        guard s.schema == 1, s.platform.requiresGrant, s.platform == channel.source.kind,
              s.person == channel.person, s.account == channel.source.account,
              let stamp = time(s.generated), (0...3600).contains(now.timeIntervalSince(stamp)),
              s.items.count <= 100 else { throw AuthorFailure.invalid }
        var posts = [AuthorPost]()
        for item in s.items {
            guard item.authorID == s.account, channel.source.accepts(item.link, externalID: item.id),
                  let date = time(item.published), date <= stamp else { throw AuthorFailure.invalid }
            guard item.relation == "original", !item.sensitive, AuthorContent.safe(item.text),
                  AuthorContent.isAI(item.text), !item.text.matches(#"(?i)^(RT\b|转发|轉發|RE:|[“"「>])"#) else { continue }
            posts.append(AuthorPost(authorID: channel.person, platform: s.platform, originalID: item.id,
                                    link: item.link, published: date, text: String(item.text.prefix(90))))
        }
        return AuthorBatch(posts: AuthorContent.unique(posts), examined: s.items.count)
    }

    // The owner's published sitemap discovers writing. lastmod is not a publication date.
    private func essays(_ data: Data, channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        let xml = String(decoding: data, as: UTF8.self)
        guard xml.contains("<urlset "), xml.contains("</urlset>") else { throw AuthorFailure.invalid }
        let pages = xml.components(separatedBy: "<url>").dropFirst().compactMap { part -> (String, URL)? in
            guard let page = part.capture(#"<loc>([^<]+)</loc>"#)?.https,
                  channel.source.accepts(page, externalID: page.path) else { return nil }
            return (part.capture(#"<lastmod>([^<]+)</lastmod>"#) ?? "", page)
        }.sorted { $0.0 > $1.0 }.prefix(8)
        guard !pages.isEmpty else { throw AuthorFailure.invalid }
        var posts = [AuthorPost](), failed = 0
        for (_, page) in pages {
            try Task.checkCancellation()
            do {
                let html = String(decoding: try await get(page), as: UTF8.self)
                guard html.contains(#"<link rel="canonical" href=""# + page.absoluteString + "\""),
                      let title = html.capture(#"<title>Dario Amodei — ([^<]+)</title>"#)?.plain,
                      let iso = html.capture(#"<time dateTime="(\d{4}-\d\d-\d\d)""#),
                      let date = Self.time(iso + "T00:00:00Z"), date <= now,
                      let body = html.capture(#"(?s)<div id="main-content"[^>]*>(.{1,5000})"#)?.plain else {
                    failed += 1; continue
                }
                guard AuthorContent.safe(title), AuthorContent.isAI(title + " " + body) else { continue }
                posts.append(AuthorPost(authorID: channel.person, platform: .essays, originalID: page.path,
                                        link: page, published: date, dateOnly: true, text: String(title.prefix(180))))
            } catch AuthorFailure.quota(let until) { throw AuthorFailure.quota(until) }
            catch { if posts.isEmpty { throw error }; failed += 1; break }
        }
        guard failed != pages.count else { throw AuthorFailure.invalid }
        return AuthorBatch(posts: AuthorContent.unique(posts), examined: pages.count,
                           notice: failed == 0 ? nil : "部分文章未能核验")
    }
}
