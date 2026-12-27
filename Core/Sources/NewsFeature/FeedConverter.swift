import AtomFeed
import Foundation
import RSSFeed
import Shared

// The readers RSSFeed and AtomFeed each have their own types, with the same names. Only this file knows them.

/// What a feed holds, in Tug's own types.
struct NewsFeed: Equatable, Sendable {
    /// More items than that would slow the window down. The largest feeds have a few hundred.
    static let mostItems = 1_000

    var name: String
    /// The newest first.
    var items: [NewsItem]
}

/// The feed in the data, or nil when the data is neither RSS nor Atom. `url` is where the data came from, which completes relative
/// links. `feed` is the address of the source, which stays the same when a website moves its feed.
func newsFeed(in data: Data, from url: URL, of feed: URL) throws(NewsError) -> NewsFeed? {
    if RSSReader().canRead(data) {
        let read: RSSFeed.Feed
        do { read = try RSSReader().read(data, from: url) } catch { throw NewsError(error) }
        let origin = Origin(feed: feed, title: read.title, website: read.website)
        return NewsFeed(read.items.map { NewsItem($0, from: origin) }, from: origin)
    }
    if AtomReader().canRead(data) {
        let read: AtomFeed.Feed
        do { read = try AtomReader().read(data, from: url) } catch { throw NewsError(error) }
        let origin = Origin(feed: feed, title: read.title, website: read.website)
        return NewsFeed(read.items.map { NewsItem($0, from: origin) }, from: origin)
    }
    return nil
}

/// What all the items of a feed share.
private struct Origin {
    var feed: URL
    var name: String
    var website: URL

    init(feed: URL, title: String?, website: URL?) {
        self.feed = feed
        name = title.map { oneLine($0, max: 100) } ?? feed.host() ?? feed.absoluteString
        self.website = website ?? URL(string: "/", relativeTo: feed)?.absoluteURL ?? feed
    }
}

extension NewsFeed {
    fileprivate init(_ items: [NewsItem], from origin: Origin) {
        self.init(name: origin.name, items: Array(items.newestFirst.prefix(Self.mostItems)))
    }
}

extension NewsItem {
    fileprivate init(_ item: RSSFeed.FeedItem, from origin: Origin) {
        self.init(
            id: item.id, title: item.title, link: item.link, date: item.publishedAt ?? item.updatedAt, text: item.content ?? item.summary, from: origin
        )
    }

    fileprivate init(_ item: AtomFeed.FeedItem, from origin: Origin) {
        self.init(
            id: item.id, title: item.title, link: item.link, date: item.publishedAt ?? item.updatedAt, text: item.content ?? item.summary, from: origin
        )
    }

    private init(id: String, title: String?, link: URL?, date: Date?, text: String?, from origin: Origin) {
        let text = text ?? ""
        self.init(
            id: ID(feed: origin.feed, item: id), source: origin.name,
            title: title.map { oneLine($0, max: 300) } ?? firstWords(ofHTML: text) ?? "Untitled",
            page: link ?? origin.website, date: date, text: text
        )
    }
}

extension NewsError {
    fileprivate init(_ error: RSSFeed.FeedError) {
        switch error {
        case .wrongFormat: self = .notAFeed
        case .brokenXML(let line): self = .brokenFeed(line: line)
        }
    }

    fileprivate init(_ error: AtomFeed.FeedError) {
        switch error {
        case .wrongFormat: self = .notAFeed
        case .brokenXML(let line): self = .brokenFeed(line: line)
        }
    }
}
