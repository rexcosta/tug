import Foundation
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import NewsFeature

/// What a Tug from before has saved. If this changes, people lose their sources, their read marks or their reminders.
@MainActor @Suite struct SavedNewsTests {
    private let web = FakeWeb()

    init() { web.answer("https://example.com/feed") { .init(body: rss([1, 2])) } }

    private func makeStore(_ storage: any Storage) -> NewsStore { NewsStore(client: NewsClient(web: web), storage: storage) }

    @Test func theSourcesAndReadMarksMoveIntoTheFolder() async throws {
        let place = try Place()
        place.preferences.set(Data(#"[{"feed":"https://example.com/feed","name":"Example"}]"#.utf8), forKey: "newsSources")
        place.preferences.set(["1"], forKey: "newsRead https://example.com/feed")
        let store = makeStore(try await place.open())
        #expect(store.sources == [NewsSource(feed: feedURL, name: "Example")])
        await store.refresh()
        #expect(store.shown.map { store.isUnread($0.id) } == [true, false])
    }

    @Test func theFormatOfTheFilesStays() async {
        let storage = MemoryStorage()
        _ = await makeStore(storage).add("example.com/feed")
        #expect(storage.files.mapValues { String(decoding: $0, as: UTF8.self) } == [
            "news.json": """
                {
                  "sources" : [
                    {
                      "feed" : "https://example.com/feed",
                      "name" : "Example"
                    }
                  ]
                }
                """,
            "news-read.json": """
                {
                  "read" : {
                    "https://example.com/feed" : [
                      "2",
                      "1"
                    ]
                  }
                }
                """,
        ])
        #expect(makeStore(storage).sources == [NewsSource(feed: feedURL, name: "Example")])
    }

    /// Each on its own: without the marks, the sources are still there.
    @Test func filesThatCanNotBeUnderstoodAreSetAside() {
        let storage = MemoryStorage(["news-read.json": Data("{ not json".utf8), "news.json": Data("{ not json".utf8)])
        #expect(makeStore(storage).sources.isEmpty && Set(storage.setAside) == ["news-read.json", "news.json"])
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
