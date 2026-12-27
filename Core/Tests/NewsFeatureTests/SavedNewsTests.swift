import Foundation
import Shared
import Testing
import TestSupport
@testable import NewsFeature

/// What a Tug from before has saved. If this changes, people lose their sources, their read marks or their reminders.
@MainActor @Suite struct SavedNewsTests {
    @Test func savedSourcesAndReadMarksStillLoad() async {
        let defaults = MemoryDefaults(), web = FakeWeb()
        defaults.set(Data(#"[{"feed":"https://example.com/feed","name":"Example"}]"#.utf8), forKey: "newsSources")
        defaults.set(["1"], forKey: "newsRead https://example.com/feed")
        web.answer("https://example.com/feed") { .init(body: rss([1, 2])) }
        let store = NewsStore(client: NewsClient(web: web), defaults: defaults)
        #expect(store.sources == [NewsSource(feed: feedURL, name: "Example")])
        await store.refresh()
        #expect(store.shown.map { store.isUnread($0.id) } == [true, false])
    }

    /// Also in a notification that waits in macOS.
    @Test func theFormatOfAReminderStays() throws {
        let json = #"{"news":{"feed":"https://example.com/feed","item":"7","source":"Example"},"#
            + #""owner":"","repo":"","title":"Item 7","url":"https://example.com/7"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        #expect(String(decoding: try encoder.encode(ReminderSubject(newsItem())), as: UTF8.self) == json)
        #expect(try JSONDecoder().decode(ReminderSubject.self, from: Data(json.utf8)) == ReminderSubject(newsItem()))
    }
}
