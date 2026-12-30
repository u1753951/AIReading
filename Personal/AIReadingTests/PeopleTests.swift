import XCTest
@testable import AIReading

private actor AuthorSpy: AuthorRequesting {
    enum Mode { case success, partial, offline, quota, suspended, new }
    var requests: [String] = []
    var mode = Mode.success
    func change(_ m: Mode) { mode = m }
    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        requests.append(channel.id)
        if mode == .suspended { try await Task.sleep(for: .seconds(1)) }
        if mode == .offline || (mode == .partial && channel.person == "sam-altman") { throw URLError(.notConnectedToInternet) }
        if mode == .quota { throw AuthorFailure.quota(now.addingTimeInterval(1800)) }
        let ids = mode == .new ? ["2","1","1"] : ["1","1"]
        let posts = ids.map { key in
            let url = channel.source.page.appendingPathComponent(key)
            return AuthorPost(authorID: channel.person, platform: channel.source.kind, originalID: key,
                              link: url, published: now, text: "Test AI \(key)")
        }
        return AuthorBatch(posts: posts, examined: posts.count)
    }
}

private actor SourceCounter: ReadingFeed {
    private(set) var count = 0
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        count += 1
        return Batch(stories: [])
    }
}

@MainActor
final class PeopleTests: XCTestCase {
    private func file() -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return base.appendingPathComponent("user.json")
    }
    private func pair() -> AuthorDirectory {
        var directory = AuthorDirectory.packaged
        directory.authors = directory.authors.filter { ["sam-altman","emily-bender"].contains($0.id) }
        return directory
    }
    func testDirectoryAndSearch() throws {
        let d = AuthorDirectory.packaged
        XCTAssertGreaterThanOrEqual(d.authors.count, 20)
        for (name, query) in [("thibault-sottiaux","@ThSottiaux"),("thibault-sottiaux","Thibault Sottiaux"),
                              ("sam-altman","奥特曼"),("mark-russinovich","Azure CTO"),("thomas-kurian","谷歌云"),
                              ("kai-fu-lee","Kai Fu Lee"),("emily-bender","University of Washington")] {
            XCTAssertTrue(try XCTUnwrap(d.author(name)).matches(query),query)
        }
        var duplicate = d
        duplicate.authors.append(try XCTUnwrap(d.authors.first))
        XCTAssertThrowsError(try AuthorDirectory.decode(JSONEncoder().encode(duplicate)))
        var insecure = d
        insecure.authors[0].sources[0].feed = URL(string:"http://example.com/feed")
        XCTAssertThrowsError(try AuthorDirectory.decode(JSONEncoder().encode(insecure)))
    }
    func testLegacyUpgradeConsentRevocationAndCounts() async throws {
        let path = file(), side = path.appendingPathExtension("authors")
        let feeds = SourceCounter(), spy = AuthorSpy()
        var library = Library()
        library.preferences.disabled.insert(.bili)
        let original = Story(source: .ithome, title:"AI", author:"投稿", published:.now, link:URL(string:"https://example.org/old")!)
        library.stories[original.id] = original
        library.toggleList(original, at:.now)
        library.toggleSave(original, at:.now)
        try Snapshot.save(library, to:path)
        let old = try Data(contentsOf: path)
        let people = PeopleStore(file: side, directory: pair(), service: spy)
        people.follow("sam-altman")
        let store = ReadingStore(file:path, feeds:feeds, people:people)
        await store.activate()
        await store.refresh(origin:.background)
        await people.refresh(manual:true)
        XCTAssertEqual(try Data(contentsOf:path),old)
        store.chooseSubscriptions(false)
        await store.activate(); await people.refresh(manual:true)
        let a = await spy.requests, r1 = await feeds.count
        XCTAssertEqual(a.count + r1,0)
        store.chooseSubscriptions(true, includeAuthors:true)
        for _ in 0..<100 where people.data.results.isEmpty || store.library.lastReport == nil { try await Task.sleep(for: .milliseconds(10)) }
        let b = await spy.requests, r2 = await feeds.count
        XCTAssertEqual(b,["sam-altman/blog"])
        XCTAssertEqual(r2,7)
        people.configure(articles:true, social:true)
        await people.refresh()
        let c = await spy.requests
        XCTAssertEqual(c,["sam-altman/blog","emily-bender/mastodon"])
        XCTAssertFalse(people.data.followed.contains("emily-bender"))
        store.chooseSubscriptions(false)
        let reopened = ReadingStore(file:path, feeds:feeds, people: PeopleStore(file:side,directory:pair(),service:spy))
        await reopened.activate()
        await reopened.people.refresh(manual:true)
        await reopened.refresh(origin:.list)
        await BackgroundRefresh.handle(store:reopened,schedule:{},onExpiration:{_ in},complete:{ XCTAssertFalse($0) })
        let d = await spy.requests, r3 = await feeds.count
        XCTAssertEqual(c,d)
        XCTAssertEqual(r2,r3)
        XCTAssertEqual(reopened.people.data.followed,["sam-altman"])
        XCTAssertEqual(reopened.library.mark(original),library.mark(original))
        XCTAssertTrue(reopened.library.preferences.disabled.contains(.bili))
        XCTAssertFalse(reopened.people.enabled)
        print("CONSENT legacy=nil+decline requests=0 agreed=\(r2) normal \(b.count) article + \(c.count - b.count) adult social, revoked+reopened additional=\(d.count - c.count + r3 - r2)")
    }
    func testCacheRateLimitSelectionAndCatalogRollback() async throws {
        let path = file(), spy = AuthorSpy(), timeline = pair(), start = Date()
        let p = PeopleStore(file:path, directory:timeline, service:spy)
        p.connect(true); p.configure(articles:true,social:true)
        p.follow("sam-altman")
        await p.refresh(at:start)
        XCTAssertEqual(p.posts.count,2)
        await p.refresh(manual:true,at:start)
        XCTAssertEqual(p.posts.count,2)
        await spy.change(.new)
        await p.refresh(manual:true,at:start)
        XCTAssertEqual(p.posts.count,4)
        p.block("emily-bender")
        XCTAssertEqual(p.posts.count,2)
        p.hide(try XCTUnwrap(p.posts.first))
        XCTAssertEqual(p.posts.count,1)
        p.resetHidden(); p.block("emily-bender")
        await spy.change(.partial)
        await p.refresh(manual:true,at:start)
        XCTAssertEqual(p.posts.count,3)
        XCTAssertEqual(p.failedCount,1)
        await spy.change(.offline)
        await p.refresh(manual:true,at:start)
        XCTAssertEqual(p.posts.count,3)
        XCTAssertEqual(p.failedCount,2)
        await spy.change(.quota)
        await p.refresh(manual:true,at:start)
        let previous = await spy.requests
        await p.refresh(manual:true,at:start.addingTimeInterval(1799))
        let next = await spy.requests
        XCTAssertEqual(previous,next)
        await spy.change(.success)
        await p.refresh(at:start.addingTimeInterval(1801))
        XCTAssertEqual(p.posts.count,2)
        var update = timeline
        update.version += 1
        update.authors[0].name = "Sam"
        let updated = PeopleStore(file:path,directory:update,service:spy)
        XCTAssertEqual(updated.follows.first?.name,"Sam")
        XCTAssertEqual(updated.posts.count,2)
        update.authors.removeFirst()
        let retired = PeopleStore(file:path,directory:update,service:spy)
        XCTAssertTrue(retired.follows.isEmpty)
        retired.follow("emily-bender")
        let rolledBack = PeopleStore(file:path,directory:timeline,service:spy)
        XCTAssertEqual(rolledBack.follows.count,2)
        rolledBack.follow("sam-altman")
        XCTAssertEqual(PeopleStore(file:path,directory:timeline,service:spy).data.followed,["emily-bender"])
    }
    func testCancelRevocationStopsWorker() async throws {
        let spy = AuthorSpy(), p = PeopleStore(file:file(),directory:pair(),service:spy)
        p.connect(true); p.configure(articles:true,social:true)
        await spy.change(.suspended)
        let refresh = Task { await p.refresh() }
        try await Task.sleep(for:.milliseconds(60))
        p.connect(false)
        let result = await refresh.value
        XCTAssertFalse(result)
        XCTAssertTrue(p.posts.isEmpty)
        XCTAssertFalse(p.busy)
    }
    func testAIBylineSocialAndObjectionableFilters() throws {
        for text in ["AI safety", "GPT-6", "最近在看大语言模型", "大規模言語モデル","인공지능","intelligence artificielle","人工智慧"] {
            XCTAssertTrue(AuthorContent.isAI(text),text)
        }
        for text in ["a mail train", "paid family leave", "I'm in Hawaii", "https://example.net/chatgpt", "Gemini zodiac", "@openai nice day", "train station"] {
            XCTAssertFalse(AuthorContent.isAI(text),text)
        }
        let c = try XCTUnwrap(pair().channels.first { $0.source.kind == .mastodon })
        var record: [String:Any] = [
            "id":"52","account":["id":c.source.account!, "url":c.source.page.absoluteString,"bot":false],
            "url":c.source.page.absoluteString + "/52","visibility":"public","sensitive":false,"spoiler_text":"",
            "content":"<p>My AI model</p>","created_at":"2024-01-03T13:05:00.034Z",
            "reblog":NSNull(),"in_reply_to_id":NSNull()
        ]
        func batch(_ x: [String:Any]) throws -> AuthorBatch {
            try AuthorClient.social(JSONSerialization.data(withJSONObject:[x,x]), channel:c,now:.now)
        }
        XCTAssertEqual(try batch(record).posts.count,1)
        for (k,v) in [("visibility","private" as Any),("sensitive",true as Any),("quote",["id":"52"] as Any),("spoiler_text","warning" as Any),("content","RT @test AI" as Any),("reblog",["id":"99"] as Any),("in_reply_to_id","2" as Any),("content","<blockquote>AI safety</blockquote>" as Any),("content","AI nsfw" as Any)] {
            var x = record;x[k] = v
            XCTAssertTrue(try batch(x).posts.isEmpty,k)
        }
        record["url"] = "https://fake.invalid/@xx/52"
        XCTAssertThrowsError(try batch(record))
        record["url"] = c.source.page.absoluteString + "/52"
        record["account"] = ["id":"wrong","url":c.source.page.absoluteString,"bot":false]
        XCTAssertThrowsError(try batch(record))
        let blog = try XCTUnwrap(pair().channels.first { $0.source.kind == .blog })
        let feed = #"<feed><title>Sam Altman</title><entry><title>AI labs</title><link href="https://blog.samaltman.com/a"/><author><name>Someone Else</name></author><published>2026-01-01T00:00:00Z</published></entry></feed>"#
        XCTAssertThrowsError(try AuthorXML.read(Data(feed.utf8)).batch(blog,now:.now))
        XCTAssertThrowsError(try AuthorXML.read(Data("<!DOCTYPE html><html/>".utf8)))
    }
    func testManualOnlyAndCustomSubscription() async throws {
        let path = file()
        let xml = #"<rss><channel><title>Lab</title><item><title>AI test</title><link>https://news.example.org/read</link><pubDate>Fri, 26 Jun 2026 12:00:00 +0000</pubDate></item><item><title>AI test</title><link>https://fake.invalid/read</link><pubDate>Fri, 26 Jun 2026 12:00:00 +0000</pubDate></item></channel></rss>"#
        let shelf = PersonalShelf(file:path,get:{ _ in Data(xml.utf8) })
        XCTAssertFalse(shelf.add("https://x.com/sama",feed:true))
        XCTAssertFalse(shelf.add("https://example.org/rss?access_token=invalid",feed:true))
        XCTAssertTrue(shelf.add("https://news.example.org/feed",feed:true))
        XCTAssertTrue(shelf.add("https://www.bilibili.com/video/BV1abcdefghj",feed:false))
        await shelf.refresh()
        XCTAssertNil(shelf.items.sources[0].last)
        shelf.connect(true); await shelf.refresh()
        XCTAssertEqual(shelf.items.sources[0].articles.count,1)
        let next = PersonalShelf(file:path,get:{ _ in throw URLError(.notConnectedToInternet) })
        XCTAssertEqual(next.items.saved.count,1)
        next.connect(true); await next.refresh(manual:true)
        XCTAssertEqual(next.items.sources[0].articles.count,1)
        XCTAssertNotNil(next.items.sources[0].issue)
        next.connect(false)
        try next.erase()
        XCTAssertTrue(next.items.sources.isEmpty)
    }
}
