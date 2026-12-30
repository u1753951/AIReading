import Foundation

enum AuthorFailure: Error {
    case invalid, denied, quota(Date), missing, notConnected
}

struct AuthorHTTP {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static let client: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 13
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func check(_ response: HTTPURLResponse, now: Date) throws {
        switch response.statusCode {
        case 200: return
        case 401, 403: throw AuthorFailure.denied
        case 404, 410: throw AuthorFailure.missing
        case 429:
            let retry = response.value(forHTTPHeaderField: "Retry-After") ?? ""
            let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset") ?? ""
            let date = FeedTools.parseDate(retry) ?? ISO8601DateFormatter().date(from: reset)
                ?? Double(reset).map { Date(timeIntervalSince1970: $0) }
            throw AuthorFailure.quota(max(now.addingTimeInterval(60), date ?? now.addingTimeInterval(Double(retry) ?? 3600)))
        default: throw FetchError.badStatus(response.statusCode)
        }
    }

    static func get(_ url: URL) async throws -> Data {
        guard AuthorSource.safe(url) else { throw AuthorFailure.invalid }
        try Task.checkCancellation()
        let (data, response) = try await client.data(for: URLRequest(url: url, timeoutInterval: 9))
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == url else { throw AuthorFailure.invalid }
        try check(http, now: Date())
        guard data.count < 3_000_000 else { throw FetchError.oversized }
        return data
    }
}

protocol AuthorRequesting {
    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch
}

struct AuthorClient: AuthorRequesting {
    var get: (URL) async throws -> Data = AuthorHTTP.get

    func fetch(_ channel: AuthorChannel, now: Date) async throws -> AuthorBatch {
        guard channel.source.valid else { throw AuthorFailure.invalid }
        let data = try await get(channel.source.feed)
        return try await Task.detached(priority: .utility) {
            try AuthorXML.read(data).batch(channel, now: now)
        }.value
    }

    static func time(_ s: String) -> Date? {
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: s) { return date }
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: s) ?? FeedTools.parseDate(s)
    }

}
