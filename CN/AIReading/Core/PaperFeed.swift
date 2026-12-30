import Foundation

/// One public query for the whole catalog. No device identifiers, byline
/// selections, personal search text or interests are added to the request.
enum PaperFeed {
    static func url(at now: Date) -> URL? {
        let since = now.addingTimeInterval(-21 * 86400).display("yyyy-MM-dd")
        let until = now.display("yyyy-MM-dd")
        return URL(string: "https://api.crossref.org/works?query.title=artificial%20intelligence&filter=type:journal-article,from-pub-date:\(since),until-pub-date:\(until)&sort=published&order=desc&rows=30&select=DOI,title,author,published,container-title")
    }

    private struct Response: Decodable {
        let message: Page
        struct Page: Decodable { let items: [Work] }
    }
    private struct Work: Decodable {
        let DOI: String?
        let title: [String]?
        let author: [Byline]?
        let published: [String: [[Int]]]?
        let journal: [String]?
        enum CodingKeys: String, CodingKey {
            case DOI, title, author, published
            case journal = "container-title"
        }
    }
    private struct Byline: Decodable {
        let given: String?
        let family: String?
        let name: String?
        var credit: String {
            if let name, !name.trimmed.isEmpty { return name.plain }
            return [given, family].compactMap { $0 }.joined(separator: " ").plain
        }
    }

    static func parse(_ data: Data, now: Date = Date()) throws -> [Story] {
        guard data.count <= 4_000_000 else { throw FetchError.oversized }
        guard let page = try? JSONDecoder().decode(Response.self, from: data).message else { throw FetchError.malformed }
        let calendar = Calendar(identifier: .gregorian)
        var seen = Set<String>()
        var stories = [Story]()
        for item in page.items {
            guard let title = item.title?.first?.plain, title.aiHeadline, title.count <= 900,
                  let parts = item.published?["date-parts"]?.first, parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
                  calendar.component(.day, from: date) == parts[2], date <= now,
                  let doi = item.DOI, doi.count < 512,
                  doi.range(of: #"^10\.[0-9]{4,9}/[-._;()/:A-Za-z0-9]+$"#, options: .regularExpression) != nil,
                  !doi.contains("/.."), !doi.contains("//"), let link = ("https://doi.org/" + doi).https,
                  seen.insert(doi.lowercased()).inserted else { continue }
            var unique = Set<String>()
            let authors = (item.author ?? []).map(\.credit).filter { !$0.isEmpty && $0.count <= 200 && unique.insert($0).inserted }
            stories.append(Story(source: .papers, title: title, author: authors.joined(separator: " · "),
                                 published: date, link: link, authors: authors, journal: item.journal?.first?.plain))
        }
        guard page.items.isEmpty || !stories.isEmpty else { throw FetchError.malformed }
        return stories
    }
}
