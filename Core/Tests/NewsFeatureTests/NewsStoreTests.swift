import Foundation
import Testing
import TestSupport
@testable import NewsFeature

/// The times that the loop waited.
@MainActor private final class Waits { var all: [Duration] = [] }

@MainActor @Suite struct NewsStoreTests {
    private let web = FakeWeb()
    private let storage = MemoryStorage()
    private let address = "https://example.com/feed"

    private func makeStore() -> NewsStore { NewsStore(client: NewsClient(web: web), storage: storage) }

    /// The read items of that feed, as saved.
    private var savedIDs: [String]? {
        let file = storage.read("news-read.json").flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: [String: [String]]]
        return file?["read"]?[address]
    }

    /// A store that follows https://example.com/feed, which had the items 1 and 2 when it was added.
    private func storeWithASource() async -> NewsStore {
        web.answer(address) { .init(body: rss([1, 2])) }
        let store = makeStore()
        _ = await store.add("example.com/feed")
        return store
    }

    @Test func aNewSourceIsSelectedAndItsItemsAreRead() async {
        let store = await storeWithASource()
        #expect(store.sources == [NewsSource(feed: feedURL, name: "Example")] && store.selection == .source(feedURL))
        #expect(store.shown.map(\.id.item) == ["2", "1"] && store.unreadCount(in: .all) == 0)
    }

    @Test func whatCameOutWhileTugWasClosedIsUnread() async {
        _ = await storeWithASource()
        web.answer(address) { .init(body: rss([1, 2, 3])) }
        let store = makeStore()
        #expect(store.sources.map(\.name) == ["Example"] && store.unreadCount(in: .all) == 0)
        await store.refresh()
        #expect(store.shown.map { store.isUnread($0.id) } == [true, false, false])
        #expect(store.unreadCount(in: .source(feedURL)) == 1 && store.unreadCount(in: .all) == 1)
    }

    /// As when a click on a notification starts Tug and opens the item of a reminder.
    @Test func anItemOpenedBeforeTheFirstReadingIsRead() async {
        _ = await storeWithASource()
        web.answer(address) { .init(body: rss([1, 2, 3])) }
        let store = makeStore()
        store.setRead(true, .init(feed: feedURL, item: "3"))
        await store.refresh()
        #expect(store.shown.count == 3 && store.unreadCount(in: .all) == 0)
    }

    /// The marks belong to the address of the source, and relative links to where the feed is now.
    @Test func aFeedThatMovedKeepsItsMarksAndItsLinks() async {
        let moved = "https://cdn.example.com/x/feed"
        let one = #"<entry><id>1</id><link href="one"/><published>2026-12-01T10:00:00Z</published></entry>"#
        let two = #"<entry><id>2</id><link href="two"/><published>2026-12-02T10:00:00Z</published></entry>"#
        web.answer(address) { .init(body: atom(one), movedTo: moved) }
        let store = makeStore()
        _ = await store.add("example.com/feed")
        #expect(store.sources.map(\.feed) == [feedURL] && store.shown.map(\.page.absoluteString) == ["https://cdn.example.com/x/one"])
        store.setRead(false, store.shown[0].id)
        #expect(store.unreadCount(in: .all) == 1)
        store.setRead(true, store.shown[0].id)

        web.answer(address) { .init(body: atom(one + two), movedTo: moved) }
        await store.refresh()
        #expect(store.shown.map(\.page.absoluteString) == ["https://cdn.example.com/x/two", "https://cdn.example.com/x/one"])
        #expect(store.shown.map { store.isUnread($0.id) } == [true, false])
        store.setRead(true, store.shown[0].id)
        #expect(store.unreadCount(in: .all) == 0)
    }

    @Test func readAndUnreadAreKept() async {
        let store = await storeWithASource(), one = NewsItem.ID(feed: feedURL, item: "1")
        store.setRead(false, one)
        #expect(store.isUnread(one) && savedIDs == ["2"])
        store.setRead(true, one)
        #expect(!store.isUnread(one) && Set(savedIDs ?? []) == ["1", "2"])
        store.setRead(false, one)
        store.markAllAsRead(in: .all)
        #expect(store.unreadCount(in: .all) == 0 && savedIDs?.count == 2)
    }

    @Test func theSameIDInTwoSourcesIsTwoItems() async {
        let store = await storeWithASource()
        web.answer("https://other.example.com/feed") { .init(body: rss([1], title: "Other")) }
        _ = await store.add("other.example.com/feed")
        store.setRead(false, .init(feed: feedURL, item: "1"))
        #expect(store.unreadCount(in: .all) == 1 && store.unreadCount(in: .source(URL(string: "https://other.example.com/feed")!)) == 0)
    }

    @Test func sourcesAreSortedByNameAndAllNewsByDate() async {
        web.answer("https://b.example.com/feed") { .init(body: rss([1, 3], title: "Beta 10")) }
        web.answer("https://a.example.com/feed") { .init(body: rss([2], title: "beta 2")) }
        let store = makeStore()
        _ = await store.add("b.example.com/feed")
        _ = await store.add("a.example.com/feed")
        store.selection = .all
        #expect(store.sources.map(\.name) == ["beta 2", "Beta 10"] && store.shown.map(\.id.item) == ["3", "2", "1"])
    }

    @Test func aSourceFollowsTheTitleOfItsFeed() async {
        let store = await storeWithASource()
        web.answer(address) { .init(body: rss([1, 2], title: "New name")) }
        await store.refresh()
        #expect(store.sources.map(\.name) == ["New name"] && store.shown.allSatisfy { $0.source == "New name" } && makeStore().sources == store.sources)
    }

    @Test(arguments: [
        (FakeWeb.Answer(status: 503), "The website has a problem (503)."),
        (.init(body: Data("<html><body>Welcome to our Wi-Fi</body></html>".utf8)), "There is no feed at this address."),
        (.init(body: Data("<rss>\n<channel></rss>".utf8)), "The feed has an error in its XML, on line 2."),
    ])
    func aSourceThatFailsKeepsItsItemsAndSaysWhy(answer: FakeWeb.Answer, reason: String) async {
        let store = await storeWithASource()
        web.answer(address) { answer }
        await store.refresh()
        #expect(store.problem(of: feedURL) == reason && store.shown.count == 2 && store.unreadCount(in: .all) == 0)
        web.answer(address) { .init(status: 304) }
        await store.refresh()
        #expect(store.problem(of: feedURL) == nil && store.shown.count == 2)
    }

    @Test func aSlowSourceDoesNotHoldUpTheOthers() async {
        let store = await storeWithASource(), gate = Gate(), other = URL(string: "https://other.example.com/feed")!
        web.answer(other.absoluteString) { .init(body: rss([1], title: "Other")) }
        _ = await store.add("other.example.com/feed")
        web.answer(address) { await gate.pass(); return .init(status: 304) }
        web.answer(other.absoluteString) { .init(body: rss([1, 2], title: "Other")) }
        let refresh = Task { await store.refresh() }
        await until { store.unreadCount(in: .source(other)) > 0 }
        #expect(store.unreadCount(in: .source(other)) == 1 && store.isRefreshing)
        await gate.open()
        await refresh.value
        #expect(!store.isRefreshing)
    }

    @Test func anEmptyAnswerChangesNothing() async {
        let store = await storeWithASource()
        web.answer(address) { .init(body: rss([])) }
        await store.refresh()
        #expect(store.shown.count == 2 && store.problem(of: feedURL) == nil)
    }

    @Test func theLast500ThatLeftStayRead() async {
        web.answer(address) { .init(body: rss(Array(1...600))) }
        let store = makeStore()
        _ = await store.add("example.com/feed")
        web.answer(address) { .init(body: rss([601])) }
        await store.refresh()
        #expect(savedIDs?.count == 500)
        web.answer(address) { .init(body: rss(Array(1...601))) }
        await store.refresh()
        #expect(store.unreadCount(in: .all) == 101)
    }

    /// Tug refreshes every 30 minutes, and the file can be large.
    @Test func aRefreshWithoutNewsSavesNothing() async {
        let store = await storeWithASource()
        storage.remove("news-read.json")
        await store.refresh()
        #expect(store.shown.count == 2 && savedIDs == nil)
    }

    @Test func aFeedThatIsThereAlreadyIsOnlySelected() async {
        let store = await storeWithASource()
        web.answer(address) { .init(body: rss([1, 2, 3])) }
        await store.refresh()
        store.selection = .all
        #expect(await store.add("http://example.com/feed") == .source)
        #expect(store.sources.count == 1 && store.selection == .source(feedURL) && store.unreadCount(in: .all) == 1)
    }

    @Test func thePersonChoosesBetweenSeveralFeeds() async {
        let tags = ["feed", "b"].map { #"<link rel="alternate" type="application/rss+xml" href="/\#($0)">"# }.joined()
        web.answer("https://example.com") { .init(body: Data(tags.utf8)) }
        web.answer(address) { .init(body: rss([1])) }
        let store = makeStore()
        guard case .choices(let feeds) = await store.add("example.com") else { Issue.record("no choices"); return }
        #expect(feeds.count == 2 && store.sources.isEmpty)
        #expect(await store.add(feeds[0]) == .source)
        #expect(await store.add(feeds[1]) == .failed("There is no website at this address."))
        #expect(store.sources.map(\.feed) == [feedURL])
    }

    @Test func aCancelledAddAddsNothing() async {
        let gate = Gate(), store = makeStore()
        web.answer(address) { await gate.pass(); return .init(body: rss([1])) }
        let adding = Task { await store.add("example.com/feed") }
        await gate.waitForArrival()
        adding.cancel()
        await gate.open()
        _ = await adding.value
        #expect(store.sources.isEmpty && makeStore().sources.isEmpty)
    }

    @Test func aRemovedSourceIsForgottenAlsoWhileItIsRead() async {
        let store = await storeWithASource(), gate = Gate()
        web.answer(address) { await gate.pass(); return .init(body: rss([1, 2, 3])) }
        let refresh = Task { await store.refresh() }
        await gate.waitForArrival()
        store.remove(feedURL)
        await gate.open()
        await refresh.value
        #expect(store.sources.isEmpty && store.shown.isEmpty && store.selection == .all)
        #expect(savedIDs == nil && makeStore().sources.isEmpty)
    }

    @Test func aRefreshDuringARefreshWaitsForIt() async {
        let store = await storeWithASource(), gate = Gate()
        web.answer(address) { await gate.pass(); return .init(status: 304) }
        let first = Task { await store.refresh() }
        await gate.waitForArrival()
        let second = Task { await store.refresh() }
        await Task.yield()
        await gate.open()
        await first.value
        await second.value
        #expect(web.requests.count == 2)
    }

    @Test(arguments: [(URLError.Code.notConnectedToInternet, 60), (.cannotFindHost, 60), (.networkConnectionLost, 1_800), (.timedOut, 1_800)])
    func withoutAConnectionTheNextTryIsAfterAMinute(code: URLError.Code, seconds: Int) async {
        let store = await storeWithASource(), waits = Waits()
        web.answer(address) { throw URLError(code) }
        await Task {
            await store.keepFresh { wait in
                waits.all.append(wait)
                web.answer(address) { .init(status: 304) }
                if waits.all.count == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }.value
        #expect(waits.all == [.seconds(seconds), .seconds(1_800)])
    }
}
