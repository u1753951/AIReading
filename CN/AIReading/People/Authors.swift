import Foundation

enum AuthorPlatform: String, Codable {
    case blog
    var name: String { "作者订阅" }
}

struct AuthorSource: Codable, Equatable, Identifiable {
    var kind: AuthorPlatform
    var page: URL
    var proof: URL
    var feed: URL
    var title: String
    var byline: String?
    var pattern: String
    var license: String
    var id: String { kind.rawValue }
    var label: String { page.host ?? kind.name }
    var attribution: String { byline.map { "订阅署名 · " + $0 } ?? "原站专栏 · 未逐篇署名" }
    var licenseName: String { "CC " + license.uppercased() + " 4.0" }
    var licenseURL: URL { URL(string: "https://creativecommons.org/licenses/" + license + "/4.0/deed.zh-hans")! }
    var binding: String { [page.absoluteString, feed.absoluteString, title, byline ?? "", pattern, license].joined(separator: "\n") }

    static func safe(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil &&
        url.host?.contains(".") == true && url.fragment == nil && !url.absoluteString.contains("\\")
    }

    var valid: Bool {
        guard [page, proof, feed].allSatisfy({ Self.safe($0) && $0.query == nil && $0.host == page.host }),
              page.path == "/", feed.path != page.path, !title.trimmed.isEmpty, byline?.trimmed != "",
              ["by-nc", "by-nc-sa", "by-nc-nd", "by"].contains(license),
              pattern.hasPrefix("^/"), pattern.hasSuffix("$"),
              (try? NSRegularExpression(pattern: pattern)) != nil else { return false }
        return accepts(proof, externalID: proof.absoluteString)
    }

    func accepts(_ url: URL, externalID: String) -> Bool {
        guard Self.safe(url), url.host == page.host, url.query == nil, url.path != page.path,
              url.path != "/", url.path != feed.path, !externalID.isEmpty,
              !url.absoluteString.contains("%"), !url.path.contains(".."),
              url.absoluteString.utf8.count <= 400 else { return false }
        return url.path.matches(pattern)
    }
}

struct ReaderAuthor: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var alias: String
    var role: String
    let evidence: URL
    var sources: [AuthorSource]
    var initials: String {
        let words = name.split(separator: " ")
        if words.count > 1 { return String(name.prefix(1)) + String(words.last!.prefix(1)) }
        return String(name.prefix(1))
    }
    func matches(_ search: String) -> Bool {
        let values = [name, alias, role] + sources.flatMap { [$0.title, $0.kind.name, $0.label] }
        let haystack = values.joined(separator: " ").authorKey
        return search.split(whereSeparator: \.isWhitespace).allSatisfy { $0.authorKey.isEmpty || haystack.contains($0.authorKey) }
    }
    var subscriptions: [AuthorChannel] {
        sources.map { AuthorChannel(person: id, source: $0) }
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
        var ids = Set<String>(), links = Set<URL>()
        guard result.schema == 1, result.version > 0, result.authors.count <= 300 else { throw FetchError.malformed }
        for a in result.authors {
            guard ids.insert(a.id).inserted, a.id.matches("^[a-z0-9-]{2,64}$"),
                  !a.name.trimmed.isEmpty, !a.role.trimmed.isEmpty, AuthorSource.safe(a.evidence),
                  !a.sources.isEmpty, a.evidence.host == a.sources.first?.page.host, Set(a.sources.map(\.id)).count == a.sources.count,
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
}

enum AuthorContent {
    // Do not infer a topic from a person's job, handle, linked page, quote or URL.
    static func isAI(_ value: String) -> Bool {
        let body = value.replacingOccurrences(of: #"https?://\S+|@[\w.-]+"#, with: " ", options: .regularExpression)
        return body.matches(#"(?i)(?<![a-z0-9_])(ai|agi|genai|vllm|llms?|openai|codex|deep learning|vibe coding|claude code|gemini|large language model|hugging face|comfyui|ollama|stable diffusion|langchain|agentic ai|ai agent|llama|multimodal|rag|transformers?|anthropic|deepmind|chatgpt|(?:micro)?gpt(?:-?\d\w*)?|deepseek|qwen\d*|gemini \d+|sora \d+|claude (?:code|opus|sonnet|haiku)|codex (?:app|cli|agent)|machine learning|deep learning|reinforcement learning|neural (?:nets?|networks?)|language models?|coding agents?|foundation models?|artificial intelligence|diffusion models?|prompt engineering|transformer models?|intelligence artificielle|inteligencia artificial|künstliche intelligenz)(?![a-z_])|人工智[能慧]|機器學習|大型語言模型|深度學習|神經網路|生成式模型|生成式人工智[能慧]|深度学习|机器学习|智能体|大模型|多模态模型|大语言模型|语言模型|模型推理|向量检索|模型训练|文生图|推理模型|检索增强生成|通义千问|提示词|神经网络|具身智能|生成[系型]AI|大規模言語モデル|인공지능"#)
    }

    static func safe(_ text: String) -> Bool {
        !text.matches(#"(?i)\b(nsfw|porn(?:ography)?|gore|xxx|explicit sex|suicide instructions)\b|色情|血腥|自杀教程|裸照|成人影片|暴力虐待|量化系统|炒股|炒币|攻破.{1,12}猜想|套现|翻墙|代购|付费推广|[\u202A-\u202E\u2066-\u2069]"#)
    }

    static func unique(_ entries: [AuthorPost]) -> [AuthorPost] {
        var ids = Set<String>(), urls = Set<URL>(), posts = Set<String>()
        return entries.sorted { $0.published == $1.published ? $0.id < $1.id : $0.published > $1.published }.filter {
            let key = $0.authorID + "/" + $0.text.authorKey
            return ids.insert($0.id).inserted && urls.insert($0.link).inserted &&
                posts.insert(key).inserted
        }
    }
}
