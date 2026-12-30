import XCTest
@testable import AIReading

private struct FirstRunTimeout: ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch { throw URLError(.timedOut) }
    func offline(_ source: Source, error: Error, at date: Date) -> [Story] {
        PublicFeed().offline(source, error: error, at: date)
    }
}

final class FeedTests: XCTestCase {
    let paper = #"{"message":{"items":[{"title":["Artificial Intelligence in <i>research</i>"],"DOI":"10.1234/abc","published":{"date-parts":[[2025,3,10]]},"author":[{"given":"Test","family":"One"},{"name":"Test Two"}],"container-title":["Journal"],"abstract":"DO_NOT_RETAIN"}]}}"#
    let video = #"{"data":[{"id":"10.5446/72792","attributes":{"publicationYear":2026,"types":{"resourceTypeGeneral":"Audiovisual"},"titles":[{"title":"Artificial intelligence for agricultural landscape"}],"url":"https://av.tib.eu/media/72792"}}]}"#

    func testPaperProvenanceAndNoAbstract() throws {
        let row = try XCTUnwrap(PaperFeed.parse(Data(paper.utf8)).first)
        XCTAssertEqual(row.title, "Artificial Intelligence in research")
        XCTAssertEqual(row.authors, ["Test One", "Test Two"])
        XCTAssertEqual(row.link.absoluteString, "https://doi.org/10.1234/abc")
        XCTAssertEqual(row.journal, "Journal")
        XCTAssertTrue(row.excerpt.isEmpty)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(row), as: UTF8.self).contains("DO_NOT_RETAIN"))
        for value in ["10.1234/abc?redirect=foo", "example.com", "10.1234/../x", "10.1234//external"] {
            XCTAssertThrowsError(try PaperFeed.parse(Data(paper.replacingOccurrences(of: "10.1234/abc", with: value).utf8)))
        }
        for replacement in ["[2025]", "[2025,2,30]", "[2099,1,1]"] {
            XCTAssertThrowsError(try PaperFeed.parse(Data(paper.replacingOccurrences(of: "[2025,3,10]", with: replacement).utf8)))
        }
    }

    func testVideoRequiresVerifiedPortalAndMatchingMetadata() throws {
        let data = Data(video.utf8)
        let first = try XCTUnwrap(TalkFeed.parse(data, source: .aiTalks, previous: []).first)
        XCTAssertEqual(first.videoYear, 2026)
        XCTAssertEqual(first.videoDOI, "10.5446/72792")
        XCTAssertEqual(first.bylineDate, "2026 年")
        let refreshed = try XCTUnwrap(TalkFeed.parse(data, source: .aiTalks, previous: [first]).first)
        XCTAssertEqual(first.published, refreshed.published)
        for (before, after) in [("Audiovisual", "Sound"), ("av.tib.eu","av.tib.eu.invalid"),
                                ("media/72792","media/121"), ("10.5446", "10.9999"), ("2026","2099")] {
            XCTAssertThrowsError(try TalkFeed.parse(Data(video.replacingOccurrences(of: before, with: after).utf8),
                                                    source: .aiTalks, previous: []))
        }
        XCTAssertThrowsError(try TalkFeed.parse(data, source: .papers, previous: []))
    }

    func testClearedInterestsHaveNoPersonalization() {
        let article = Handbook.articles[0]
        var preferences = Preferences()
        preferences.topics.removeAll()
        XCTAssertTrue(article.matchedTopics(preferences).isEmpty)
        XCTAssertEqual(Set(TalkFeed.checked.values.flatMap { $0.keys }).count, 16)
    }

    @MainActor func testFirstRunTimeoutRetainsOnlyVerifiedLocalCatalogAndFailsRefresh() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Snapshot.save(Library(subscriptionConsent: true), to: url)
        let store = ReadingStore(file: url, feeds: FirstRunTimeout())
        let success = await store.refresh(origin: .button)
        XCTAssertFalse(success)
        XCTAssertEqual(store.library.lastReport?.failed, 3)
        XCTAssertEqual(store.library.lastNew, 0)
        XCTAssertNil(store.library.lastSuccess)
        XCTAssertTrue(store.library.statusFor(.aiTalks).notice?.contains("随附题录") == true)
        XCTAssertEqual(store.discovery.count, 16)
        XCTAssertTrue(store.discovery.allSatisfy { $0.bundledReference == true && $0.videoYear != nil })
        let denied = PublicFeed().offline(.aiTalks, error: FetchError.badStatus(403), at: Date())
        XCTAssertTrue(denied.isEmpty)
        XCTAssertTrue(PublicFeed().offline(.papers, error: URLError(.timedOut), at: Date()).isEmpty)
        store.chooseSubscriptions(false)
        XCTAssertTrue(store.discovery.allSatisfy(\.isLocal))
    }

    func testCatalogBoundary() throws {
        XCTAssertEqual(Source.subscriptions, [.papers,.aiTalks,.mlTalks])
        XCTAssertEqual(Source.subscriptions.compactMap { $0.url?.host }, ["api.crossref.org","api.datacite.org","api.datacite.org"])
        XCTAssertNil(Source.handbook.url)
        for source in Source.subscriptions {
            let url = try XCTUnwrap(source.url)
            XCTAssertEqual(url.scheme, "https")
            XCTAssertNil(url.user)
            for forbidden in ["token", "mailto", "abstract", "email", "description", "ORCID"] {
                XCTAssertFalse(url.absoluteString.contains(forbidden))
            }
        }
    }

}
