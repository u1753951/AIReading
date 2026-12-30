import XCTest
@testable import AIReading

final class ProviderTests: XCTestCase {
    func testApprovedEnvelopeAndCrossAccountRejection() throws {
        let now = Date(), iso = ISO8601DateFormatter()
        let stamp = iso.string(from: now)
        let hex = String(repeating:"1", count:24)
        for (kind, base, suffix, id) in [
            (AuthorPlatform.x,"https://x.com/tester","/tester/status/23","23"),
            (.facebook,"https://www.facebook.com/tester","/tester/posts/68","68"),
            (.weibo,"https://weibo.com/u/56","/56/A134","A134"),
            (.red,"https://www.xiaohongshu.com/user/profile/" + hex,"/explore/" + hex,hex)] {
            let page = try XCTUnwrap(URL(string:base))
            let account = kind == .red ? hex : "56"
            let config = AuthorSource(kind:kind,page:page,proof:page,account:account,
                                      feed:URL(string:"https://test.invalid/test.json"),grant:"test-only")
            let c = AuthorChannel(person:"unit",source:config)
            XCTAssertTrue(config.valid)
            let url = "https://" + (page.host ?? "") + suffix
            var post: [String:Any] = ["authorID":account,"id":id,"text":"AI test","relation":"original",
                                      "published":stamp,"sensitive":false,"link":url]
            func decode(_ item: [String:Any], _ generated: String) throws -> AuthorBatch {
                let d:[String:Any] = ["schema":1,"account":account,"person":"unit","platform":kind.rawValue,
                                      "generated":generated,"items":[item,item]]
                return try AuthorClient.authorized(JSONSerialization.data(withJSONObject:d),channel:c,now:now)
            }
            XCTAssertEqual(try decode(post,stamp).posts.count,1)
            post["relation"] = "quote"
            XCTAssertEqual(try decode(post,stamp).posts.count,0)
            post["relation"] = "original"
            XCTAssertThrowsError(try decode(post,iso.string(from:now.addingTimeInterval(-4000))))
            post["link"] = base
            XCTAssertThrowsError(try decode(post,stamp))
            post["link"] = url
            post["authorID"] = "impersonator"
            XCTAssertThrowsError(try decode(post,stamp))
        }
    }

    func testHTTPFailuresAndBackoff() throws {
        let now = Date()
        for status in [401,403,404,410,429,500,503] {
            let response = try XCTUnwrap(HTTPURLResponse(url:URL(string:"https://example.org/post")!,
                                                        statusCode:status,httpVersion:nil,headerFields:["Retry-After":"1800"]))
            XCTAssertThrowsError(try AuthorHTTP.check(response,now:now)) { error in
                if case AuthorFailure.quota(let reset) = error {
                    XCTAssertEqual(status,429)
                    XCTAssertEqual(reset.timeIntervalSince(now),1800)
                } else { XCTAssertNotEqual(status,429) }
            }
        }
    }

    func testIndexCannotImpersonateOriginal() throws {
        let date = Date()
        let good = ["type":"TWITTER","originalUrl":"https://x.com/sama/status/9000","contentId":"9000",
                    "sourceName":"Sam Altman(@sama)","author":"Sam Altman",
                    "publishedAt":ISO8601DateFormatter().string(from:date),"title":"OpenAI","summary":"AI models"]
        func links(_ row: [String:String]) throws -> [PersonalLink] {
            let response: [String:Any] = ["success":true,"data":["result":["items":[row,row]]]]
            return try XIndex.parse(JSONSerialization.data(withJSONObject:response),directory:.packaged,now:date)
        }
        let match = try links(good)
        XCTAssertEqual(match.count,1)
        XCTAssertEqual(match.first?.label,"@sama · X ↗")
        for (key,value) in ["type":"VIDEO","originalUrl":"https://x.com/other/status/9000",
                            "contentId":"8","author":"Name","sourceName":"Sam Altman(@other)"] {
            var changed = good
            changed[key] = value
            XCTAssertTrue(try links(changed).isEmpty)
        }
    }

    func testManualArticleAndSocialLinksUseDistinctGates() throws {
        for (url, social) in [("https://x.com/sama/status/123",true),("https://m.weibo.cn/42",true),
                              ("https://example.org/@user/123",true),("https://example.org/article",false),
                              ("https://www.bilibili.com/video/BV1VbSszPEBy",false)] {
            let link = try XCTUnwrap(PersonalLink.validate(url,feed:false))
            XCTAssertEqual(PersonalLink(url:link,label:"",date:.now).needsSocialConsent,social)
        }
    }

    func testNoGuestRequestWhenQuotaExhausted() async throws {
        var requests = [URL]()
        do {
            _ = try await PersonalVideos.load { url in
                requests.append(url)
                return Data(#"{"success":true,"data":{"usage":{"tier":"GUEST","remaining":0,"limit":20,"resetAt":"2026-12-31T00:00:00+08:00"},"scopes":["catalog:read"]}}"#.utf8)
            }
            XCTFail("Expected rate limiting")
        } catch AuthorFailure.quota(_) { XCTAssertEqual(requests,[PersonalVideos.access]) }
    }
}
