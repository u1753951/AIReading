import XCTest
@testable import AIReading

final class FeedTests: XCTestCase {
    private func fixture(_ items: String) -> Data {
        Data("""
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"
            xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
        \(items)
        </channel></rss>
        """.utf8)
    }
    let now = Date(timeIntervalSince1970: 1_778_822_222)
    let date = "<pubDate>Tue, 12 May 2026 15:59:59 GMT</pubDate>"
    func testMixedTechRSSAndHTML() throws {
        let row = """
        <item><title>AI 新应用 &amp; 工具</title>\(date)
        <link>https://example.org/one?utm_source=rss</link>
        <content:encoded><![CDATA[<script>bad()</script><img src="https://example.org/pic.jpg"><p>阅读 &amp; 更多</p>]]></content:encoded></item>
        """
        let article = "<item><title>游戏周末优惠</title>\(date)<link>https://example.org/two</link></item>"
        let stories = try RSSReader.parse(fixture(row+row+article), source: .ifanr, now: now)
        XCTAssertEqual(stories.count, 1)
        let story = try XCTUnwrap(stories.first)
        XCTAssertEqual(story.title, "AI 新应用 & 工具")
        XCTAssertEqual(story.link.absoluteString, "https://example.org/one")
        XCTAssertEqual(story.image?.lastPathComponent, "pic.jpg")
        XCTAssertEqual(story.excerpt, "阅读 & 更多")
        XCTAssertFalse("Daily Mail".aiHeadline)
        XCTAssertTrue("新一代 Gemini".aiHeadline)
    }

    func testInvalidSourceNotMistakenForEmptyFeed() throws {
        XCTAssertThrowsError(try RSSReader.parse(Data("<html>blocked</html>".utf8),source: .bili, now: now))
        XCTAssertThrowsError(try RSSReader.parse(fixture("<item><title>AI</title><pubDate>昨天</pubDate></item>"), source: .ithome, now: now))
        XCTAssertTrue(try RSSReader.parse(fixture(""), source: .openai, now: now).isEmpty)
    }

    func testOnlyVideoEnclosuresAndCorrectZone() throws {
        let base = """
        <item><title>节目测试</title>\(date)
        <link>https://twit.tv/shows/hands-on-ai/episodes/7</link>
        <description>原节目简介</description>
        <itunes:image href="https://example.org/image.jpg"/><itunes:duration>1:04:03</itunes:duration>
        <enclosure type="video/mp4" url="https://example.org/movie.mp4" /></item>
        """
        let audio = base.replacingOccurrences(of:"video/mp4", with:"audio/mpeg").replacingOccurrences(of:"episodes/7",with:"episodes/8")
        let stories = try RSSReader.parse(fixture(base+audio),source:.hands,now:now)
        XCTAssertEqual(stories.count,1)
        let video = try XCTUnwrap(stories.first)
        XCTAssertEqual(video.duration,3843)
        XCTAssertEqual(video.durationText,"1:04:03")
        XCTAssertEqual(video.media?.pathExtension,"mp4")
        XCTAssertEqual(video.excerpt,"原节目简介")
        XCTAssertEqual(video.image?.lastPathComponent,"image.jpg")
        XCTAssertEqual(video.published, FeedTools.parseDate("Tue, 12 May 2026 08:59:59 PDT"))
        XCTAssertEqual(video.published, FeedTools.parseDate("Tue, 12 May 2026 23:59:59 +0800"))
        XCTAssertEqual(FeedTools.parseDate("Wed, 23 Dec 2026 18:43:50 PST"),FeedTools.parseDate("Thu, 24 Dec 2026 02:43:50 GMT"))
    }

    func testBiliOnlyDirectAndNoAggregatorText() throws {
        let indexXML = """
        <item><title>AI 工作流</title><author>测试作者</author>\(date)<category>人工智能</category>
        <description>第三方生成内容，不能进入视频简介</description><link>https://www.bestblogs.dev/video/test</link></item>
        """
        XCTAssertTrue(try RSSReader.parse(fixture(indexXML),source:.bili,now:now).isEmpty)
        let payload = Data(#"{"success":true,"data":{"usage":{"tier":"GUEST","remaining":2,"limit":20,"resetAt":"today"},"result":{"items":[{"type":"VIDEO","title":"AI 工作流","author":"作者","publishedAt":"2026-05-12T00:00:00Z","originalUrl":"https://www.bilibili.com/video/BV1abcdefghj","summary":"不得导入"}]}}}"#.utf8)
        let direct = try XCTUnwrap(PersonalVideos.videos(payload, now: Date(timeIntervalSince1970: 1778680000)).stories.first)
        XCTAssertTrue(direct.indexOnly)
        XCTAssertTrue(direct.excerpt.isEmpty)
        XCTAssertEqual(direct.link.lastPathComponent, "BV1abcdefghj")
    }
}
