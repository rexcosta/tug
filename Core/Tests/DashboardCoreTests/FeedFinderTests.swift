import Foundation
import Testing
@testable import DashboardCore

@Suite struct FeedFinderTests {
    @Test(arguments: [
        ("swift.org/blog", "https://swift.org/blog"), ("  https://example.com/feed \n", "https://example.com/feed"),
        ("http://example.com/feed", "https://example.com/feed"), ("feed://example.com/a.xml", "https://example.com/a.xml"),
        ("feed:https://example.com/a.xml", "https://example.com/a.xml"), ("HTTPS://example.com", "https://example.com"),
        ("example.com:8443/feed", "https://example.com:8443/feed"), ("https://alice:secret@example.com/feed", "https://example.com/feed"),
        ("https://example.com/my feed.xml", "https://example.com/my%20feed.xml"),
    ])
    func anAddressIsCompleted(text: String, address: String) { #expect(FeedFinder.address(text)?.absoluteString == address) }

    @Test(arguments: ["", "  ", "two words", "https://", "file:///etc/hosts", "javascript:alert(1)", "ftp://example.com/feed"])
    func otherTextIsNoAddress(text: String) { #expect(FeedFinder.address(text) == nil) }

    @Test(arguments: [
        #"<link rel="alternate" type="application/rss+xml" title="News" href="/feed">"#,
        #"<LINK HREF='https://example.com/feed' TITLE='News' TYPE='application/atom+xml; charset=utf-8' REL='home alternate'/>"#,
        "<link rel=alternate type=application/rss+xml title=News href=http://example.com/feed>",
        #"<link title="News" rel="alternate" type="application/rss+xml" href=" ../feed ">"#,
    ])
    func theFeedOfAPageIsFound(tag: String) {
        let found = FeedFinder.feeds(in: "<html><head>\(tag)</head></html>", from: URL(string: "https://example.com/blog/")!)
        #expect(found == [FoundFeed(title: "News", url: feedURL)])
    }

    @Test func severalFeedsKeepTheirOrderAndShowOnce() {
        let html = """
            <link rel="stylesheet" href="/a.css"><link rel="alternate" type="application/json" href="/feed.json"><link rel="alternate" hreflang="de" href="/de">
            <link rel="alternate" type="application/atom+xml" title="Posts &amp; more" href="/posts?a=1&amp;b=2"><link rel="alternate" type="application/rss+xml" href="/comments">
            <link rel="alternate" type="application/rss+xml" title="Again" href="/comments"><a rel="alternate" type="application/rss+xml" href="/link">Feed</a>
            """
        let found = FeedFinder.feeds(in: html, from: feedURL)
        #expect(found.map(\.url.absoluteString) == ["https://example.com/posts?a=1&b=2", "https://example.com/comments"])
        #expect(found.map(\.title) == ["Posts & more", nil])
    }

    /// What starts the attributes of a `link` tag, and what then comes again and again.
    @Test(.timeLimit(.minutes(1)), arguments: [("", "a"), ("", "a "), ("", "a="), ("", "a=\""), ("a=\"", "a"), ("a", " ")])
    func aMillionOddBytesInATagAreReadOnce(start: String, part: String) {
        let attributes = start + String(repeating: part, count: 1_000_000 / part.utf8.count)
        #expect(FeedFinder.feeds(in: "<link \(attributes)>", from: feedURL).isEmpty)
    }
}
