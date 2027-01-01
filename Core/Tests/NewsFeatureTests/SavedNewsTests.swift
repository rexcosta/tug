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

    private func source(_ name: String) -> String { #"{"feed":"https://example.com/\#(name)","name":"\#(name)"}"# }
    /// A newer Tug can have sources of another kind, and people can change the file.
    nonisolated private static let unreadable = [
        #"{"account":"alice","name":"Mastodon"}"#, #"{"feed":"","name":"Blog"}"#, #"{"feed":"https://example.com/blog"}"#,
        #""https://example.com/blog""#, "null",
    ]
    private func file(_ sources: [String]) -> MemoryStorage {
        let storage = MemoryStorage()
        storage.write(sources, as: "sources", to: "news.json")
        return storage
    }

    @Test(arguments: unreadable) func oneThatCanNotBeReadHidesNoOther(_ unreadable: String) {
        let storage = file([source("a"), unreadable, source("b")]), store = makeStore(storage)
        #expect(store.sources.map(\.name) == ["a", "b"] && store.unreadableCount == 1 && storage.setAside.isEmpty)
    }

    /// So a newer Tug has all of them again.
    @Test func whatCanNotBeReadStaysInTheFile() async {
        let storage = file([source("a")] + Self.unreadable), store = makeStore(storage)
        _ = await store.add("example.com/feed")
        store.remove(URL(string: "https://example.com/a")!)
        #expect(storage.entries(of: "sources", in: "news.json") == [#"{"feed":"https://example.com/feed","name":"Example"}"#] + Self.unreadable)
        #expect(makeStore(storage).unreadableCount == Self.unreadable.count)
    }

    /// People can change the file, and an older Tug puts what it can't read at the end.
    @Test func theOrderInTheFileDoesNotMatter() {
        #expect(makeStore(file([source("b"), source("C"), source("a")])).sources.map(\.name) == ["a", "b", "C"])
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
