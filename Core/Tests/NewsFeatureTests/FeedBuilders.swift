import Foundation
import TestSupport
@testable import NewsFeature

let feedURL = URL(string: "https://example.com/feed")!

/// An RSS feed with these items, as a website sends it.
func rss(_ items: String, title: String = "Example", website: String = "https://example.com/") -> Data {
    Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel><title>\(title)</title><link>\(website)</link>\(items)</channel>
        </rss>
        """.utf8)
}

/// An RSS feed with an item for each number: ID "7", title "Item 7" and page https://example.com/7. A higher number is newer.
func rss(_ numbers: [Int], title: String = "Example") -> Data {
    let items = numbers.map { number in
        let date = at("2026-12-01T00:00:00Z").addingTimeInterval(Double(number) * 60).formatted(.iso8601)
        return """
            <item><guid isPermaLink="false">\(number)</guid><title>Item \(number)</title><link>https://example.com/\(number)</link>\
            <dc:date>\(date)</dc:date></item>
            """
    }
    return rss(items.joined(), title: title)
}

/// An Atom feed with these entries, as a website sends it.
func atom(_ entries: String, title: String = "Example") -> Data {
    Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom"><title>\(title)</title><link href="https://example.com/"/>\(entries)</feed>
        """.utf8)
}

/// The item 7 of that feed.
func newsItem(_ text: String = "") -> NewsItem {
    NewsItem(
        id: .init(feed: feedURL, item: "7"), source: "Example", title: "Item 7",
        page: URL(string: "https://example.com/7")!, date: nil, text: text
    )
}
