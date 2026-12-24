import Foundation

/// Asks websites over `https` only, without cookies or logins, and stops an answer that is too large for a feed.
public struct LiveWeb: WebFetcher {
    private let session: URLSession
    /// In bytes.
    private let limit: Int

    public init() {
        self.init(configuration: Self.configuration, limit: 10_000_000)
    }

    init(configuration: URLSessionConfiguration, limit: Int) {
        session = URLSession(configuration: configuration)
        self.limit = limit
    }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 30

        // Without these two, macOS would tell each website its version and the languages of the person.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        configuration.httpAdditionalHeaders = ["User-Agent": version.map { "Tug/\($0)" } ?? "Tug", "Accept-Language": "*"]
        return configuration
    }

    public func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request, delegate: SecureRedirects())
        // For an answer that was not read to its end.
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard response.expectedContentLength <= limit else { throw NewsError.tooLarge }

        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw NewsError.tooLarge }
            data.append(byte)
        }
        return (data, response)
    }
}

/// Follows every redirect over `https`, also one to `http`. One that leads to no website ends there.
private final class SecureRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url.flatMap(FeedFinder.secured) else { return nil }
        var request = request
        request.url = url
        return request
    }
}
