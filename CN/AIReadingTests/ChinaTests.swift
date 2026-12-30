import XCTest
import AVFoundation
@testable import AIReading

private actor OfflineAuthors: AuthorRequesting {
    var calls = 0
    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        calls += 1
        throw URLError(.notConnectedToInternet)
    }
}

@MainActor final class ChinaTests: XCTestCase {
    func testSixDirectBindingsAndRejectedImpostors() throws {
        let book = AuthorDirectory.packaged
        XCTAssertEqual(book.authors.count, 6)
        XCTAssertEqual(Set(book.channels.map(\.source.feed)).count, 6)
        let channel = try XCTUnwrap(book.author("yiqixing")?.subscriptions.first)
        let source = channel.source
        XCTAssertFalse(source.accepts(source.page, externalID:"x"))
        XCTAssertFalse(source.accepts(source.feed, externalID:"x"))
        XCTAssertFalse(source.accepts(URL(string:"https://www.lixueduan.com.evil.test/posts/ai/1/")!, externalID:"x"))
        let row = "<item><author>意琦行</author><title>vLLM 调度</title><link>\(source.proof)</link><pubDate>Tue, 08 Dec 2026 00:00:00 +0000</pubDate></item>"
        let bad = row.replacingOccurrences(of:"意琦行",with:"同名投稿人")
        let irrelevant = row.replacingOccurrences(of:"vLLM 调度",with:"日常散步")
        let xml = "<rss><channel><title>\(source.title)</title>\(row)\(bad)\(irrelevant)</channel></rss>"
        let doc = try AuthorXML.read(Data(xml.utf8))
        let time = try XCTUnwrap(AuthorClient.time("2026-12-30T00:00:00Z"))
        let result = try doc.batch(channel,now:time)
        XCTAssertEqual(result.posts.map(\.link), [source.proof])
        XCTAssertNotNil(result.notice)
        XCTAssertFalse(AuthorContent.isAI("https://example.com/AI @openai 日常随笔"))
        XCTAssertThrowsError(try AuthorXML.read(Data(("<!DOCTYPE foo>"+xml).utf8)))
        var changed = channel.source
        changed.title = "另一个网站"
        XCTAssertThrowsError(try doc.batch(AuthorChannel(person:channel.person,source:changed),now:time))
        var duplicate = book
        duplicate.authors.append(book.authors[0])
        XCTAssertThrowsError(try AuthorDirectory.decode(JSONEncoder().encode(duplicate)))
    }

    func testOfflineTitlesFollowAndRevocationSurviveRestart() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = file.appendingPathExtension("authors")
        defer { try? FileManager.default.removeItem(at:file); try? FileManager.default.removeItem(at:cache) }
        let service = OfflineAuthors()
        let book = AuthorDirectory.packaged
        let channel = try XCTUnwrap(book.author("yiqixing")?.subscriptions.first)
        let earlier = Date().addingTimeInterval(-15 * 86400)
        let link = channel.source.proof
        let post = AuthorPost(authorID:channel.person,platform:.blog,originalID:link.absoluteString,link:link,published:earlier,text:"vLLM 调度测试")
        var data = AuthorPreferences()
        data.enabled = true
        data.results[channel.id] = AuthorResult(binding:channel.source.binding, success:earlier, posts:[post])
        try JSONEncoder().encode(data).write(to:cache)
        let people = PeopleStore(file:cache,service:service)
        try Snapshot.save(Library(subscriptionConsent:true),to:file)
        let store = ReadingStore(file:file,people:people)
        people.follow(channel.person)
        let refreshed = await people.refresh(manual:true)
        XCTAssertFalse(refreshed)
        XCTAssertEqual(people.failedCount,6)
        let count = await service.calls
        XCTAssertEqual(count,6)
        XCTAssertEqual(people.posts,[post])
        let story = try XCTUnwrap(store.discovery.first { $0.source == .column })
        XCTAssertTrue(store.canOpen(story))
        store.save(story)
        store.chooseSubscriptions(false)
        XCTAssertFalse(store.canOpen(story))
        let after = ReadingStore(file:file,people:PeopleStore(file:cache,service:service))
        await after.activate()
        let stopped = await service.calls
        XCTAssertEqual(stopped,count)
        XCTAssertEqual(after.people.posts,[post])
        XCTAssertEqual(after.people.follows.map(\.id),[channel.person])
        XCTAssertFalse(after.canOpen(story))
        XCTAssertNotNil(after.library.mark(story).saved)
        try await after.eraseLocalData()
        XCTAssertNil(after.library.subscriptionConsent)
        XCTAssertTrue(after.people.posts.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath:cache.path))
    }

    func testBundledLessonsHaveVideoTracksWithoutAudio() async throws {
        XCTAssertEqual(Workshop.lessons.count,2)
        for lesson in Workshop.lessons {
            let url = try XCTUnwrap(Bundle.main.url(forResource:lesson.link.lastPathComponent,withExtension:"mp4"))
            let asset = AVURLAsset(url:url)
            let video = try await asset.loadTracks(withMediaType:.video)
            let audio = try await asset.loadTracks(withMediaType:.audio)
            let duration = try await asset.load(.duration)
            XCTAssertEqual(video.count,1)
            XCTAssertTrue(audio.isEmpty)
            XCTAssertEqual(duration.seconds,32,accuracy:0.1)
        }
    }
}
