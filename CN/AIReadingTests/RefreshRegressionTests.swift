import XCTest
@testable import AIReading

private func card(_ index: Int, _ time: Date, _ source: Source = .papers, _ title: String = "AI 编辑精选") -> Story {
    Story(source: source, title: title, author: source.name, published: time,
          link: URL(string: "https://example.org/reference/\(index)")!, excerpt: "在本机运行测试")
}

private actor GateFeed: ReadingFeed {
    private var calls: [Source: Int] = [:]
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var released = false
    let delayed: Source

    init(delayed: Source = .papers) { self.delayed = delayed }

    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        calls[source, default: 0] += 1
        if !released && source == delayed {
            await withCheckedContinuation { waiting.append($0) }
        }
        try Task.checkCancellation()
        let index = Source.subscriptions.firstIndex(of: source)!
        return Batch(stories: [card(index + 1000, Date().addingTimeInterval(-4), source)])
    }

    func waitingCount() -> Int { waiting.count }
    func counts() -> [Source: Int] { calls }
    func release() {
        released = true
        for pending in waiting { pending.resume() }
        waiting.removeAll()
    }
}

private struct SimulatedFeed: ReadingFeed {
    var fail: Set<Source> = []
    var limited: Set<Source> = []
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        if fail.contains(source) { throw URLError(.notConnectedToInternet) }
        let rows = source == .aiTalks ? [card(900, Date().addingTimeInterval(-3), .aiTalks)] : []
        return Batch(stories: rows + rows, notice: limited.contains(source) ? "缺少简介" : nil)
    }
}

@MainActor
final class RefreshRegressionTests: XCTestCase {
    private func file(_ state: Library = Library(subscriptionConsent: true)) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try Snapshot.save(state, to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func ready(_ feed: GateFeed, count: Int = Source.subscriptions.count) async throws {
        for _ in 0..<200 {
            if await feed.waitingCount() == 1, await feed.counts().count == count { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        await feed.release()
        XCTFail("未观察到悬挂请求")
    }

    func testThreeControlsJoinOneJobAndWaitForCommit() async throws {
        let feed = GateFeed()
        let path = try file()
        let initial = try Data(contentsOf: path)
        let store = ReadingStore(file: path, feeds: feed)
        let first = Task { await store.refresh(origin: .list) }
        try await ready(feed)
        let second = Task { await store.refresh(origin: .discover) }
        let third = Task { await store.refresh(origin: .button) }
        try await Task.sleep(for: .milliseconds(25))
        XCTAssertTrue(store.refreshing)
        XCTAssertNil(store.library.lastAttempt)
        XCTAssertNil(store.library.lastReport)
        XCTAssertNil(store.banner)
        XCTAssertEqual(try Data(contentsOf: path), initial)
        await feed.release()
        for task in [first, second, third] {
            let completion = await task.value
            XCTAssertTrue(completion)
        }
        let counts = await feed.counts()
        XCTAssertEqual(counts.count, Source.subscriptions.count)
        XCTAssertTrue(counts.values.allSatisfy { $0 == 1 })
        let result = try Snapshot.load(from: path)
        XCTAssertEqual(result.lastReport, store.library.lastReport)
        XCTAssertEqual(result.lastReport?.origin, .list)
        XCTAssertEqual(result.lastReport?.added, Source.subscriptions.count)
        XCTAssertEqual(result.lastReport?.total, Source.subscriptions.count)
        XCTAssertEqual(result.lastReport?.failed, 0)
        XCTAssertTrue(result.status.values.allSatisfy { $0.lastAttempt == result.lastAttempt })
        XCTAssertFalse(store.refreshing)
    }

    func testCancelledManualWaiterDoesNotCancelStoreOrDiscardUserEdits() async throws {
        let feed = GateFeed()
        var state = Library(subscriptionConsent: true)
        let items = (0..<4).map { card($0, Date().addingTimeInterval(-5)) }
        _ = state.merge(items, at: Date())
        state.plan(at: Date())
        let path = try file(state)
        let store = ReadingStore(file: path, feeds: feed)
        let pulling = Task { await store.refresh(origin: .list) }
        try await ready(feed)
        pulling.cancel()
        store.read(items[0])
        store.later(items[1], quietly: true)
        store.save(items[1])
        store.queue(items[2], quietly: true)
        XCTAssertNil(store.banner)
        XCTAssertNil(try Snapshot.load(from: path).lastAttempt)
        await feed.release()
        let waiter = await pulling.value
        XCTAssertFalse(waiter)
        let result = try Snapshot.load(from: path)
        XCTAssertNotNil(result.lastAttempt)
        XCTAssertEqual(result.lastNew, Source.subscriptions.count)
        XCTAssertNotNil(result.mark(items[0]).read)
        XCTAssertNotNil(result.mark(items[1]).later)
        XCTAssertNotNil(result.mark(items[1]).saved)
        XCTAssertTrue(result.mark(items[2]).removed)
        XCTAssertEqual(store.banner, result.lastReport?.message)
    }

    func testCancelledOwnerDoesNotWriteHalfAResponse() async throws {
        let feed = GateFeed()
        let path = try file()
        let bytes = try Data(contentsOf: path)
        let store = ReadingStore(file: path, feeds: feed)
        let job = Task { await store.refresh(origin: .background) }
        try await ready(feed)
        try await Task.sleep(for: .milliseconds(20))
        job.cancel()
        await feed.release()
        let success = await job.value
        XCTAssertFalse(success)
        XCTAssertEqual(try Data(contentsOf: path), bytes)
        XCTAssertTrue(store.interrupted)
        XCTAssertTrue(store.retryWhenActive)
        XCTAssertTrue(store.library.stories.isEmpty)
        XCTAssertNil(store.library.lastSuccess)
        XCTAssertNil(store.banner)
        XCTAssertFalse(store.refreshing)
    }

    func testColdOfflineDoesNotAdvertiseCacheOrNoChanges() async throws {
        let path = try file()
        let store = ReadingStore(file: path, feeds: SimulatedFeed(fail: Set(Source.subscriptions)))
        let result = await store.refresh(origin: .list)
        XCTAssertFalse(result)
        XCTAssertFalse(store.library.lastReport?.hasCache ?? true)
        XCTAssertNil(store.library.lastSuccess)
        XCTAssertTrue(store.library.status.values.allSatisfy { $0.failed && $0.lastSuccess == nil })
        XCTAssertTrue(store.listStatus.contains("无缓存"))
        XCTAssertTrue(store.banner?.contains("请检查网络") == true)
        XCTAssertEqual(store.statusTitle, "更新失败")
    }

    func testWriteFailureNeverPublishesSuccessOrOverwritesReceipt() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let path = dir.appendingPathComponent("shelf.json")
        try Snapshot.save(Library(subscriptionConsent: true), to: path)
        let store = ReadingStore(file: path, feeds: SimulatedFeed())
        try FileManager.default.removeItem(at: dir)
        try Data("blocked".utf8).write(to: dir)
        defer { try? FileManager.default.removeItem(at: dir) }
        let result = await store.refresh(origin: .button)
        XCTAssertFalse(result)
        XCTAssertNil(store.library.lastReport)
        XCTAssertNil(store.library.lastSuccess)
        XCTAssertNil(store.library.lastAttempt)
        XCTAssertNotNil(store.storageIssue)
        XCTAssertTrue(store.interrupted)
        XCTAssertTrue(store.retryWhenActive)
        XCTAssertFalse(store.banner?.contains("成功") == true)
        XCTAssertEqual(try Data(contentsOf: dir), Data("blocked".utf8))
    }

    func testPartialOfflineAndRetryDoNotAlterPlanOrClaimComplete() async throws {
        let path = try file()
        let first = ReadingStore(file: path, feeds: SimulatedFeed())
        await first.activate()
        let success = try XCTUnwrap(first.library.lastSuccess)
        XCTAssertEqual(first.library.lastNew, 1)
        let before = first.library.marks
        let broken = ReadingStore(file: path, feeds: SimulatedFeed(fail: Set(Source.subscriptions)))
        let ok = await broken.refresh(origin: .list)
        XCTAssertFalse(ok)
        XCTAssertEqual(broken.library.marks, before)
        XCTAssertEqual(broken.library.lastSuccess, success)
        XCTAssertEqual(broken.library.lastNew, 0)
        XCTAssertTrue(broken.banner?.contains("均失败") == true)
        XCTAssertTrue(broken.statusTitle.contains("缓存"))
        XCTAssertFalse(broken.banner?.contains("暂无新增") == true)
        let partial = ReadingStore(file: path, feeds: SimulatedFeed(fail: [.mlTalks, .papers]))
        await partial.refresh(origin: .discover)
        XCTAssertEqual(partial.library.marks, before)
        XCTAssertEqual(partial.library.statusFor(.mlTalks).lastSuccess, success)
        XCTAssertTrue(partial.banner?.contains("1 个源成功，2 个失败") == true)
        XCTAssertTrue(partial.banner?.contains("暂无新增") == true)
        let normal = ReadingStore(file: path, feeds: SimulatedFeed())
        await normal.refresh(origin: .button)
        XCTAssertEqual(normal.library.marks, before)
        XCTAssertEqual(normal.library.lastNew, 0)
        XCTAssertEqual(normal.library.lastReport?.origin, .button)
        XCTAssertTrue(normal.banner?.contains("3 个源成功") == true)
        let limited = ReadingStore(file: path, feeds: SimulatedFeed(limited: [.mlTalks]))
        await limited.refresh(origin: .guide)
        XCTAssertTrue(limited.banner?.contains("不完整") == true)
        XCTAssertEqual(limited.statusTitle, "部分更新")
    }

    func testSameDayOnlyAppendsToUnusedSlotsAndExplicitReplanReplaces() {
        let now = Date()
        let prefix = [card(1, now.addingTimeInterval(-120)), card(2, now.addingTimeInterval(-240))]
        var state = Library(subscriptionConsent: true)
        state.preferences.limit = 3
        _ = state.merge(prefix, at: now)
        state.plan(at: now)
        let original = Shelf.today.stories(state).map(\.id)
        let incoming = (3...8).map { card($0, now, .papers, "大模型编程实测 \($0)") }
        _ = state.merge(incoming, at: now)
        state.plan(at: now)
        let filled = Shelf.today.stories(state)
        XCTAssertEqual(Array(filled.prefix(2)).map(\.id), original)
        XCTAssertEqual(filled.count, 3)
        state.toggleRead(filled[0], at: now)
        state.toggleSave(filled[0], at: now)
        state.plan(at: now)
        XCTAssertEqual(Shelf.today.stories(state).map(\.id), Array(filled.dropFirst()).map(\.id))
        state.plan(at: now, reselect: true)
        XCTAssertEqual(Shelf.today.stories(state).count, 2)
        XCTAssertFalse(state.mark(filled[1]).inList)
        XCTAssertNotNil(state.mark(filled[0]).saved)
        XCTAssertNotNil(state.mark(filled[0]).read)
    }

    func testOfflineMidnightLeavesSevenPreviousAndBuildsTodayOnce() async throws {
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        var state = Library(subscriptionConsent: true)
        state.lastAttempt = yesterday
        state.lastSuccess = yesterday
        let old = (1...6).map { card($0, yesterday) }
        _ = state.merge(old, at: yesterday)
        state.plan(at: yesterday)
        let manual = card(7, yesterday)
        _ = state.merge([manual], at: yesterday)
        state.toggleList(manual, at: yesterday)
        let prior = state.marks
        _ = state.merge((8...20).map { card($0, now) }, at: now)
        let path = try file(state)
        let feed = SimulatedFeed(fail: Set(Source.subscriptions))
        let offline = ReadingStore(file: path, feeds: feed)
        await offline.activate()
        XCTAssertEqual(Shelf.previous.stories(offline.library).count, 7)
        XCTAssertEqual(Shelf.today.stories(offline.library).count, 8)
        let first = try XCTUnwrap(Shelf.today.stories(offline.library).first)
        offline.save(first)
        offline.read(first)
        let before = offline.library.marks
        let order = Shelf.today.stories(offline.library).map(\.id)
        for _ in 0..<2 {
            let copy = ReadingStore(file: path, feeds: feed)
            await copy.refresh(origin: .list)
            XCTAssertEqual(copy.library.lastSuccess, yesterday)
            XCTAssertEqual(Shelf.today.stories(copy.library).map(\.id), order)
            XCTAssertEqual(copy.library.marks, before)
            XCTAssertTrue(prior.allSatisfy { copy.library.marks[$0.key] == $0.value })
        }
    }

    func testVersion11PlanMigratesBeforeMetadataChanges() async throws {
        let now = Date()
        var state = Library(subscriptionConsent: true)
        let items = (1...8).map { card($0, now.addingTimeInterval(-Double(60 * $0))) }
        _ = state.merge(items, at: now)
        state.plan(at: now)
        for item in items { state.marks[item.id]?.autoRank = nil }
        let expected = Curator.order(items, state.preferences, now: now, count: 8).map(\.id)
        let path = try file(state)
        let store = ReadingStore(file: path, feeds: SimulatedFeed())
        await store.refresh(origin: .list)
        let loaded = try Snapshot.load(from: path)
        XCTAssertEqual(Shelf.today.stories(loaded).map(\.id), expected)
        XCTAssertEqual(Set(loaded.marks.values.compactMap(\.autoRank)).count, 8)
    }
}
