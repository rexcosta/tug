import Foundation
import Shared
import Testing
@testable import NewsFeature

/// What News makes of its items for a reminder and for a note.
@Suite struct NewsReminderTests {
    private let item = newsItem()

    @Test func aNewsItemHasAnIDThatNothingElseCanHave() {
        let subject = ReminderSubject(item)
        #expect(subject.id == "news:https://example.com/feed 7" && subject.id == ReminderSubject.id(ofNews: item.id))
        #expect(subject.kind == .news(.init(feed: feedURL, item: "7", source: "Example")))
        #expect(subject.name == "Item 7" && subject.url == item.page && subject.news?.id == item.id && subject.news?.source == "Example")
    }

    @Test func aNoteHasTheTitleAndTheLink() {
        #expect(item.noteText == "Item 7\nhttps://example.com/7")
    }
}
