import XCTest
@testable import AIReading

final class AuthorLiveTests: XCTestCase {
    // Opt-in only. Use a separate test device and leave at least the published RSS TTL
    // between runs, including the app's own refresh. No user preferences are inspected.
    func testPublicMirrorFeeds() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ALLOW_PUBLIC_MIRROR_TEST"] == "1")
        let channels = AuthorDirectory.packaged.channels.filter { $0.source.kind == .mirror }
        XCTAssertTrue(channels.contains { $0.source.handle == "thsottiaux" })
        XCTAssertGreaterThan(channels.count,1)
        for channel in channels {
            let url = try XCTUnwrap(channel.source.feed)
            let body = try await AuthorHTTP.get(url)
            let now = Date()
            let batch = try MirrorRSS.parse(body, for: channel, now: now)
            let replay = try MirrorRSS.parse(body, for: channel, now: now)
            XCTAssertEqual(AuthorContent.unique(batch.posts + replay.posts),batch.posts)
            XCTAssertEqual(batch.posts.count,Set(batch.posts.map(\.originalID)).count)
            for post in batch.posts {
                XCTAssertEqual(post.authorID,channel.person)
                XCTAssertTrue(channel.source.accepts(post.link,externalID:post.originalID))
                XCTAssertEqual(post.mirrorLink?.absoluteString,channel.source.page.absoluteString + "/status/" + post.originalID)
            }
            print("RSS | \(channel.id) | \(batch.examined) | \(batch.posts.count) | \(batch.posts.filter(\.relevant).count)")
        }
    }

    func testGuestLinkPreview() async throws {
        let result = try await XIndex.fetch(directory:.packaged)
        print("INDEX ONLY | \(Date()) | \(result.count) | \(result.map(\.url))")
        XCTAssertTrue(result.allSatisfy { $0.url.host == "x.com" })
    }

    func testReplayCurrentPublicSocialPosts() async throws {
        for source in AuthorDirectory.packaged.channels where source.source.kind == .mastodon {
            let url = try XCTUnwrap(source.source.feed)
            let raw = try await AuthorHTTP.get(url)
            let now = Date()
            let live = try AuthorClient.social(raw, channel: source, now: now)
            let current = try XCTUnwrap(live.posts.first)
            let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [[String:Any]])
            let original = try XCTUnwrap(rows.first { ($0["id"] as? String) == current.originalID })
            func replay(_ items: [[String:Any]]) throws -> [AuthorPost] {
                try AuthorClient.social(JSONSerialization.data(withJSONObject: items), channel: source, now: now).posts
            }
            let history = try replay(rows.filter { ($0["id"] as? String) != current.originalID })
            let updated = try replay(rows + [original])
            XCTAssertEqual(updated,live.posts)
            XCTAssertEqual(Set(updated.map(\.id)).subtracting(history.map(\.id)),[current.id])
            var boost = original
            boost["reblog"] = original
            XCTAssertTrue(try replay([boost]).isEmpty)
            print("REPLAY | \(source.id) | real rows=\(rows.count) | prior=\(history.count) | current=\(updated.count) | repeat=0 | injected boost=0")
        }
    }

    func testFreshAnonymousFeeds() async throws {
        let manifest = AuthorDirectory.packaged
        XCTAssertGreaterThanOrEqual(manifest.channels.count, 8)
        let now = Date()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for c in manifest.channels where c.source.kind != .mirror {
                group.addTask {
                    do {
                        let batch = try await AuthorClient().fetch(c, now: now)
                        print("SOURCE | \(now) | \(c.id) | \(batch.examined) | \(batch.posts.count) | \(batch.notice ?? "OK")")
                        for post in batch.posts {
                            XCTAssertTrue(c.source.accepts(post.link, externalID: post.originalID))
                            XCTAssertEqual(c.person, post.authorID)
                            print("ORIGINAL | \(c.id) | \(post.originalID) | \(post.published) | \(post.link)")
                        }
                        if c.source.kind == .mastodon || c.person == "sam-altman" {
                            let sample = try XCTUnwrap(batch.posts.first)
                            let html = try await AuthorHTTP.get(sample.link)
                            XCTAssertTrue(String(decoding: html, as: UTF8.self).contains(sample.link.path))
                            if c.source.kind == .mastodon {
                                let api = try XCTUnwrap(("https://" + (sample.link.host ?? "") + "/api/v1/statuses/" + sample.originalID).https)
                                let item = try await AuthorHTTP.get(api)
                                let original = try AuthorClient.social(Data([91]) + item + Data([93]), channel: c, now: now)
                                XCTAssertEqual(original.posts.first, sample)
                            }
                            print("CHECKED | \(c.id) | \(sample.link) | 200 | \(html.count) bytes")
                        }
                    } catch {
                        print("SOURCE_ERROR | \(c.id) | \(error)")
                        if c.source.kind == .mastodon || c.person == "sam-altman" { throw error }
                    }
                }
            }
            for try await _ in group {}
        }
    }
}
