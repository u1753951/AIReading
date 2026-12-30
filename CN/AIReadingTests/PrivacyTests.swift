import XCTest
@testable import AIReading

private actor RequestCounter: ReadingFeed {
    private(set) var hits: [Source] = []
    func fetch(_ source: Source, previous: [Story]) async throws -> Batch {
        hits.append(source)
        return Batch(stories: [])
    }
}

@MainActor
final class PrivacyTests: XCTestCase {
    private func snapshot() -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return file
    }

    func testColdStartAndLocalChoiceNeverFetchAcrossRelaunch() async throws {
        let feed = RequestCounter(), file = snapshot()
        let store = ReadingStore(file: file, feeds: feed)
        XCTAssertNil(store.library.subscriptionConsent)
        await store.activate()
        await store.refresh(origin: .background)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        store.chooseSubscriptions(false)
        let item = try XCTUnwrap(store.discovery.first(where: { $0.source == .handbook }))
        XCTAssertEqual(store.discovery.count, 8)
        XCTAssertTrue(store.discovery.allSatisfy { $0.isLocal && $0.source.url == nil })
        XCTAssertEqual(store.library.unread.count, 8)
        XCTAssertFalse(LocalDigest.sentences(item, preferences: store.library.preferences).isEmpty)
        store.save(item)
        let reopened = ReadingStore(file: file, feeds: feed)
        await reopened.refresh(origin: .list)
        XCTAssertEqual(reopened.library.subscriptionConsent, false)
        XCTAssertNotNil(reopened.library.mark(item).saved)
        let hits = await feed.hits
        XCTAssertTrue(hits.isEmpty)
        XCTAssertNil(reopened.library.lastReport)
    }

    func testFormerBuildRequiresChoiceAndRetainsExistingMarks() async throws {
        let feed = RequestCounter(), file = snapshot()
        let original = Story(source: .papers, title: "Original", author: "Author", published: .now,
                             link: URL(string: "https://example.org/1")!)
        var legacy = Library()
        legacy.stories[original.id] = original
        legacy.toggleSave(original, at: .now)
        legacy.toggleList(original, at: .now)
        legacy.preferences.disabled.insert(.mlTalks)
        try Snapshot.save(legacy, to: file)
        let data = try Data(contentsOf: file)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("subscriptionConsent"))
        let store = ReadingStore(file: file, feeds: feed)
        await store.activate()
        XCTAssertEqual(try Data(contentsOf: file), data)
        XCTAssertNil(store.library.subscriptionConsent)
        store.chooseSubscriptions(true)
        for _ in 0..<100 where store.library.lastReport == nil { try await Task.sleep(for: .milliseconds(10)) }
        let initial = await feed.hits
        XCTAssertEqual(initial.count, 2)
        XCTAssertFalse(initial.contains(.mlTalks))
        XCTAssertFalse(initial.contains(.handbook))
        XCTAssertEqual(store.library.mark(original), legacy.mark(original))
        store.chooseSubscriptions(false)
        await store.refresh(origin: .background)
        let remaining = await feed.hits
        XCTAssertEqual(initial, remaining)
        XCTAssertEqual(store.library.mark(original), legacy.mark(original))
        XCTAssertTrue(store.discovery.allSatisfy(\.isLocal))
    }

    func testSwitchToSubscriptionsRemovesOnlyAutomaticLocalPicks() async throws {
        let file = snapshot(), counter = RequestCounter()
        let store = ReadingStore(file: file, feeds: counter)
        store.chooseSubscriptions(false)
        let manual = try XCTUnwrap(store.discovery.first(where: { $0.source == .handbook }))
        store.queue(manual, quietly: true)
        store.queue(manual, quietly: true)
        store.save(manual)
        store.chooseSubscriptions(true)
        for _ in 0..<100 where store.library.lastReport == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.library.unread.filter { $0.source != .workshop }, [manual])
        XCTAssertNotNil(store.library.mark(manual).saved)
        XCTAssertEqual(Set(store.discovery.map(\.source)), [.workshop])
        XCTAssertEqual(store.library.lastReport?.total, 3)
    }
}
