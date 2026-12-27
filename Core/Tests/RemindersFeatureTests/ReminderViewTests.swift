import Shared
import SwiftUI
import Testing
import TestSupport
@testable import RemindersFeature

/// The title that a note has now, and what the panel was told.
@MainActor @Observable private final class Title {
    var now: String? = "Release 2.0"
    @ObservationIgnored private(set) var told: [String?] = []

    func tell() -> String? {
        told.append(now)
        return now
    }
}

@MainActor @Suite struct ReminderViewTests {
    private let scheduler = FakeScheduler()
    private let clock = Clock()
    private let store: ReminderStore

    init() {
        store = ReminderStore(scheduler: scheduler, defaults: MemoryDefaults(), now: { [clock] in clock.now })
    }

    private func goOff() async {
        clock.now += 2 * 3600
        await store.sync()
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test(arguments: [RemindersPanel.Tab.upcoming, .history])
    func thePanelNeedsOnlyWhatItIsGiven(tab: RemindersPanel.Tab) async {
        for subject in [ReminderSubject.pr(1), .repository, .aNote, .newsItem, .workItem] { await store.set(subject, .in1Hour) }
        if tab == .history { await goOff() }
        let title = Title()
        let window = draw(RemindersPanel(reminders: store, tab: tab, noteTitle: { _ in title.tell() }, show: { _ in }, close: {}))
        #expect(title.told.last == "Release 2.0")
        // The note gets another title while the panel is open.
        title.now = "Release 3.0"
        window.layoutIfNeeded()
        #expect(title.told.last == "Release 3.0")
        // Opening the history reads it.
        await until { store.unreadCount == 0 }
        #expect(store.unreadCount == 0)
    }

    /// What opens then is for the app to know.
    @Test(arguments: [
        (ReminderSubject.pr(1), "app-ios #1"), (.repository, "app-ios"), (.aNote, "Release 2.0"), (.newsItem, "Item 7"), (.workItem, "TEAM-431"),
    ], [RemindersPanel.Tab.upcoming, .history])
    func aClickClosesThePanelAndShowsWhatTheReminderIsAbout(_ reminder: (subject: ReminderSubject, name: String), tab: RemindersPanel.Tab) async {
        await store.set(reminder.subject, .in1Hour)
        if tab == .history { await goOff() }
        var calls: [String] = []
        let panel = RemindersPanel(
            reminders: store, tab: tab, noteTitle: { _ in "Release 2.0" }, show: { calls.append($0.id) }, close: { calls.append("close") }
        )
        #expect(press(reminder.name, in: draw(panel)))
        #expect(calls == ["close", reminder.subject.id])
    }

    /// The reminder saved the title of that time.
    @Test func aNoteShowsTheTitleItHasNow() {
        func name(_ title: String?) -> String {
            ReminderSummary(reminder: Reminder(subject: .aNote, dueAt: clock.now), noteTitle: { _ in title }, show: { _ in }, close: {}).name
        }
        #expect(name("Release 2.0") == "Release 2.0" && name(nil) == "Release checklist")
    }

    @Test func theButtonNeedsOnlyWhatItIsGiven() async {
        await store.set(.pr(1), .in1Hour)
        await goOff()
        #expect(store.unreadCount == 1)
        _ = draw(RemindersButton(reminders: store, noteTitle: { _ in nil }, show: { _ in }))
    }

    /// With a reminder that is to come, it starts with the time of that one.
    @Test func theSheetNeedsOnlyWhatItIsGiven() async {
        clock.now = .now
        await store.set(.pr(1), .in3Days)
        func sheet(_ subject: ReminderSubject) -> NSWindow { draw(CustomReminderSheet(reminders: store, request: .init(subject))) }
        #expect(views(NSDatePicker.self, in: sheet(.pr(1)).contentView).first?.dateValue == store.upcoming.first?.dueAt)
        #expect(views(NSDatePicker.self, in: sheet(.pr(2)).contentView).isEmpty)
    }

    /// Every window has the sheet and the messages, and the store has one of each at a time.
    @Test func onlyTheWindowOfASubjectHasItsSheetAndItsMessage() async {
        let main = ReminderDialogs(reminders: store) { $0.kind == .pullRequest }, notes = ReminderDialogs(reminders: store) { $0.note != nil }
        store.customize(.aNote)
        #expect(notes.customizing.wrappedValue?.subject == .aNote && main.customizing.wrappedValue == nil)
        scheduler.isAllowed = false
        await store.set(.pr(1), .in1Hour)
        #expect(main.showsProblem.wrappedValue && !notes.showsProblem.wrappedValue)
    }
}
