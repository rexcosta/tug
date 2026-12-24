import Foundation
import Testing
@testable import DashboardCore

@Suite struct NewsClientTests {
    private let web = FakeWeb()
    private var client: NewsClient { NewsClient(web: web) }
    private let feed = "https://example.com/feed", page = "https://example.com/blog"

    @Test func aSecondReadAsksOnlyForWhatChanged() async throws {
        web.answer(feed) { .init(body: rss([1]), headers: ["ETag": "\"a\"", "Last-Modified": "Fri, 18 Dec 2026 10:00:00 GMT"]) }
        guard case .changed(let news, let version) = try await client.read(feedURL) else { Issue.record("no feed"); return }
        #expect(news.items.count == 1 && version == .init(etag: "\"a\"", lastModified: "Fri, 18 Dec 2026 10:00:00 GMT"))
        web.answer(feed) { .init(status: 304) }
        #expect(try await client.read(feedURL, since: version) == .unchanged)
        #expect(web.requests.map { $0.value(forHTTPHeaderField: "If-None-Match") } == [nil, "\"a\""])
        #expect(web.requests.map { $0.value(forHTTPHeaderField: "If-Modified-Since") } == [nil, "Fri, 18 Dec 2026 10:00:00 GMT"])
    }

    @Test(arguments: [
        (401, NewsError.refused(401)), (403, .refused(403)), (404, .gone(404)), (410, .gone(410)), (429, .tooManyRequests), (503, .websiteError(503)),
    ])
    func eachStatusHasItsReason(status: Int, reason: NewsError) async {
        web.answer(feed) { .init(status: status) }
        await #expect(throws: reason) { try await client.read(feedURL) }
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, NewsError.offline), (.networkConnectionLost, .connectionLost), (.timedOut, .timedOut),
        (.cannotFindHost, .noWebsite), (.dnsLookupFailed, .noWebsite),
    ])
    func eachFailedConnectionHasItsReason(code: URLError.Code, reason: NewsError) async {
        web.answer(feed) { throw URLError(code) }
        await #expect(throws: reason) { try await client.read(feedURL) }
    }

    @Test func aPageInPlaceOfAFeedIsNotAFeed() async {
        web.answer(feed) { .init(body: Data("<html></html>".utf8)) }
        await #expect(throws: NewsError.notAFeed) { try await client.read(feedURL) }
    }

    @Test func theAddressOfAFeedIsASource() async throws {
        web.answer(feed) { .init(body: rss([1], title: "Example"), movedTo: "https://cdn.example.com/x/feed") }
        guard case .source(let source, let news, _) = try await client.find("example.com/feed") else { Issue.record("no source"); return }
        #expect(source == NewsSource(feed: feedURL, name: "Example") && news.items.count == 1)
    }

    @Test func theOnlyFeedOfAPageIsReadAtOnce() async throws {
        web.answer(page) { .init(body: Data(#"<link rel="alternate" type="application/rss+xml" href="feed">"#.utf8), movedTo: "https://example.com/blog/") }
        web.answer("https://example.com/blog/feed") { .init(body: rss([1])) }
        guard case .source(let source, _, _) = try await client.find("example.com/blog") else { Issue.record("no source"); return }
        #expect(source.feed.absoluteString == "https://example.com/blog/feed")
    }

    @Test func severalFeedsAreForThePersonToChoose() async throws {
        let tags = ["a", "b"].map { #"<link rel="alternate" type="application/rss+xml" href="/\#($0)">"# }.joined()
        web.answer(page) { .init(body: Data(tags.utf8)) }
        let found = try await client.find("example.com/blog")
        #expect(found == .choices(["a", "b"].map { FoundFeed(title: nil, url: URL(string: "https://example.com/\($0)")!) }))
        #expect(web.requests.count == 1)
    }

    @Test func withoutAFeedOrAnAddressThePersonIsTold() async {
        web.answer(page) { .init(body: Data("<html></html>".utf8)) }
        await #expect(throws: NewsError.noFeedFound) { try await client.find("example.com/blog") }
        await #expect(throws: NewsError.notAnAddress) { try await client.find("two words") }
        #expect(web.requests.count == 1)
    }
}
