import Foundation
import Testing
import TestSupport
@testable import NewsFeature

@Suite struct FeedConverterTests {
    private func read(_ data: Data) throws -> NewsFeed { try #require(try newsFeed(in: data, from: feedURL, of: feedURL)) }

    @Test func bothFormatsGiveTheSameFeed() throws {
        let fromRSS = try read(rss("""
            <item><guid isPermaLink="false">7</guid><title>Swift 7</title><link>/7</link><dc:date>2026-12-18T10:00:00Z</dc:date>
            <description>Short</description><content:encoded>&lt;p&gt;Fast&lt;/p&gt;</content:encoded></item>
            """))
        let fromAtom = try read(atom("""
            <entry><id>7</id><title>Swift 7</title><link href="/7"/><published>2026-12-18T10:00:00Z</published>
            <summary>Short</summary><content type="html">&lt;p&gt;Fast&lt;/p&gt;</content></entry>
            """))
        let item = NewsItem(
            id: .init(feed: feedURL, item: "7"), source: "Example", title: "Swift 7", page: URL(string: "https://example.com/7")!,
            date: at("2026-12-18T10:00:00Z"), text: "<p>Fast</p>"
        )
        #expect(fromRSS == NewsFeed(name: "Example", items: [item]) && fromAtom == fromRSS)
    }

    @Test(arguments: [
        ("<title>\(String(repeating: "a", count: 400))</title>", String(repeating: "a", count: 299) + "…"),
        ("<description>&lt;p&gt;Hello &lt;b&gt;there&lt;/b&gt;&lt;/p&gt;&lt;p&gt;More&lt;/p&gt;</description>", "Hello there More"),
        ("<description>&lt;img src='a.png'&gt;</description>", "Untitled"),
    ])
    func anItemAlwaysHasATitle(content: String, title: String) throws {
        #expect(try read(rss("<item><guid>7</guid>\(content)</item>")).items.map(\.title) == [title])
    }

    @Test(arguments: [("https://blog.example.com/", "https://blog.example.com/"), ("", "https://example.com/")])
    func anItemWithoutALinkOpensTheWebsite(website: String, page: String) throws {
        let feed = try read(rss("<item><guid>7</guid><title>A</title></item>", website: website))
        #expect(feed.items.map(\.page.absoluteString) == [page])
    }

    @Test func theNewestComeFirstAndThoseWithoutADateLast() throws {
        let entries = [("x", ""), ("old", "<published>2026-12-01T10:00:00Z</published>"), ("y", ""), ("new", "<updated>2026-12-02T10:00:00Z</updated>")]
        let feed = try read(atom(entries.map { "<entry><id>\($0.0)</id>\($0.1)</entry>" }.joined()))
        #expect(feed.items.map(\.id.item) == ["new", "old", "x", "y"])
    }

    @Test func aSourceShowsItsNewest1000Items() throws {
        let items = try read(rss(Array(1...1_500))).items
        #expect(items.count == 1_000 && items.first?.id.item == "1500" && items.last?.id.item == "501")
    }

    @Test func aFeedWithoutATitleIsNamedAfterItsHost() throws {
        #expect(try read(rss([1], title: "")).name == "example.com")
        #expect(try read(rss([1], title: String(repeating: "a", count: 400))).name.count == 100)
    }

    @Test func otherDataIsNoFeedAndBrokenXMLSaysItsLine() throws {
        #expect(try newsFeed(in: Data("<html></html>".utf8), from: feedURL, of: feedURL) == nil)
        #expect(throws: NewsError.brokenFeed(line: 2)) { try newsFeed(in: Data("<rss>\n<channel></rss>".utf8), from: feedURL, of: feedURL) }
    }

    @Test func aMessageSaysTheNumber() {
        #expect(NewsError.refused(403).message == "The website refused (403). It may need a login, or not allow apps.")
        #expect(NewsError.brokenFeed(line: 12).message == "The feed has an error in its XML, on line 12.")
    }
}
