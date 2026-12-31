import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import NewsFeature

@MainActor @Suite struct UnreadNewsWidgetTests {
    private let web = FakeWeb(), storage = MemoryStorage()

    private func makeStore() -> NewsStore { NewsStore(client: NewsClient(web: web), storage: storage) }
    private func feed(_ name: String) -> URL { URL(string: "https://\(name).example.com/feed")! }
    private func answer(_ name: String, _ numbers: [Int]) {
        web.answer(feed(name).absoluteString) { .init(body: rss(numbers, title: name)) }
    }
    private func fail(_ name: String, _ error: URLError.Code) {
        web.answer(feed(name).absoluteString) { throw URLError(error) }
    }

    /// As when Tug starts again: these sources had only the item 0 when the person added them, and now they have these too.
    private func store(_ news: KeyValuePairs<String, [Int]>) async -> NewsStore {
        let before = makeStore()
        for (name, _) in news {
            answer(name, [0])
            _ = await before.add("\(name).example.com/feed")
        }
        for (name, numbers) in news { answer(name, [0] + numbers) }
        return makeStore()
    }

    // MARK: What there is to show

    @Test func withoutSourcesItAsksForOne() {
        let store = makeStore(), widget = UnreadNewsWidget(news: store)
        #expect(widget.state == .needsSetup("Add a website to see its news here.", button: "Add Source…"))
        widget.setUp()
        #expect(store.isAdding && widget.windowID == NewsWindow.id)
    }

    /// Before that, "You have read everything" may be wrong.
    @Test func itSaysThatAllIsReadOnlyOnceAllSourcesAnswered() async {
        let store = await store(["one": [], "slow": []]), widget = UnreadNewsWidget(news: store), gate = Gate()
        #expect(widget.state == .loading)
        web.answer(feed("slow").absoluteString) { await gate.pass(); return .init(body: rss([0], title: "slow")) }
        let refresh = Task { await widget.refresh() }
        await gate.waitForArrival()
        await until { !store.shown.isEmpty }
        #expect(store.shown.count == 1 && widget.state == .loading)
        await gate.open()
        await refresh.value
        #expect(widget.state == .empty("You have read everything.") && widget.problem == nil)
    }

    /// A website that writes all day has unread items at any time, and would hide the others.
    @Test func theSourcesWithTheFewestUnreadItemsComeFirst() async {
        let store = await store(["loud": [1, 2, 3, 4], "quiet": [1], "newer": [7], "read": []]), widget = UnreadNewsWidget(news: store)
        await widget.refresh()
        #expect(widget.state == .ready)
        #expect(store.unreadBySource.map(\.source.name) == ["newer", "quiet", "loud"])
        #expect(store.unreadBySource.map(\.count) == [1, 1, 4] && store.unreadBySource.map(\.newest.id.item) == ["7", "1", "4"])
        store.setRead(true, .init(feed: feed("loud"), item: "4"))
        #expect(store.unreadBySource.last?.count == 3 && store.unreadBySource.last?.newest.id.item == "3")
    }

    // MARK: What went wrong

    @Test func aSourceThatFailsDoesNotHideTheOthers() async {
        let store = await store(["one": [1], "two": []]), widget = UnreadNewsWidget(news: store)
        fail("two", .timedOut)
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == "two: The website didn’t answer in time.")
        store.markAllAsRead(in: .all)
        #expect(widget.state == .empty("You have read everything."))
    }

    /// Nobody knows then what is unread.
    @Test func whenNoSourceWasEverReadItSaysOnlyWhy() async {
        let store = await store(["one": [1], "two": []]), widget = UnreadNewsWidget(news: store)
        fail("one", .notConnectedToInternet)
        fail("two", .notConnectedToInternet)
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "2 sources can’t be read: This Mac has no internet connection.")
        fail("two", .timedOut)
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "2 sources can’t be read.")
    }

    // MARK: The rows

    @Test func aClickShowsTheSourceInTheWindow() async {
        let store = await store(["loud": [1, 2], "quiet": [1]]), widget = UnreadNewsWidget(news: store)
        await widget.refresh()
        var opened: [String] = []
        let content = widget.content.environment(\.widgetWindow, WidgetWindow(id: NewsWindow.id) { opened.append($0) })
        #expect(press("loud", in: draw(content, size: NSSize(width: 340, height: 220))))
        #expect(opened == ["news"] && store.selection == .source(feed("loud")))
        // The person sees them there, and opens those they want.
        #expect(store.unreadCount(in: .all) == 3)
    }

    /// Its store reads by itself from the start of Tug on, also while nobody can see the dashboard.
    @Test func theDashboardDoesNotReadItByItself() { #expect(UnreadNewsWidget(news: makeStore()).refreshInterval == nil) }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(UnreadNewsWidget(news: makeStore()).id == "news.unread") }
}
