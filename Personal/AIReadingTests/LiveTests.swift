import XCTest
import AVFoundation
@testable import AIReading

// Public, unauthenticated endpoints only. Run separately from the deterministic suite.
final class LiveTests: XCTestCase {
    func testOriginalArticleAndVideoTrack() async throws {
        let feed = PublicFeed()
        let articles = try await feed.fetch(.ifanr, previous: [])
        let article = try XCTUnwrap(articles.stories.first)
        let html = try await Network.download(article.link, timeout: 10)
        let page = try XCTUnwrap(String(data: html, encoding: .utf8))
        XCTAssertTrue(page.contains("<title>"))
        XCTAssertTrue(page.contains(String(article.title.prefix(5))))
        print("LINK original article | \(article.link) | \(html.count) bytes")
        let episodes = try await feed.fetch(.hands, previous: [])
        let videoURL = try XCTUnwrap(episodes.stories.first?.media)
        let target = try await EpisodeSource.resolve(videoURL)
        print("LINK video redirect=\(target != videoURL) HTTPS=\(target.scheme == "https")")
        let asset = AVURLAsset(url: target)
        let deadline = Task {
            do { try await Task.sleep(for: .seconds(115)) } catch { return }
            asset.cancelLoading()
        }
        defer { deadline.cancel() }
        let playable = try await asset.load(.isPlayable)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let duration = try await asset.load(.duration)
        print("LINK media | playable=\(playable) tracks=\(tracks.count) seconds=\(duration.seconds)")
        XCTAssertTrue(playable)
        XCTAssertGreaterThan(tracks.count, 0)
        XCTAssertGreaterThan(duration.seconds, 0)
    }

    @MainActor func testRefreshHandlerWithLiveRSS() async throws {
        var state = Library(subscriptionConsent: true)
        state.preferences.disabled = Set(Source.subscriptions).subtracting([.ithome, .hands])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Snapshot.save(state, to: file)
        let store = ReadingStore(file: file)
        var scheduled = 0
        var results = [Bool]()
        await BackgroundRefresh.handle(store: store, schedule: { scheduled += 1 },
                                       onExpiration: { _ in }, complete: { results.append($0) })
        let saved = try Snapshot.load(from: file)
        print("BACKGROUND live handler scheduled=\(scheduled) completed=\(results) saved=\(saved.stories.count)")
        XCTAssertEqual(scheduled, 1)
        XCTAssertEqual(results, [true])
        XCTAssertFalse(saved.stories.isEmpty)
        XCTAssertNotNil(saved.lastSuccess)
    }

    func testLivePublicSources() async throws {
        let feed = PublicFeed()
        let results = await withTaskGroup(of: [Story].self) { group in
            for source in Source.subscriptions {
                group.addTask {
                    do {
                        let batch = try await feed.fetch(source, previous: [])
                        let first = batch.stories.first
                        print("LIVE \(source.name) | \(batch.stories.count) | \(first?.published.display("yyyy-MM-dd HH:mm Z") ?? "—") | \(first?.title ?? "—") | \(first?.link.absoluteString ?? "—") | \(batch.notice ?? "OK")")
                        return batch.stories
                    } catch {
                        print("LIVE \(source.name) failed \(error)")
                        return []
                    }
                }
            }
            var all = [Story]()
            for await batch in group { all.append(contentsOf: batch) }
            return all
        }
        let news = results.filter { $0.kind == .news }
        let videos = results.filter(\.isVideo)
        let originals = videos.filter { $0.source == .bili && $0.indexOnly }
        print("LIVE total=\(results.count) news=\(news.count) video=\(videos.count) Bilibili originals=\(originals.count)")
        XCTAssertGreaterThan(Set(news.map(\.source)).count,1)
        XCTAssertTrue(news.contains { $0.source.isChinese && $0.image != nil })
        XCTAssertTrue(videos.contains { $0.media?.pathExtension == "mp4" && !$0.excerpt.isEmpty })
        XCTAssertTrue(videos.contains { $0.source == .bili && $0.link.absoluteString.hasPrefix("https://www.bilibili.com/video/BV") })
        XCTAssertTrue(results.allSatisfy { $0.published <= .now && $0.link.scheme == "https" && !$0.author.isEmpty })
        XCTAssertEqual(results.count, Set(results.map(\.id)).count)
        if let first = originals.sorted(by: { $0.published > $1.published }).first {
            print("LINK BV \(first.link) | \(first.author) | \(first.title) | \(first.durationText ?? "—") | \(first.published.display("yyyy-MM-dd HH:mm Z"))")
        }
        if let photo = originals.first?.image {
            let result = await Artwork.shared.photo(photo)
            XCTAssertNotNil(result)
        }
    }
}
