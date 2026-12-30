import XCTest
@testable import AIReading

private actor MirrorSpy: AuthorRequesting {
    enum Mode { case first, second, partial, offline, limited, denied, wait, collision }
    private(set) var calls = [String]()
    var mode = Mode.first
    func change(_ value: Mode) { mode = value }
    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        calls.append(channel.person)
        let handle = channel.source.handle
        let first = handle == "sama"
        switch mode {
        case .limited: throw AuthorFailure.quota(now.addingTimeInterval(2700))
        case .denied: throw AuthorFailure.denied
        case .offline: throw URLError(.notConnectedToInternet)
        case .partial where first: throw AuthorFailure.missing
        case .wait: try await Task.sleep(for: .seconds(2))
        default: break
        }
        let changed = mode == .second || mode == .partial
        var number = first ? "901" : (handle == "thsottiaux" ? "902" : "903")
        if changed { number += "2" }
        if mode == .collision { number = "900" }
        let url = URL(string: "https://x.com/\(handle)/status/\(number)")!
        let p = AuthorPost(authorID: channel.person, platform: .mirror, originalID: number, link: url, published: now,
                           text: "A synthetic AI test.", mirrorInfo: .init(isAI: true, isReply: false, isQuote: false, observed: now))
        return AuthorBatch(posts: [p,p], examined: 2, ttl: 2400)
    }
}

@MainActor
final class MirrorTests: XCTestCase {
    private func directory(count: Int = 2) -> AuthorDirectory {
        var d = AuthorDirectory.packaged
        let keys = ["sam-altman","thibault-sottiaux","dario-amodei"].prefix(count)
        d.authors = d.authors.filter { keys.contains($0.id) }
        for i in d.authors.indices { d.authors[i].sources.removeAll { $0.kind != .mirror && $0.kind != .x } }
        return d
    }
    private func file() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("people")
    }

    private func item(_ id: String, _ raw: String, title: String = "Test", hour: String = "10") -> String {
        """
        <item><title>\(title)</title><dc:creator>@thsottiaux</dc:creator>
        <description><![CDATA[<p>\(raw)</p>]]></description><guid isPermaLink="false">\(id)</guid>
        <pubDate>Wed, 30 Dec 2026 \(hour):00:00 GMT</pubDate>
        <link>https://nitter.gq/thsottiaux/status/\(id)</link></item>
        """
    }

    private func xml(_ items: String) -> String {
        """
        <rss xmlns:atom="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/elements/1.1/" version="2.0">
        <channel><atom:link href="https://nitter.gq/thsottiaux/rss" rel="self"/>
        <title>Tibo / @thsottiaux</title><link>https://nitter.gq/thsottiaux</link><ttl>40</ttl>
        <image><title>ignored</title><link>https://example.org/</link></image>
        \(items)
        </channel></rss>
        """
    }

    private func parse(_ feed: String) throws -> AuthorBatch {
        let channel = try XCTUnwrap(directory().channels.first { $0.person == "thibault-sottiaux" })
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-30T13:00:00Z"))
        return try MirrorRSS.parse(Data(feed.utf8), for: channel, now: now)
    }

    func testTimeQuoteAndStringID() throws {
        let large = "18446744073709551614", next = "18446744073709551615"
        let quote = item(large,"Thanks!</p><hr/><blockquote><p>Other AI text</p><footer>Other</footer></blockquote><p>",title:"Pinned: AI")
        let reply = item(next,"Codex &amp; AI<br>中文",title:"R to @other: AI", hour:"11")
        let legacy = item("12","Thanks!").replacingOccurrences(of: ">12</guid>",with: ">https://nitter.gq/thsottiaux/status/12</guid>")
        let batch = try parse(xml(quote + reply + reply + legacy))
        XCTAssertEqual(batch.ttl,2400)
        XCTAssertEqual(batch.examined,4)
        XCTAssertEqual(batch.posts.count,3)
        XCTAssertEqual(batch.posts.first?.originalID,next)
        XCTAssertEqual(batch.posts.first?.text,"Codex & AI\n中文")
        XCTAssertEqual(batch.posts.first?.mirrorInfo?.isReply,true)
        XCTAssertEqual(batch.posts.first?.mirrorLink?.absoluteString,"https://nitter.gq/thsottiaux/status/" + next)
        XCTAssertEqual(batch.posts.first?.link.absoluteString,"https://x.com/thsottiaux/status/" + next)
        XCTAssertEqual(batch.posts.filter(\.relevant).map(\.originalID),[next])
        let p = try XCTUnwrap(batch.posts.first { $0.originalID == large })
        XCTAssertEqual(p.mirrorInfo?.isQuote,true)
        XCTAssertEqual(p.text,"Thanks!")
        XCTAssertFalse(p.relevant)
    }

    func testInvalidAttributionAndUnsafeHTML() throws {
        let good = xml(item("91","AI"))
        for (from,to) in [("Tibo /","Imposter /"), ("@thsottiaux</dc:", "@other</dc:"),
                          ("purl.org/dc","example.org/dc"),("status/91","status/92"),("status/91","status/91?ref=1"),
                          ("thsottiaux/status","sama/status"),("nitter.gq/thsottiaux/rss","example.org/rss"),
                          (">91</guid>",">https://x.com/sama/status/91</guid>"),("10:00:00","14:00:00"),
                          ("</item>","<guid>91</guid></item>"),("<p>AI","<p><script>AI</script>"),
                          ("<rss ","<!DOCTYPE rss><rss "), ("<ttl>40","<ttl>-1"), ("</rss>","")] {
            XCTAssertThrowsError(try parse(good.replacingOccurrences(of: from,with: to)),from)
        }
        XCTAssertThrowsError(try parse(xml("")))
        let safety = item("15","RT @other: AI") + item("16","AI",title:"RT by @other") + item("17","NSFW AI")
        let onlyLink = item("18","<a href=\"https://example.org/\">OpenAI</a>")
        let b = try parse(xml(safety + onlyLink + item("19","生成式人工智能")))
        XCTAssertEqual(b.posts.count,2)
        XCTAssertEqual(b.posts.filter(\.relevant).map(\.originalID),["19"])
        XCTAssertEqual(MirrorReading.extract("A general hello. A new language model is out."),"A new language model is out.")
    }

    func testManifestRejectsRerouting() throws {
        let d = directory()
        XCTAssertEqual(d.channels.count,2)
        XCTAssertEqual(try AuthorDirectory.decode(JSONEncoder().encode(d)).channels,d.channels)
        var invalid = d
        invalid.authors[0].sources.removeAll { $0.kind == .x }
        XCTAssertThrowsError(try AuthorDirectory.decode(JSONEncoder().encode(invalid)))
        var s = try XCTUnwrap(d.channels.first?.source)
        s.feed = URL(string:"https://nitter.gq/search?f=tweets")
        XCTAssertFalse(s.valid)
        s.feed = URL(string:"https://nitter.gq/sama/rss?auth=bad")
        XCTAssertFalse(s.valid)
    }

    func testConsentTTLIncrementalFailureRestartAndDisable() async throws {
        let path = file(), spy = MirrorSpy(), start = Date()
        let p = PeopleStore(file:path,directory:directory(),service:spy)
        p.connect(true)
        p.configure(articles:true,social:true)
        await p.refresh(manual:true,at:start)
        let before = await spy.calls
        XCTAssertTrue(before.isEmpty)
        p.configure(articles:true,social:true,mirror:true)
        p.follow("thibault-sottiaux")
        await p.refresh(at:start)
        XCTAssertEqual(p.posts.count,2)
        await p.refresh(manual:true,at:start.addingTimeInterval(2399))
        let first = await spy.calls
        XCTAssertEqual(first.sorted(),["sam-altman","thibault-sottiaux"])
        await spy.change(.partial)
        await p.refresh(at:start.addingTimeInterval(2400))
        XCTAssertEqual(p.posts.count,3)
        XCTAssertEqual(p.failedCount,1)
        await spy.change(.second)
        await p.refresh(at:start.addingTimeInterval(3000))
        XCTAssertEqual(p.posts.count,4)
        XCTAssertEqual(p.failedCount,0)
        await spy.change(.offline)
        await p.refresh(manual:true,at:start.addingTimeInterval(5500))
        XCTAssertEqual(p.posts.count,4)
        XCTAssertEqual(p.failedCount,2)
        p.connect(false)
        let prior = await spy.calls
        let restarted = PeopleStore(file:path,directory:directory(),service:spy)
        XCTAssertEqual(restarted.posts.count,4)
        XCTAssertEqual(restarted.follows.map(\.id),["thibault-sottiaux"])
        restarted.follow("thibault-sottiaux")
        await restarted.refresh(manual:true,at:start.addingTimeInterval(6600))
        let after = await spy.calls
        XCTAssertEqual(prior,after)
        XCTAssertFalse(restarted.canOpen(try XCTUnwrap(directory().channels.first?.source)))
        restarted.connect(true)
        restarted.configure(articles:true,social:true,mirror:false)
        XCTAssertTrue(restarted.posts.isEmpty)
        XCTAssertTrue(restarted.data.results.values.allSatisfy { $0.posts.isEmpty })
        XCTAssertTrue(PeopleStore(file:path,directory:directory(),service:spy).follows.isEmpty)
    }

    func testHostStopRetryAndLifetime() async throws {
        let spy = MirrorSpy(), start = Date()
        let p = PeopleStore(file:file(),directory:directory(count:3),service:spy)
        p.connect(true); p.configure(articles:true,social:true,mirror:true)
        await spy.change(.limited)
        await p.refresh(at:start)
        let a = await spy.calls
        XCTAssertEqual(a.count,2)
        XCTAssertEqual(p.failedCount,3)
        await p.refresh(manual:true,at:start.addingTimeInterval(2699))
        let b = await spy.calls
        XCTAssertEqual(a,b)
        await spy.change(.first)
        await p.refresh(at:start.addingTimeInterval(2700))
        XCTAssertEqual(p.posts.count,3)
        await spy.change(.denied)
        await p.refresh(at:start.addingTimeInterval(2700+86400))
        XCTAssertTrue(p.posts.isEmpty)
        XCTAssertEqual(p.failedCount,3)
    }

    func testConflictsAreSuppressedAndRevocationStopsQueue() async throws {
        let spy = MirrorSpy(), start = Date()
        let p = PeopleStore(file:file(),directory:directory(count:3),service:spy)
        p.connect(true); p.configure(articles:true,social:true,mirror:true)
        await spy.change(.collision)
        await p.refresh(at:start)
        XCTAssertTrue(p.posts.isEmpty)
        await spy.change(.wait)
        let job = Task { await p.refresh(at:start.addingTimeInterval(2400)) }
        try await Task.sleep(for:.milliseconds(100))
        p.connect(false)
        let completed = await job.value
        XCTAssertFalse(completed)
        let calls = await spy.calls
        XCTAssertEqual(calls.count,5)
        XCTAssertFalse(p.busy)
    }
}
