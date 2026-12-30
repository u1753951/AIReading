import Foundation

// Only read direct RSS/Atom children. Author names on individual entries override
// a site byline. Do not assign a guest article to the site's publisher.
final class AuthorXML: NSObject, XMLParserDelegate {
    private var path = [String]()
    private var fields = [String:String]()
    private var buffer = ""
    private var rootTitle = ""
    private var rootAuthor = ""
    private var inEntry = false
    private var atom = false
    private(set) var rows = [[String:String]]()

    static func read(_ data: Data) throws -> AuthorXML {
        guard data.count <= 3_000_000, let xml = String(data: data, encoding: .utf8),
              !xml.matches(#"(?i)<!DOCTYPE|<!ENTITY"#) else { throw AuthorFailure.invalid }
        let doc = AuthorXML()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = doc
        guard parser.parse(), !doc.rootTitle.isEmpty, !doc.rows.isEmpty else { throw AuthorFailure.invalid }
        return doc
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attr: [String:String] = [:]) {
        path.append(elementName)
        if path.count > 30 { parser.abortParsing(); return }
        buffer = ""
        if path == ["feed"] { atom = true }
        if path == ["rss","channel","item"] || path == ["feed","entry"] {
            inEntry = true
            fields = [:]
        }
        if atom && path == ["feed","entry","link"], (attr["rel"] ?? "alternate") == "alternate" {
            fields["link"] = attr["href"]
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if buffer.utf8.count < 12_000 { buffer += string }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self))
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer { path.removeLast(); buffer = "" }
        if path == ["rss","channel","title"] || path == ["feed","title"] { rootTitle = buffer.trimmed }
        if path == ["feed","author","name"] { rootAuthor = buffer.trimmed }
        guard inEntry else { return }
        let depth = atom ? 2 : 3
        if path.count == depth {
            if rows.count < 50 { rows.append(fields) }
            inEntry = false
        } else if !buffer.trimmed.isEmpty {
            if path == ["feed","entry","author","name"] || path == ["rss","channel","item","author","name"] {
                setAuthor(buffer)
            } else if path.count == depth + 1 {
                if ["author","dc:creator"].contains(elementName) { setAuthor(buffer) }
                else if ["guid","link","title","published","pubDate","id","description","content","summary"].contains(elementName) {
                    fields[elementName] = buffer.trimmed
                }
            }
        }
    }
    private func setAuthor(_ text: String) {
        let by = text.trimmed.capture(#"^[^\s]+@\S+\s+\(([^()]+)\)$"#) ?? text.trimmed
        if fields["by"] != nil && fields["by"] != by { fields["by"] = "multiple" }
        else { fields["by"] = by }
    }

    func batch(_ channel: AuthorChannel, now: Date) throws -> AuthorBatch {
        let config = channel.source
        guard rootTitle == config.title else { throw AuthorFailure.invalid }
        var invalid = 0
        let posts = rows.compactMap { fields -> AuthorPost? in
            let by = fields["by"] ?? rootAuthor
            if let expected = config.byline {
                guard by == expected else { invalid += 1; return nil }
            } else if !by.isEmpty && by.authorKey != channel.person.authorKey {
                invalid += 1; return nil
            }
            var address = fields["link"] ?? ""
            // Karpathy's RSS still publishes HTTP links on its own host.
            if address.hasPrefix("http://karpathy.github.io/") { address = "https://" + address.dropFirst(7) }
            guard let raw = address.https, var parts = URLComponents(url: raw, resolvingAgainstBaseURL: false) else {
                invalid += 1; return nil
            }
            if parts.queryItems?.allSatisfy({ $0.name.hasPrefix("utm_") }) == true { parts.queryItems = nil }
            parts.fragment = nil
            let key = fields["id"] ?? fields["guid"] ?? address
            guard let url = parts.url, config.accepts(url, externalID: key),
                  let date = AuthorClient.time(fields[atom ? "published" : "pubDate"] ?? ""),
                  date <= now, let title = fields["title"]?.plain, title.count > 1 else {
                invalid += 1; return nil
            }
            guard now.timeIntervalSince(date) < 730 * 86400 else { return nil }
            let rawContent = fields["description"] ?? fields["content"] ?? fields["summary"] ?? ""
            let body = String(rawContent.prefix(5500)).replacingOccurrences(of: #"(?is)<blockquote.*?</blockquote>"#, with: " ", options: .regularExpression).plain
            let lead = title + " " + body.prefix(900)
            guard !lead.matches(#"(?i)\bguest (?:blog|post|article|author)|\bwrites about how\b|客座|本文转载|^RT "#),
                  AuthorContent.safe(title), AuthorContent.isAI(lead) else { return nil }
            return AuthorPost(authorID: channel.person, platform: .blog, originalID: key, link: url,
                              published: date, text: String(title.prefix(180)))
        }
        guard invalid != rows.count else { throw AuthorFailure.invalid }
        return AuthorBatch(posts: AuthorContent.unique(posts), examined: rows.count,
                           notice: invalid == 0 ? nil : "跳过 \(invalid) 条署名或格式不符的记录")
    }
}
