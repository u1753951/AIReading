import XCTest
@testable import AIReading

final class LiveTests: XCTestCase {
    func testThreePublicQueriesWithoutCredentials() async throws {
        let feeder = PublicFeed()
        await withTaskGroup(of: Void.self) { group in
            for source in Source.subscriptions {
                group.addTask {
                    do {
                        let rows = try await feeder.fetch(source, previous: []).stories
                        print("PUBLIC \(source.id) count=\(rows.count) withByline=\(rows.filter { !$0.authors.isEmpty }.count)")
                        XCTAssertFalse(rows.isEmpty)
                        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
                        XCTAssertTrue(rows.allSatisfy { $0.source == source && $0.excerpt.isEmpty && $0.link.scheme == "https" })
                        if source == .papers {
                            XCTAssertTrue(rows.allSatisfy { $0.link.host == "doi.org" })
                            XCTAssertTrue(rows.contains { !$0.authors.isEmpty })
                        } else {
                            XCTAssertTrue(rows.allSatisfy { $0.link.host == "av.tib.eu" && $0.videoDOI != nil && $0.videoYear != nil })
                        }
                    } catch { XCTFail("PUBLIC \(source.id) \(error.localizedDescription)") }
                }
            }
        }
    }
}
