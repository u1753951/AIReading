import XCTest
@testable import AIReading

private func sample(_ index: Int, at date: Date, source: Source = .ithome, title: String = "AI 资讯", duration: Int? = nil) -> Story {
    Story(source: source, title: title, author: "作者 \(index)", published: date,
          link: URL(string: "https://example.org/item/\(index)")!, excerpt: "编辑提供的简介", duration: duration)
}

private struct StubFeed: ReadingFeed {
    var offline: Bool
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        if offline { throw URLError(.notConnectedToInternet) }
        if source == .ifanr { throw URLError(.timedOut) }
        return Batch(stories: [sample(1, at: Date().addingTimeInterval(-15))])
    }
}

private struct MixedFeed: ReadingFeed {
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        let i = Source.subscriptions.firstIndex(of: source)!
        try await Task.sleep(for: .milliseconds((Source.subscriptions.count - i) * 5))
        if source == .google { throw URLError(.timedOut) }
        let stories = (0..<i).map { sample(100*i + $0, at: Date().addingTimeInterval(-600), source: source) }
        return Batch(stories: stories)
    }
}

final class LibraryTests: XCTestCase {
    @MainActor func testOutOfOrderFeedStatusAndCounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("snapshot.json")
        try Snapshot.save(Library(subscriptionConsent: true), to: file)
        let store = ReadingStore(file: file, feeds: MixedFeed())
        for _ in 0..<2 {
            let started = Date()
            await store.refresh()
            let reopened = try Snapshot.load(from: file)
            XCTAssertEqual(reopened.status.count, Source.subscriptions.count)
            for (index, source) in Source.subscriptions.enumerated() {
                let status = reopened.statusFor(source)
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(status.lastAttempt), started)
                XCTAssertEqual(status.failed, source == .google)
                XCTAssertEqual(status.count, source == .google ? 0 : index)
            }
        }
    }

    let now = Date(timeIntervalSince1970: 1_781_234_567)

    func testCanonicalTrackingAndDuplicate() throws {
        let a = try XCTUnwrap(FeedTools.canonical("https://example.org/post/?id=123&utm_source=rss&utm_campaign#about"))
        let b = try XCTUnwrap(FeedTools.canonical("https://example.org/post?id=123"))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, FeedTools.canonical("https://example.org/post?id=321"))
        XCTAssertNil(FeedTools.canonical("javascript:alert(1)"))
        XCTAssertNil(FeedTools.canonical("https://hidden:secret@example.org/"))
        var state = Library(subscriptionConsent: true)
        let story = sample(1, at: now)
        XCTAssertEqual(state.merge([story, story], at: now), 1)
        XCTAssertEqual(state.merge([story], at: now), 0)
        XCTAssertEqual(state.merge([sample(2, at: now.addingTimeInterval(60))], at: now), 0)
    }

    func testReadRemoveManualAndSaveSurviveRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("state.json")
        let items = (1...5).map { sample($0, at: now) }
        var state = Library(subscriptionConsent: true)
        _ = state.merge(items, at: now)
        state.plan(at: now)
        XCTAssertEqual(state.unread.count, 5)
        state.toggleList(items[0], at: now)
        state.toggleRead(items[1], at: now)
        state.toggleSave(items[1], at: now)
        state.toggleList(items[2], at: now)
        state.toggleList(items[2], at: now)
        XCTAssertNil(state.mark(items[2]).autoDay)
        try Snapshot.save(state, to: file)
        var reopened = try Snapshot.load(from: file)
        for date in [now, now.addingTimeInterval(86_400)] {
            _ = reopened.merge(items, at: date)
            reopened.plan(at: date)
            XCTAssertFalse(reopened.mark(items[0]).inList)
            XCTAssertTrue(reopened.mark(items[0]).removed)
            XCTAssertNotNil(reopened.mark(items[1]).read)
            XCTAssertNotNil(reopened.mark(items[1]).saved)
            XCTAssertFalse(reopened.mark(items[1]).inList)
            XCTAssertTrue(reopened.mark(items[2]).inList)
            XCTAssertEqual(reopened.mark(items[2]).queued, now)
        }
        reopened.toggleRead(items[1], at: now)
        XCTAssertTrue(reopened.mark(items[1]).inList)
        XCTAssertNil(reopened.mark(items[1]).read)
    }

    func testDayRolloverInLocalTimezoneAndNoOldRecycling() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let before = try XCTUnwrap(FeedTools.parseDate("Tue, 12 May 2026 15:59:59 GMT"))
        let after = before.addingTimeInterval(2)
        var state = Library(subscriptionConsent: true)
        state.lastAttempt = before
        XCTAssertFalse(state.needsRefresh(before, calendar: cal))
        XCTAssertTrue(state.needsRefresh(after, calendar: cal))
        let old = sample(1, at: before)
        let new = sample(2, at: after)
        let stale = sample(3, at: after.addingTimeInterval(-15 * 86_400), source: .bili)
        _ = state.merge([old], at: before)
        state.plan(at: before, calendar: cal)
        _ = state.merge([new, stale], at: after)
        state.plan(at: after, calendar: cal)
        XCTAssertEqual(state.mark(old).queued, before)
        XCTAssertEqual(state.mark(new).queued, after)
        XCTAssertFalse(state.mark(stale).inList)
    }

    func testPreferencesRecomputeAutoOnly() {
        let a = sample(1, at: now, title: "人形机器人")
        let b = sample(2, at: now, title: "编程工具")
        let c = sample(3, at: now, source: .ifanr)
        var state = Library(subscriptionConsent: true)
        state.preferences.limit = 1
        state.preferences.topics = [.robotics]
        _ = state.merge([a,b,c], at: now)
        state.plan(at: now)
        XCTAssertEqual(state.unread.map(\.id), [a.id])
        state.preferences.topics = [.code]
        state.plan(at: now, reselect: true)
        XCTAssertEqual(state.unread.map(\.id), [b.id])
        state.toggleList(a, at: now)
        state.preferences.disabled = [.ithome]
        state.plan(at: now, reselect: true)
        XCTAssertEqual(state.enabledStories.map(\.id), [c.id])
        XCTAssertTrue(state.mark(a).inList)
        XCTAssertTrue(state.mark(c).inList)
        XCTAssertFalse(state.mark(b).inList)
    }

    func testGuideTimeCapDiversityAndEvidence() {
        let long = sample(0, at: now, source: .bili, duration: 2_501)
        let short = sample(1, at: now, source: .bili, duration: 247)
        let news = sample(2, at: now, title: "大模型研究")
        let another = sample(3, at: now, source: .ifanr)
        var library = Library(subscriptionConsent: true)
        _ = library.merge([long, short, news, another, sample(4,at:now,title:"大模型")], at: now)
        library.plan(at: now)
        let picks = Curator.guide(library, now: now, minutes: 15)
        XCTAssertEqual(picks.count, 3)
        XCTAssertTrue(picks.map(\.story).contains(short))
        XCTAssertFalse(picks.map(\.story).contains(long))
        XCTAssertLessThanOrEqual(picks.reduce(0) { $0 + $1.story.minutes }, 15)
        XCTAssertEqual(Set(picks.map(\.story.source)).count, 3)
        XCTAssertTrue(picks.contains { $0.reason.contains("大模型") })
        XCTAssertTrue(picks.allSatisfy { $0.story.link.scheme == "https" })
    }

    @MainActor func testPartialFailureOfflineAndRecovery() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("snapshot.json")
        var state = Library(subscriptionConsent: true)
        state.preferences.disabled = Set(Source.subscriptions.filter { ![.ithome, .ifanr].contains($0) })
        try Snapshot.save(state, to: file)
        let working = ReadingStore(file: file, feeds: StubFeed(offline: false))
        await working.activate()
        XCTAssertEqual(working.failures, 1)
        XCTAssertEqual(working.discovery.count, 1)
        XCTAssertEqual(working.library.statusFor(.ifanr).notice, "连接超时")
        let last = try XCTUnwrap(working.library.lastSuccess)
        let item = try XCTUnwrap(working.discovery.first)
        working.read(item)
        let offline = ReadingStore(file: file, feeds: StubFeed(offline: true))
        await offline.activate()
        XCTAssertTrue(offline.cachedOnly)
        XCTAssertEqual(offline.library.lastSuccess, last)
        XCTAssertEqual(offline.library.statusFor(.ithome).notice, "网络不可用")
        XCTAssertEqual(offline.discovery.count, 1)
        XCTAssertFalse(offline.library.mark(item).inList)
        let recovery = ReadingStore(file: file, feeds: StubFeed(offline: false))
        await recovery.activate()
        XCTAssertFalse(recovery.cachedOnly)
        XCTAssertEqual(recovery.library.lastNew, 0)
        XCTAssertNotNil(recovery.library.mark(item).read)
    }
}
