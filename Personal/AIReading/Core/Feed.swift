import Foundation

enum FetchError: LocalizedError {
    case badStatus(Int), malformed, noVideos, limited, oversized
    var errorDescription: String? {
        switch self {
        case .badStatus(let status): return "站点暂不可用（HTTP \(status)）"
        case .malformed: return "订阅格式已变化或内容不完整"
        case .noVideos: return "暂未取得可直达的原视频"
        case .limited: return "平台暂未返回视频详情"
        case .oversized: return "响应过大，已停止处理"
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    func capture(_ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: self) else { return nil }
        return String(self[range])
    }

    // Treat feed markup as text. Do not render remote HTML or follow embedded links.
    var plain: String {
        var value = replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</p>|<br\s*/?>|</li>|</h[1-6]>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&rsquo;", "’"), ("&ndash;", "–"), ("&mdash;", "—")] {
            value = value.replacingOccurrences(of: entity, with: char)
        }
        if value.contains("&#"), let regex = try? NSRegularExpression(pattern: #"&#(x?[a-fA-F0-9]+);"#) {
            let original = value
            let result = NSMutableString(string: original)
            for match in regex.matches(in: original, range: NSRange(original.startIndex..., in: original)).reversed() {
                guard let range = Range(match.range(at: 1), in: original) else { continue }
                let token = String(original[range])
                let number = token.hasPrefix("x") ? Int(token.dropFirst(), radix: 16) : Int(token)
                if let number, let scalar = Unicode.Scalar(number) {
                    result.replaceCharacters(in: match.range, with: String(scalar))
                }
            }
            value = result as String
        }
        return value.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\n\s*"#, with: "\n", options: .regularExpression).trimmed
    }

    var aiHeadline: Bool {
        range(of: #"(?i)(?<![a-z])ai(?![a-z])|openai|gpt|llm\b|人工智能|机器人|智能体|语言模型|大模型|具身智能|深度学习|机器学习|神经网络|大语言|豆包|文心一言|通义千问|千问|智谱|稀宇|小艺伴随|世界模型|视频模型|智能助手|深度求索|深度合成|codex|deepseek|gemini|gemma\b|claude|anthropic|midjourney|perplexity|copilot|chatbot|seedance|comfyui|seedworld|qwen|grok\b|minimax|deepmind|cursor\b|vibe coding"#,
              options: .regularExpression) != nil
    }

    var https: URL? {
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.host != nil else { return nil }
        return url
    }
}

enum FeedTools {
    static let rfcDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    static func parseDate(_ text: String) -> Date? {
        var value = text.trimmed
        for (suffix, zone) in [(" PST", " -0800"), (" PDT", " -0700"), (" GMT", " +0000"), (" UTC"," +0000")] {
            if value.hasSuffix(suffix) {
                value = String(value.dropLast(suffix.count)) + zone
                break
            }
        }
        return rfcDate.date(from: value)
    }

    static func seconds(_ text: String) -> Int? {
        let components = text.split(separator: ":").compactMap { Int($0) }
        guard !components.isEmpty, components.count <= 3, components.allSatisfy({ (0...86400).contains($0) }) else { return nil }
        let value = components.reduce(0) { $0 * 60 + $1 }
        return (1...86400).contains(value) ? value : nil
    }

    static func canonical(_ text: String) -> URL? {
        guard let url = text.https,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.fragment = nil
        if let items = parts.queryItems {
            let retained = items.filter { !$0.name.lowercased().hasPrefix("utm_") && !["spm_id_from", "entry"].contains($0.name) }
            parts.queryItems = retained.isEmpty ? nil : retained
        }
        if parts.path.hasSuffix("/") && parts.path.count > 1 { parts.path.removeLast() }
        return parts.url
    }

    static func picture(_ text: String) -> URL? {
        var value = text.trimmed.replacingOccurrences(of: "&amp;", with: "&")
        if value.hasPrefix("//") { value = "https:" + value }
        if value.hasPrefix("http://") { value = "https://" + value.dropFirst(7) }
        return value.https
    }
}

// Only direct children of an RSS item are used. Nested advertisement titles,
// dates and links are never treated as episode metadata.
struct FeedRow {
    var values: [String: String] = [:]
    var picture: URL?
    var media: URL?
    subscript(_ key: String) -> String { values[key]?.trimmed ?? "" }

    func makeStory(source: Source, now: Date) -> Story? {
        guard let link = FeedTools.canonical(self["link"]),
              let published = FeedTools.parseDate(self["pubDate"]), published <= now,
              now.timeIntervalSince(published) < 60 * 86_400 else { return nil }
        let title = String(self["title"].plain.prefix(230))
        guard !title.isEmpty else { return nil }
        let author = self["dc:creator"].isEmpty ? source.name : self["dc:creator"].plain
        if source == .bili { return nil }
        if source == .ithome || source == .ifanr {
            guard title.aiHeadline else { return nil }
        }
        let encoded = self["content:encoded"]
        let html = String((encoded.isEmpty || source.medium == .video ? self["description"] : encoded).prefix(16_000))
        let firstImage = html.capture(#"<img\b[^>]*?\bsrc=["']([^"']+)["']"#).flatMap(FeedTools.picture)
        let excerpt = String(html.plain.prefix(1400))
        if source.medium == .video {
            guard let media, link.host == "twit.tv", link.path.contains("/episodes/"),
                  media.pathExtension.lowercased() == "mp4" else { return nil }
            return Story(source: source, title: title, author: "TWiT", published: published,
                         link: link, image: picture, excerpt: excerpt,
                         duration: FeedTools.seconds(self["itunes:duration"]), media: media)
        }
        return Story(source: source, title: title, author: author, published: published, link: link,
                     image: picture ?? firstImage, excerpt: excerpt)
    }
}

final class RSSReader: NSObject, XMLParserDelegate {
    private var depth = 0
    private var current: FeedRow?
    private var buffer = ""
    private var rows: [FeedRow] = []
    private var foundChannel = false
    private var reachedLimit = false

    static func parse(_ data: Data, source: Source, now: Date = .now) throws -> [Story] {
        let reader = RSSReader()
        let xml = XMLParser(data: data)
        xml.shouldResolveExternalEntities = false
        xml.externalEntityResolvingPolicy = .never
        xml.delegate = reader
        guard xml.parse() || reader.reachedLimit, reader.foundChannel else { throw FetchError.malformed }
        var seen = Set<String>()
        let stories = reader.rows.compactMap { $0.makeStory(source: source, now: now) }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.published > $1.published }
        if !reader.rows.isEmpty && reader.rows.allSatisfy({ FeedTools.parseDate($0["pubDate"]) == nil }) {
            throw FetchError.malformed
        }
        return Array(stories.prefix(source == .bili ? 10 : 24))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        if elementName == "channel" { foundChannel = true }
        if current == nil && elementName == "item" {
            current = FeedRow()
            depth = 0
        } else if current != nil {
            depth += 1
            if depth == 1 {
                buffer = ""
                switch elementName {
                case "media:thumbnail", "itunes:image":
                    current?.picture = FeedTools.picture(attrs["url"] ?? attrs["href"] ?? "")
                case "media:content","enclosure":
                    if attrs["medium"] == "image" || attrs["type"]?.hasPrefix("image/") == true {
                        current?.picture = FeedTools.picture(attrs["url"] ?? "")
                    } else if attrs["type"]?.hasPrefix("video/") == true {
                        current?.media = attrs["url"]?.https
                    }
                default: break
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if depth == 1 && buffer.utf8.count < 50_000 { buffer += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if depth == 1, let string = String(data: CDATABlock, encoding: .utf8) {
            self.parser(parser, foundCharacters: string)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard current != nil else { return }
        if depth == 0 && elementName == "item" {
            if let current { rows.append(current) }
            current = nil
            if rows.count >= 100 {
                reachedLimit = true
                parser.abortParsing()
            }
        } else {
            if depth == 1 { current?.values[elementName] = buffer }
            depth -= 1
        }
    }
}

