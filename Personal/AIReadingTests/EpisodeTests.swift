import XCTest
@testable import AIReading

private final class EpisodeProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "episode.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, request.httpMethod == "HEAD" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let code = Int(url.lastPathComponent) ?? 200
        let target = code == 200 ? URL(string: "https://media.invalid/clip.mp4")! : url
        let response = HTTPURLResponse(url: target, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class EpisodeTests: XCTestCase {
    func testUseOnlyPublishedRedirects() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EpisodeProtocol.self]
        let session = URLSession(configuration: config)
        let source = URL(string: "https://episode.invalid/200")!
        let resolved = try await EpisodeSource.resolve(source, session: session)
        XCTAssertEqual(resolved.absoluteString, "https://media.invalid/clip.mp4")
        let unsupported = URL(string: "https://episode.invalid/405")!
        let fallback = try await EpisodeSource.resolve(unsupported, session: session)
        XCTAssertEqual(fallback, unsupported)
        for raw in ["http://episode.invalid/200", "https://episode.invalid/403"] {
            do {
                _ = try await EpisodeSource.resolve(URL(string: raw)!, session: session)
                XCTFail("不应接受不安全地址或拒绝访问的响应")
            } catch { XCTAssertTrue(error is FetchError) }
        }
    }
}
