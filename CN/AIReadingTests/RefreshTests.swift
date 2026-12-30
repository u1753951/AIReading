import XCTest
import BackgroundTasks
@testable import AIReading

private struct SingleFeed: ReadingFeed {
    var offline = false
    var delayed = false
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        if delayed { try await Task.sleep(for: .seconds(4)) }
        if offline { throw URLError(.notConnectedToInternet) }
        return Batch(stories: [Story(source: source, title: "测试清单", author: "作者", published: Date().addingTimeInterval(-20),
                                      link: URL(string: "https://example.org/one")!)])
    }
}

@MainActor
final class RefreshTests: XCTestCase {
    private func file() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        var state = Library(subscriptionConsent: true)
        state.preferences.disabled = Set(Source.subscriptions).subtracting([.papers])
        try Snapshot.save(state, to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testSystemRegistrationAndScheduling() async throws {
        let store = ReadingStore(file: try file())
        store.background.registered = AppSession.store.background.registered
        let info = Bundle.main.infoDictionary
        XCTAssertEqual(info?["BGTaskSchedulerPermittedIdentifiers"] as? [String], [AppSession.refreshID])
        XCTAssertTrue((info?["UIBackgroundModes"] as? [String])?.contains("fetch") == true)
        XCTAssertTrue(store.background.registered)
        store.chooseSubscriptions(false)
        AppSession.schedule(force: true, for: store)
        XCTAssertEqual(store.background.attempts, 0)
        let authorized = ReadingStore(file: try file())
        authorized.background.registered = store.background.registered
        AppSession.schedule(force: true, for: authorized)
        let pending = await BGTaskScheduler.shared.pendingTaskRequests()
        store.background = authorized.background
        let found = pending.contains { $0.identifier == AppSession.refreshID }
        print("BACKGROUND registered=\(store.background.registered) status=\(store.background.summary) pending=\(found)")
        XCTAssertGreaterThan(store.background.attempts, 0)
        if store.background.issue == nil {
            XCTAssertTrue(found)
        } else {
            XCTAssertNil(store.background.earliest)
            XCTAssertTrue(store.background.summary.contains("前台"))
        }
    }

    func testThrottleAndResubmission() {
        let start = Date()
        var status = BackgroundStatus(registered: true)
        status.submit(identifier: "test", now: start) { _ in throw URLError(.timedOut) }
        XCTAssertNotNil(status.issue)
        status.submit(identifier: "test", now: start) { request in
            XCTAssertEqual(request.earliestBeginDate, start.addingTimeInterval(14_400))
        }
        XCTAssertNil(status.issue)
        status.submit(identifier: "test", now: start) { _ in XCTFail("重复请求会推迟后台更新") }
        status.submit(identifier: "test", now: start, force: true) { _ in }
        XCTAssertEqual(status.attempts, 3)
    }

    func testHandlerSuccessOfflineAndExpirationPreserveLibrary() async throws {
        let snapshot = try file()
        var attempts = 0
        var completed: [Bool] = []
        var last: Date?
        for index in 0...2 {
            let store = ReadingStore(file: snapshot, feeds: SingleFeed(offline: index == 1, delayed: index == 2))
            await BackgroundRefresh.handle(store: store, schedule: { attempts += 1 },
                                           onExpiration: { expire in if index == 2 { expire() } },
                                           complete: { completed.append($0) })
            let saved = try Snapshot.load(from: snapshot)
            XCTAssertEqual(saved.stories.count, 1)
            if index == 0 {
                last = try XCTUnwrap(saved.lastSuccess)
                store.later(try XCTUnwrap(store.discovery.first))
            } else {
                XCTAssertEqual(saved.lastSuccess, last)
                XCTAssertEqual(Shelf.later.stories(saved).count, 1)
                XCTAssertTrue(store.retryWhenActive)
            }
            print("BACKGROUND handler=\(store.background.recent ?? "nil")")
        }
        XCTAssertEqual(completed, [true, false, false])
        XCTAssertEqual(attempts, 3)
    }

    func testActivationAndRetryAfterFailure() async throws {
        let snapshot = try file()
        let store = ReadingStore(file: snapshot, feeds: SingleFeed())
        await store.activate()
        let first = try XCTUnwrap(store.library.lastAttempt)
        await store.activate(at: first)
        XCTAssertEqual(store.library.lastAttempt, first)
        await store.activate(at: first.addingTimeInterval(86_400))
        let next = try XCTUnwrap(store.library.lastAttempt)
        XCTAssertGreaterThan(next, first)
        store.retryWhenActive = true
        await store.activate(at: next)
        XCTAssertGreaterThan(try XCTUnwrap(store.library.lastAttempt), next)
        XCTAssertFalse(store.retryWhenActive)
        XCTAssertEqual(store.library.lastNew, 0)
        XCTAssertEqual(store.library.stories.count, 1)
        var state = store.library
        let last = try XCTUnwrap(state.lastAttempt)
        let utc = Calendar(identifier: .gregorian)
        if utc.isDate(last, inSameDayAs: last.addingTimeInterval(3600)) {
            XCTAssertFalse(state.needsRefresh(last.addingTimeInterval(3599), calendar: utc))
            XCTAssertTrue(state.needsRefresh(last.addingTimeInterval(3600), calendar: utc))
            state.status[Source.papers.id]?.failed = true
            XCTAssertFalse(state.needsRefresh(last.addingTimeInterval(599), calendar: utc))
            XCTAssertTrue(state.needsRefresh(last.addingTimeInterval(600), calendar: utc))
        }
    }

    func testMigrationLaterReopenAndLongTermRetention() async throws {
        let snapshot = try file()
        let store = ReadingStore(file: snapshot, feeds: SingleFeed())
        await store.activate()
        let item = try XCTUnwrap(store.discovery.first)
        // Encoding nil omits the field, exactly as in a 1.0 Mark.
        XCTAssertFalse(try String(contentsOf: snapshot, encoding: .utf8).contains("\"later\""))
        let updated = ReadingStore(file: snapshot, feeds: SingleFeed())
        updated.later(item)
        updated.save(item)
        await updated.refresh()
        var reopened = try Snapshot.load(from: snapshot)
        XCTAssertEqual(Shelf.later.stories(reopened).map(\.id), [item.id])
        XCTAssertTrue(reopened.unread.isEmpty)
        XCTAssertTrue(Curator.guide(reopened, now: Date(), minutes: 60).isEmpty)
        reopened.toggleSave(item, at: .now)
        reopened.plan(at: Date().addingTimeInterval(65 * 86400))
        XCTAssertNotNil(reopened.stories[item.id])
        reopened.toggleList(item, at: .now)
        XCTAssertNil(reopened.mark(item).later)
        XCTAssertTrue(reopened.mark(item).inList)
        reopened.toggleLater(item, at: .now)
        reopened.toggleLater(item, at: .now)
        reopened.plan(at: Date().addingTimeInterval(86400))
        XCTAssertTrue(reopened.mark(item).removed)
        XCTAssertFalse(reopened.mark(item).inList)
        reopened.toggleLater(item, at: .now)
        reopened.toggleRead(item, at: .now)
        XCTAssertNil(reopened.mark(item).later)
        XCTAssertNotNil(reopened.mark(item).read)
    }

    func testDigestCopiesOnlyEvidence() {
        let item = Story(source: .handbook, title: "新工具体验", author: "公开作者", published: .now,
                         link: URL(string: "https://example.org/v")!,
                         excerpt: "今天介绍一下这次分享的主题和内容安排，欢迎大家参与讨论。编程智能体在本次体验中协助开发者编写代码。我们还记录了多次尝试遇到的问题和限制。")
        let lines = LocalDigest.sentences(item, preferences: Preferences())
        XCTAssertTrue(lines.contains { $0.contains("编程智能体") })
        XCTAssertTrue(lines.allSatisfy { item.excerpt.contains($0) })
        let remote = Story(source: .aiTalks, title: item.title, author: item.author, published: .now, link: item.link, excerpt: item.excerpt)
        XCTAssertTrue(LocalDigest.sentences(remote, preferences: Preferences()).isEmpty)
    }
}
