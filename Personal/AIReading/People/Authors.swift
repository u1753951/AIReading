import Foundation

enum AuthorPlatform: String, Codable, CaseIterable {
    case blog, essays, mastodon, mirror, x, facebook, weibo, red, site
    var name: String {
        switch self {
        case .blog: "作者订阅"
        case .essays: "作者网站"
        case .mastodon: "Mastodon"
        case .mirror: "X 镜像 · nitter.gq"
        case .x: "X 官方接口"
        case .facebook: "Facebook"
        case .weibo: "微博"
        case .red: "小红书"
        case .site: "作者主页"
        }
    }
    var requiresGrant: Bool { [.x, .facebook, .weibo, .red].contains(self) }
    var social: Bool { self == .mastodon || self == .mirror || requiresGrant }
    var requirement: String {
        switch self {
        case .x: "需开发者读取权限和额度"
        case .facebook: "需获批页面或作者授权"
        case .weibo: "需作者 OAuth 或商业权限"
        case .red: "需合作授权与已核验作者标识"
        case .site: "仅可查看主页"
        default: "公开作者源"
        }
    }
}

struct AuthorSource: Codable, Equatable, Identifiable {
    var kind: AuthorPlatform
    var page: URL
    var proof: URL
    var account: String?
    var feed: URL?
    var title: String?
    var byline: String?
    var pattern: String?
    var grant: String?
    var id: String { kind.rawValue }
    var automatic: Bool { feed != nil }
    var label: String { kind == .blog ? (page.host ?? kind.name) : kind.name }
    // Official social APIs pin an account ID. A mirror only exposes a handle and channel title.
    var handle: String { page.lastPathComponent }
    var binding: String { [page.absoluteString, feed?.absoluteString, account, grant, title, byline, pattern].compactMap { $0 }.joined(separator: "\n") }

    static func safe(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil &&
        url.host?.contains(".") == true && url.fragment == nil && !url.absoluteString.contains("\\")
    }

    var valid: Bool {
        guard Self.safe(page), Self.safe(proof), page.query == nil else { return false }
        if let expected = [AuthorPlatform.x:"x.com", .facebook:"www.facebook.com", .weibo:"weibo.com", .red:"www.xiaohongshu.com"][kind],
           page.host != expected { return false }
        guard let feed else { return kind.requiresGrant || kind == .site }
        guard Self.safe(feed) else { return false }
        if kind.requiresGrant {
            return account?.matches(#"^[a-zA-Z0-9_-]{1,64}$"#) == true &&
                grant?.trimmed.isEmpty == false && feed.query == nil
        }
        guard feed.host == page.host else { return false }
        if kind == .mirror {
            return handle.matches("^[a-zA-Z0-9_]{1,15}$") && !["search", "i", "explore", "login", "settings", "home"].contains(handle.lowercased()) && page.absoluteString == "https://nitter.gq/\(handle)" &&
                feed.absoluteString == page.absoluteString + "/rss" && title?.hasSuffix(" / @\(handle)") == true &&
                account == nil && grant == nil
        }
        if kind == .mastodon {
            guard let account, account.matches(#"^[0-9]+$"#) else { return false }
            return feed.path == "/api/v1/accounts/\(account)/statuses" && handle.hasPrefix("@")
        }
        guard (kind == .blog && title != nil) || (kind == .essays && page.host == "darioamodei.com"),
              let pattern, pattern.hasPrefix("^/"), pattern.hasSuffix("$"),
              (try? NSRegularExpression(pattern: pattern)) != nil else { return false }
        return feed.query == nil
    }

    func accepts(_ url: URL, externalID: String) -> Bool {
        if kind == .mirror {
            return valid && externalID.matches("^[1-9][0-9]{0,19}$") &&
                url.absoluteString == "https://x.com/\(handle)/status/\(externalID)"
        }
        guard Self.safe(url), url.host == page.host, url.query == nil, url.path != page.path,
              url.path != "/", url.path != feed?.path, !externalID.isEmpty,
              !url.absoluteString.contains("%"), !url.path.contains("..") else { return false }
        let path = url.path
        switch kind {
        case .mastodon: return externalID.matches("^[0-9]+$") && path == "/\(handle)/\(externalID)"
        case .x: return externalID.matches("^[0-9]+$") && path == "/\(handle)/status/\(externalID)"
        case .facebook: return externalID.matches("^[A-Za-z0-9]+$") && path == "/\(handle)/posts/\(externalID)"
        case .weibo: return externalID.matches("^[A-Za-z0-9]+$") && path == "/\(handle)/\(externalID)"
        case .red: return externalID.matches("^[a-f0-9]{24}$") && path == "/explore/\(externalID)"
        case .blog, .essays: return pattern.map { path.matches($0) } ?? false
        case .site, .mirror: return false
        }
    }
}

struct ReaderAuthor: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var alias: String
    var role: String
    let evidence: URL
    var sources: [AuthorSource]
    var mirrorIssue: String?
    var mirror: AuthorSource? { sources.first { $0.kind == .mirror } }
    var initials: String {
        let words = name.split(separator: " ")
        if words.count > 1 { return String(name.prefix(1)) + String(words.last!.prefix(1)) }
        return String(name.prefix(1))
    }
    func matches(_ search: String) -> Bool {
        let values = [name, alias, role] + sources.flatMap { [$0.handle, $0.kind.name, $0.label] }
        let haystack = values.joined(separator: " ").authorKey
        return search.split(whereSeparator: \.isWhitespace).allSatisfy { $0.authorKey.isEmpty || haystack.contains($0.authorKey) }
    }
    var subscriptions: [AuthorChannel] {
        sources.filter(\.automatic).map { AuthorChannel(person: id, source: $0) }
    }
}

struct AuthorChannel: Identifiable, Equatable {
    let person: String
    let source: AuthorSource
    var id: String { person + "/" + source.id }
}

struct AuthorDirectory: Codable {
    let schema: Int
    var version: Int
    let reviewed: String
    var authors: [ReaderAuthor]
    var channels: [AuthorChannel] { authors.flatMap(\.subscriptions) }
    func author(_ id: String) -> ReaderAuthor? { authors.first { $0.id == id } }

    static func decode(_ data: Data) throws -> Self {
        let result = try JSONDecoder().decode(Self.self, from: data)
        var ids = Set<String>(), links = Set<URL>(), handles = Set<String>()
        guard result.schema == 1, result.version > 0, result.authors.count <= 300 else { throw FetchError.malformed }
        for a in result.authors {
            if let mirror = a.mirror {
                guard handles.insert(mirror.handle.lowercased()).inserted,
                      a.sources.contains(where: { $0.kind == .x && $0.page.absoluteString == "https://x.com/\(mirror.handle)" })
                else { throw FetchError.malformed }
            }
            guard ids.insert(a.id).inserted, a.id.matches("^[a-z0-9-]{2,64}$"),
                  !a.name.trimmed.isEmpty, !a.role.trimmed.isEmpty, AuthorSource.safe(a.evidence),
                  !a.sources.isEmpty, Set(a.sources.map(\.id)).count == a.sources.count,
                  a.sources.allSatisfy({ $0.valid && links.insert($0.page).inserted }) else { throw FetchError.malformed }
        }
        return result
    }
    static let packaged: Self = {
        if let url = Bundle.main.url(forResource: "AuthorDirectory", withExtension: "json"),
           let data = try? Data(contentsOf: url), let directory = try? decode(data) { return directory }
        return Self(schema: 1, version: 0, reviewed: "", authors: [])
    }()
}

extension StringProtocol {
    var authorKey: String {
        String(self).folding(options: [.widthInsensitive, .diacriticInsensitive, .caseInsensitive],
                             locale: Locale(identifier: "en_US_POSIX")).filter { $0.isLetter || $0.isNumber }
    }
}
extension String {
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
}

struct AuthorPost: Identifiable, Codable, Equatable {
    let authorID: String
    let platform: AuthorPlatform
    let originalID: String
    let link: URL
    let published: Date
    var dateOnly = false
    let text: String
    var mirrorInfo: MirrorInfo?
    var relevant: Bool { mirrorInfo?.isAI ?? true }
    var mirrorLink: URL? {
        guard platform == .mirror, let handle = link.pathComponents.dropFirst().first,
              handle.matches("^[a-zA-Z0-9_]{1,15}$"), originalID.matches("^[1-9][0-9]{0,19}$"),
              link.absoluteString == "https://x.com/\(handle)/status/\(originalID)" else { return nil }
        return URL(string: "https://nitter.gq/\(handle)/status/\(originalID)")
    }
    var id: String { authorID + "/" + platform.rawValue + "/" + originalID }
    var stamp: String {
        if !dateOnly { return published.display("yyyy-MM-dd HH:mm") }
        return String(ISO8601DateFormatter().string(from: published).prefix(10)) + " · 原站日期"
    }
}

struct AuthorBatch {
    var posts: [AuthorPost]
    var examined: Int
    var notice: String?
    var ttl: TimeInterval?
}

enum AuthorContent {
    // Do not infer a topic from a person's job, handle, linked page, quote or URL.
    static func isAI(_ value: String) -> Bool {
        let body = value.replacingOccurrences(of: #"https?://\S+|@[\w.-]+"#, with: " ", options: .regularExpression)
        return body.matches(#"(?i)(?<![a-z0-9_])(ai|agi|genai|llms?|openai|anthropic|deepmind|chatgpt|(?:micro)?gpt(?:-?\d\w*)?|deepseek|qwen\d*|gemini \d+|sora \d+|claude (?:code|opus|sonnet|haiku)|codex|copilot studio|vertex ai|bedrock agents?|agentic ai|llama [0-9]|vibe coding|machine learning|deep learning|reinforcement learning|neural (?:nets?|networks?)|language models?|coding agents?|foundation models?|artificial intelligence|diffusion models?|prompt engineering|transformer models?|intelligence artificielle|inteligencia artificial|künstliche intelligenz)(?![a-z_])|人工智[能慧]|機器學習|大型語言模型|深度學習|神經網路|生成式模型|生成式人工智[能慧]|深度学习|机器学习|智能体|大模型|语言模型|神经网络|具身智能|生成[系型]AI|大規模言語モデル|인공지능"#)
    }

    static func safe(_ text: String) -> Bool {
        !text.matches(#"(?i)\b(nsfw|porn(?:ography)?|gore|xxx|explicit sex|suicide instructions)\b|色情|血腥|自杀教程|裸照|成人影片|暴力虐待|[\u202A-\u202E\u2066-\u2069]"#)
    }

    static func unique(_ entries: [AuthorPost]) -> [AuthorPost] {
        var ids = Set<String>(), urls = Set<URL>(), posts = Set<String>()
        return entries.sorted { $0.published == $1.published ? $0.id < $1.id : $0.published > $1.published }.filter {
            let key = [.x, .mirror].contains($0.platform) ? "x/" + $0.originalID : $0.authorID + "/" + $0.text.authorKey
            return ids.insert($0.id).inserted && urls.insert($0.link).inserted &&
                (!$0.platform.social || posts.insert(key).inserted)
        }
    }
}
