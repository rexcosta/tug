import Foundation

/// A website whose news the person follows. They choose it, so there is none by default.
public struct NewsSource: Codable, Hashable, Identifiable, Sendable {
    /// The address of its feed.
    public var feed: URL
    public var name: String

    public var id: URL { feed }

    public init(feed: URL, name: String) {
        self.feed = feed
        self.name = name
    }
}

/// One entry of a source, such as an article or a release, whatever the format of its feed.
public struct NewsItem: Identifiable, Hashable, Sendable {
    /// Two sources can give their items the same IDs, so the address of the feed is part of it.
    public struct ID: Hashable, Sendable {
        public var feed: URL
        public var item: String
    }

    public var id: ID
    /// The name of the source.
    public var source: String
    /// On one line, and never empty.
    public var title: String
    /// What a click opens: the page of the item, or the website when the item has no page.
    public var page: URL
    public var date: Date?
    /// As the feed sent it, mostly HTML. Empty when the feed sent none.
    public var text: String

    /// What a note about the item starts with.
    public var noteText: String { "\(title)\n\(page.absoluteString)" }
}

extension [NewsItem] {
    /// Items without a date come last. Those, and items with the same date, keep their order.
    var newestFirst: [NewsItem] { sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) } }
}

extension ReminderSubject {
    public init(_ item: NewsItem) {
        self.init(news: News(feed: item.id.feed, item: item.id.item, source: item.source), title: item.title, url: item.page)
    }

    public static func id(ofNews id: NewsItem.ID) -> ID { Self.id(ofNews: id.item, in: id.feed) }
}

extension ReminderSubject.News {
    public var id: NewsItem.ID { NewsItem.ID(feed: feed, item: item) }
}
