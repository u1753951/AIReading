import Foundation

/// Public DataCite audiovisual records. Only TIB AV-Portal metadata matching
/// the DOI prefix, numeric media ID, original landing URL and year is retained.
enum TalkFeed {
    // Only these individually checked video landing pages may appear in
    // this build. DataCite metadata was retrieved on 2026-12-30 (CC0).
    static let checked: [Source: [String: (title: String, year: Int)]] = [
        .aiTalks: [
            "10.5446/72792": ("Artificial intelligence for agricultural landscape", 2026),
            "10.5446/72258": ("AI.D - Inclusive Artificial Intelligence", 2025),
            "10.5446/71757": ("Node Reduction through Artificial Intelligence Inferences using Graphology and SigmaJS: A Case Study on Hypertextual Conversations in Freight Train Graffiti in the North American Region.", 2024),
            "10.5446/71248": ("Will the first Artificial General Intelligence (AGI) instance be free or open-source software?", 2024),
            "10.5446/71325": ("A Principled Component Analysis of Open Source Artificial Intelligence", 2024),
            "10.5446/63163": ("Artificial Intelligence and related fields", 2023),
            "10.5446/63162": ("Modal logic and artificial intelligence", 2023),
            "10.5446/63157": ("Overview of Artificial Intelligence", 2023),
        ],
        .mlTalks: [
            "10.5446/74223": ("Machine Learning Models with Uncertainty Quantification", 2026),
            "10.5446/74219": ("Where can your spatial model be trusted? Reliable validation of spatial machine learning", 2026),
            "10.5446/74208": ("Flood detection using satellite data (Part II: Machine learning)", 2026),
            "10.5446/74234": ("Mapping the global forest diameter spectrum using a machine learning approach- Video abstract", 2026),
            "10.5446/67624": ("Automatisierte Bestimmung der Straßenbeschaffenheit mit Machine Learning", 2024),
            "10.5446/67613": ("Einsatz von Machine Learning zur Erstellung von XPlanGML", 2024),
            "10.5446/70455": ("Webinar: Machine Learning methods for census data: lessons learned from mapping global livestock dynamics at 1 km resolution 2000-2022", 2025),
            "10.5446/72660": ("Interpretable Machine Learning", 2024),
        ],
    ]

    // The signed-in state and content of other apps never participate.
    // A failed connection may still offer public metadata included in this
    // binary. Never use this in place of a denied or withdrawn record.
    static func offline(_ source: Source, error: Error, at date: Date) -> [Story] {
        guard let network = error as? URLError,
              [.timedOut, .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
               .cannotConnectToHost, .dnsLookupFailed].contains(network.code),
              let entries = checked[source] else { return [] }
        return entries.keys.sorted().compactMap { doi in
            guard let entry = entries[doi], let code = doi.split(separator: "/").last,
                  let link = URL(string: "https://av.tib.eu/media/" + code) else { return nil }
            return Story(source: source, title: entry.title, author: "TIB AV-Portal", published: date,
                         link: link, videoYear: entry.year, videoDOI: doi, bundledReference: true)
        }
    }

    static func url(topic: String) -> URL? {
        URL(string: "https://api.datacite.org/dois?query=titles.title%3A%22\(topic)%22&resource-type-id=audiovisual&prefix=10.5446&page%5Bsize%5D=8&fields%5Bdois%5D=titles,types,publicationYear,url")
    }

    private struct Page: Decodable {
        let data: [Record]
        struct Record: Decodable {
            let id: String
            let attributes: Attributes
        }
        struct Attributes: Decodable {
            let titles: [Title]?
            let types: Kind?
            let publicationYear: Int?
            let url: String?
        }
        struct Title: Decodable { let title: String? }
        struct Kind: Decodable { let resourceTypeGeneral: String? }
    }

    static func parse(_ data: Data, source: Source, previous: [Story], now: Date = Date()) throws -> [Story] {
        guard source.medium == .video, data.count < 4_000_000,
              let page = try? JSONDecoder().decode(Page.self, from: data) else { throw FetchError.malformed }
        let thisYear = Calendar(identifier: .gregorian).component(.year, from: now)
        var seen = Set<String>()
        var talks = [Story]()
        for record in page.data {
            let row = record.attributes
            guard let number = record.id.capture(#"^10[.]5446/([0-9]{1,10})$"#),
                  row.types?.resourceTypeGeneral == "Audiovisual", let year = row.publicationYear,
                  (1900...thisYear).contains(year), let title = row.titles?.first?.title?.plain,
                  checked[source]?[record.id]?.title == title, checked[source]?[record.id]?.year == year,
                  let string = row.url,
                  string == "https://av.tib.eu/media/" + number, let link = string.https,
                  seen.insert(record.id).inserted else { continue }
            let firstSeen = previous.first { $0.link == link }?.published ?? now
            talks.append(Story(source: source, title: title, author: "TIB AV-Portal",
                               published: firstSeen, link: link, videoYear: year, videoDOI: record.id))
        }
        guard !talks.isEmpty else { throw FetchError.noVideos }
        return talks
    }
}
