import Foundation

enum EpisodeSource {
    private static let videoSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 22
        return URLSession(configuration: config)
    }()

    // Some podcast enclosures go through several HTTPS redirects. Resolve the
    // publisher's actual redirect chain once on demand, preserving signed URLs.
    // The result is transient and never replaces the published episode link.
    static func resolve(_ enclosure: URL, session: URLSession = videoSession) async throws -> URL {
        guard enclosure.absoluteString.https != nil else { throw FetchError.malformed }
        var request = URLRequest(url: enclosure, timeoutInterval: 12)
        request.httpMethod = "HEAD"
        let (_, reply) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let response = reply as? HTTPURLResponse else { throw FetchError.malformed }
        if response.statusCode == 405 || response.statusCode == 501 { return enclosure }
        guard (200..<300).contains(response.statusCode) else { throw FetchError.badStatus(response.statusCode) }
        guard let target = response.url?.absoluteString.https else { throw FetchError.malformed }
        return target
    }
}
