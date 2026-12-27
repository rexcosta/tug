import Foundation
import Shared

/// A website whose news the person follows. They choose it, so there is none by default.
struct NewsSource: Codable, Hashable, Identifiable, Sendable {
    /// The address of its feed.
    var feed: URL
    var name: String

    var id: URL { feed }

    init(feed: URL, name: String) {
        self.feed = feed
        self.name = name
    }
}

/// One entry of a source, such as an article or a release, whatever the format of its feed.
struct NewsItem: Identifiable, Hashable, Sendable {
    /// Two sources can give their items the same IDs, so the address of the feed is part of it.
    struct ID: Hashable, Sendable {
        var feed: URL
        var item: String
    }

    var id: ID
    /// The name of the source.
    var source: String
    /// On one line, and never empty.
    var title: String
    /// What a click opens: the page of the item, or the website when the item has no page.
    var page: URL
    var date: Date?
    /// As the feed sent it, mostly HTML. Empty when the feed sent none.
    var text: String

    /// What a note about the item starts with.
    var noteText: String { "\(title)\n\(page.absoluteString)" }
}

extension [NewsItem] {
    /// Items without a date come last. Those, and items with the same date, keep their order.
    var newestFirst: [NewsItem] { sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) } }
}

extension ReminderSubject {
    init(_ item: NewsItem) {
        self.init(news: News(feed: item.id.feed, item: item.id.item, source: item.source), title: item.title, url: item.page)
    }

    static func id(ofNews id: NewsItem.ID) -> ID { Self.id(ofNews: id.item, in: id.feed) }
}

extension ReminderSubject.News {
    var id: NewsItem.ID { NewsItem.ID(feed: feed, item: item) }
}
