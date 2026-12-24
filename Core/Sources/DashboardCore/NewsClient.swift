import Foundation

/// Asks a website, or a stub in tests.
public protocol WebFetcher: Sendable {
    /// The answer, whatever its status. The address in the response is the one where the redirects end.
    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Reads feeds, and finds the feed of a website. Its work runs off the main thread, because a feed can be large.
public struct NewsClient: Sendable {
    /// Tells a website which answer Tug has already, so that it sends the feed again only when that changed.
    struct Version: Equatable, Sendable {
        var etag: String?
        var lastModified: String?
    }

    enum Reading: Equatable, Sendable { case unchanged, changed(NewsFeed, Version) }
    enum Found: Equatable, Sendable { case source(NewsSource, NewsFeed, Version), choices([FoundFeed]) }

    public static let live = NewsClient(web: LiveWeb())

    private let web: any WebFetcher

    public init(web: any WebFetcher) {
        self.web = web
    }

    /// Reads a feed. With the version of the last reading, only what changed since.
    @concurrent func read(_ feed: URL, since version: Version? = nil) async throws(NewsError) -> Reading {
        let (data, response) = try await fetch(feed, since: version)
        if response.statusCode == 304 { return .unchanged }
        guard let news = try newsFeed(in: data, from: response.url ?? feed, of: feed) else { throw .notAFeed }
        return .changed(news, Version(response))
    }

    /// The source at the address that the person gave: a feed, or a page that announces one. A page can announce several, and then the
    /// person chooses.
    @concurrent func find(_ address: String) async throws(NewsError) -> Found {
        guard let url = FeedFinder.address(address) else { throw .notAnAddress }
        let (data, response) = try await fetch(url)
        let page = response.url ?? url
        // The address that was asked stays the one of the source: a redirect can be for a short time only.
        if let news = try newsFeed(in: data, from: page, of: url) { return .source(NewsSource(feed: url, name: news.name), news, Version(response)) }

        let feeds = FeedFinder.feeds(in: String(decoding: data, as: UTF8.self), from: page)
        guard let feed = feeds.first?.url else { throw .noFeedFound }
        guard feeds.count == 1 else { return .choices(feeds) }
        guard case .changed(let news, let version) = try await read(feed) else { throw .notAFeed }
        return .source(NewsSource(feed: feed, name: news.name), news, version)
    }

    private func fetch(_ url: URL, since version: Version? = nil) async throws(NewsError) -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue(version?.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(version?.lastModified, forHTTPHeaderField: "If-Modified-Since")

        let answer: (data: Data, response: HTTPURLResponse)
        do { answer = try await web.fetch(request) } catch { throw NewsError(error) }

        switch answer.response.statusCode {
        case 200..<300: return answer
        case 304 where version != nil: return answer
        case let status where [401, 403].contains(status): throw .refused(status)
        case let status where [404, 410].contains(status): throw .gone(status)
        case 429: throw .tooManyRequests
        case let status: throw .websiteError(status)
        }
    }
}

extension NewsClient.Version {
    fileprivate init(_ response: HTTPURLResponse) {
        etag = response.value(forHTTPHeaderField: "ETag")
        lastModified = response.value(forHTTPHeaderField: "Last-Modified")
    }
}

extension NewsError {
    /// Why a website could not be reached.
    fileprivate init(_ error: any Error) {
        if let error = error as? NewsError {
            self = error
            return
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: self = .offline
        case .networkConnectionLost: self = .connectionLost
        case .cannotFindHost, .dnsLookupFailed: self = .noWebsite
        case .timedOut: self = .timedOut
        default: self = .failed(error.localizedDescription)
        }
    }
}
