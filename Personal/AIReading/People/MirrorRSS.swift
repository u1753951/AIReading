import Foundation

struct MirrorInfo: Codable, Equatable {
    let isAI: Bool
    let isReply: Bool
    let isQuote: Bool
    let observed: Date
}

// Only accept the publisher's RSS 2.0 author channel. Never follow an embedded URL or
// render HTML. Article previews, cards and nested citations aren't the author's words.
final class MirrorRSS: NSObject, XMLParserDelegate {
    private var stack = [String]()
    private var fields = [String:String]()
    private var items = [[String:String]]()
    private var current = [String:String]()
    private var value = ""
    private var invalid = false
    private var sawChannel = false

    static func parse(_ data: Data, for channel: AuthorChannel, now: Date) throws -> AuthorBatch {
        let source = channel.source
        guard source.kind == .mirror, source.valid, data.count <= 3_000_000,
              let xml = String(data: data, encoding: .utf8), !xml.contains("\0"),
              !xml.matches(#"(?i)<!\s*(?:doctype|entity)"#) else { throw AuthorFailure.invalid }
        let feed = MirrorRSS(), parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = feed
        guard parser.parse(), !feed.invalid, feed.stack.isEmpty,
              feed.fields["title"] == source.title, feed.fields["link"] == source.page.absoluteString,
              feed.fields["self"] == source.feed?.absoluteString, !feed.items.isEmpty,
              let ttl = Int(feed.fields["ttl"] ?? "40"), (0...525600).contains(ttl)
        else { throw AuthorFailure.invalid }

        var posts = [AuthorPost](), rejected = 0, filtered = 0
        for item in feed.items {
            // Older items use the full mirror permalink as the GUID. Normalize only when it
            // exactly matches the checked item URL, including its bound account.
            let id = item["link"]?.components(separatedBy: "/").last ?? ""
            guard item["creator"] == "@" + source.handle, let guid = item["guid"],
                  id.matches("^[1-9][0-9]{0,19}$"), guid == id || guid == item["link"],
                  item["link"] == source.page.absoluteString + "/status/" + id,
                  let url = URL(string: "https://x.com/\(source.handle)/status/\(id)"),
                  source.accepts(url, externalID: id),
                  let stamp = item["pubDate"], let date = FeedTools.parseDate(stamp), date <= now,
                  let title = item["title"], let html = item["description"],
                  html.hasPrefix("<p>"), let end = html.range(of: "</p>", options: .caseInsensitive)
            else { rejected += 1; continue }
            let body = String(html[..<end.lowerBound].dropFirst(3))
            guard !body.matches(#"(?i)<(?:blockquote|hr|footer|cite|script|style|iframe|object|p)\b"#)
            else { rejected += 1; continue }
            let text = body.plain
            let repost = #"(?i)^(?:pinned:\s*)?(?:RT\b|reposted\b|retweet\b|via @|转发|轉發)"#
            guard !title.matches(repost), !text.matches(repost), AuthorContent.safe(text), AuthorContent.safe(title)
            else { filtered += 1; continue }
            let own = body.replacingOccurrences(of: #"(?is)<a\b[^>]*>.*?</a>"#, with: " ", options: .regularExpression).plain
            let info = MirrorInfo(isAI: AuthorContent.isAI(own), isReply: title.matches(#"(?i)^(?:pinned:\s*)?R to @"#),
                                  isQuote: html.matches(#"(?i)<blockquote\b"#), observed: now)
            posts.append(AuthorPost(authorID: channel.person, platform: .mirror, originalID: id, link: url,
                                    published: date, text: text, mirrorInfo: info))
        }
        guard rejected < feed.items.count else { throw AuthorFailure.invalid }
        let count = filtered + rejected
        return AuthorBatch(posts: AuthorContent.unique(posts), examined: feed.items.count,
                           notice: count == 0 ? nil : "已略过 \(count) 条转发、敏感或无法核验的记录",
                           ttl: TimeInterval(max(10, ttl)) * 60)
    }

    private func fail(_ parser: XMLParser) {
        invalid = true
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI ns: String?,
                qualifiedName: String?, attributes attrs: [String:String]) {
        let name: String
        switch ns ?? "" {
        case "": name = element
        case "http://purl.org/dc/elements/1.1/" where element == "creator": name = "dc:creator"
        case "http://www.w3.org/2005/Atom" where element == "link": name = "atom:link"
        default: name = "_"
        }
        if stack.isEmpty {
            guard name == "rss", attrs["version"] == "2.0" else { return fail(parser) }
        } else if stack.count == 1 {
            guard name == "channel", !sawChannel else { return fail(parser) }
            sawChannel = true
        } else if stack.count == 2 {
            if name == "item" {
                guard items.count < 120 else { return fail(parser) }
                current = [:]
            } else if name == "atom:link", attrs["rel"] == "self" {
                guard fields["self"] == nil, let href = attrs["href"] else { return fail(parser) }
                fields["self"] = href
            }
        } else if stack.count > 3 || (stack.last != "item" && stack.last != "image") {
            return fail(parser)
        }
        stack.append(name)
        value = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        value += string
        if value.utf8.count > 160_000 { fail(parser) }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        guard let s = String(data: block, encoding: .utf8) else { return fail(parser) }
        self.parser(parser, foundCharacters: s)
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        guard let name = stack.popLast() else { return fail(parser) }
        if stack.last == "channel" {
            if name == "item" { items.append(current) }
            if ["title", "link", "ttl"].contains(name), fields.updateValue(value.trimmed, forKey: name) != nil { fail(parser) }
        } else if stack.last == "item", ["title", "link", "guid", "description", "pubDate", "dc:creator"].contains(name) {
            let key = name == "dc:creator" ? "creator" : name
            if current.updateValue(value.trimmed, forKey: key) != nil { fail(parser) }
        }
        value = ""
    }
}
