import Shared
import SwiftUI
import Testing
import TestSupport
@testable import NewsFeature

/// Stands in for reminders, notes and actions, and writes down what it is asked for.
private final class FakeApp: Reminding, NoteTaking, ActionRunning {
    private(set) var marks: Set<ReminderSubject.ID> = []
    private(set) var asked: [String] = []

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
    func makeNote(text: String, files: [URL]) { asked.append("note \(text) \(files.count)") }
    func actions(of kind: Action.Kind) -> [Action] { [] }
    func run(_ action: Action, on target: ActionTarget) async {}
    func newAction(of kind: Action.Kind) {}
    func chooseFolder(for place: ActionFolder) async -> URL? { nil }
}

@MainActor @Suite struct NewsWindowTests {
    private let web = FakeWeb(), app = FakeApp()

    private func makeStore(_ storage: MemoryStorage = MemoryStorage()) -> NewsStore { NewsStore(client: NewsClient(web: web), storage: storage) }
    private func draw(_ news: NewsStore) -> NSWindow {
        TestSupport.draw(NewsWindow(news: news, reminders: app, notes: app, actions: app))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        web.answer("https://example.com/feed") { .init(body: rss([1, 2])) }
        let store = makeStore()
        _ = await store.add("example.com/feed")
        let window = draw(store)
        await until { app.marks.count == 2 }
        #expect(app.marks == ["news:https://example.com/feed 1", "news:https://example.com/feed 2"])
        withExtendedLifetime(window) {}
    }

    @Test func withoutSourcesItNeedsNoMore() {
        // Pressing + would open the sheet, maybe on the screen of whoever runs the tests.
        _ = draw(makeStore())
        #expect(app.marks.isEmpty)
    }

    /// The person would miss one otherwise, and not know it.
    @Test func itSaysHowManySourcesTugCanNotRead() {
        let storage = MemoryStorage()
        func said() -> String? { spoken(in: draw(makeStore(storage))).first { $0.hasSuffix("can’t be read") } }
        #expect(said() == nil)
        storage.write(["{}"], as: "sources", to: "news.json")
        #expect(said() == "1 source in news.json can’t be read")
    }

    @Test func aNoteStartsWithTheTitleAndTheLink() {
        let menu = NewsItemMenu(item: newsItem(), news: makeStore(), reminders: app, notes: app, actions: app)
        #expect(press("Make a Note", in: TestSupport.draw(VStack { menu })))
        #expect(app.asked == ["note Item 7\nhttps://example.com/7 0"])
    }

    /// The button is in the main window, and the sheet is a window of its own.
    @Test func theSheetAndTheButtonNeedOnlyTheStore() {
        let store = makeStore()
        #expect(press("Cancel", in: TestSupport.draw(AddSourceSheet().environment(store))))
        _ = TestSupport.draw(NewsButton(news: store))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(NewsWindow.id == "news") }
}
