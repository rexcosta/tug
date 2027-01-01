import Shared
import SwiftUI
import Testing
import TestSupport
@testable import RemindersFeature

/// The title that a note has now, and what a view was told.
@MainActor @Observable final class Title {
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
        store = ReminderStore(scheduler: scheduler, storage: MemoryStorage(), now: { [clock] in clock.now })
    }

    private func goOff() async {
        clock.now += 2 * 3600
        await store.sync()
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test(arguments: [RemindersPanel.Tab.upcoming, .history])
    func thePanelNeedsOnlyWhatItIsGiven(tab: RemindersPanel.Tab) async {
        for subject in [ReminderSubject.pr(1), .repository, .aNote, .newsItem, .workItem, .event()] { await store.set(subject, .in1Hour) }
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
        (ReminderSubject.pr(1), "app-ios #1, PR 1"), (.repository, "app-ios, Repository of your-org"), (.aNote, "Release 2.0, Note"),
        (.newsItem, "Item 7, Example"), (.workItem, "TEAM-431, Crash when saving a draft offline"), (.event(), "Dentist, On "),
    ], [RemindersPanel.Tab.upcoming, .history])
    func aClickClosesThePanelAndShowsWhatTheReminderIsAbout(_ reminder: (subject: ReminderSubject, text: String), tab: RemindersPanel.Tab) async {
        await store.set(reminder.subject, .in1Hour)
        if tab == .history { await goOff() }
        var calls: [String] = []
        let panel = RemindersPanel(
            reminders: store, tab: tab, noteTitle: { _ in "Release 2.0" }, show: { calls.append($0.id) }, close: { calls.append("close") }
        )
        #expect(press(reminder.text, in: draw(panel)))
        #expect(calls == ["close", reminder.subject.id])
    }

    /// The reminder saved the title of that time.
    @Test func aNoteShowsTheTitleItHasNow() {
        func name(_ title: String?) -> String { ReminderSubject.aNote.name(noteTitle: { _ in title }) }
        #expect(name("Release 2.0") == "Release 2.0" && name(nil) == "Release checklist")
    }

    /// For VoiceOver, as the row next to them. Also when the title changes while the panel is open, or the note is gone.
    @Test(arguments: [RemindersPanel.Tab.upcoming, .history])
    func theButtonsOfANoteSayTheTitleItHasNow(tab: RemindersPanel.Tab) async throws {
        await store.set(.aNote, .in1Hour)
        if tab == .history { await goOff() }
        let time = reminderTime(try #require(store.all.first).dueAt), title = Title()
        let window = draw(RemindersPanel(reminders: store, tab: tab, noteTitle: { _ in title.tell() }, show: { _ in }, close: {}))
        for (now, name) in [("Release 2.0", "Release 2.0"), ("Release 3.0", "Release 3.0"), (nil, "Release checklist")] {
            title.now = now
            window.layoutIfNeeded()
            let buttons = menuNames(in: window) + spoken(in: window).filter { $0.hasPrefix("Delete") }
            let upcoming = ["Change", "Delete"].map { "\($0) the reminder for \(name)" }
            #expect(buttons == (tab == .upcoming ? upcoming : ["Remind again about \(name), \(time)"]))
        }
    }

    /// And only where the history is.
    @Test func theHistoryCanBeClearedWhenThereIsOne() async {
        func clear(in tab: RemindersPanel.Tab) -> Bool {
            press("Clear History", in: draw(RemindersPanel(reminders: store, tab: tab, noteTitle: { _ in nil }, show: { _ in }, close: {})))
        }
        await store.set(.pr(1), .in1Hour)
        #expect(!clear(in: .upcoming) && !clear(in: .history))
        await goOff()
        await store.set(.pr(2), .in1Hour)
        #expect(!clear(in: .upcoming) && clear(in: .history))
        await until { store.history.isEmpty }
        #expect(store.history.isEmpty && store.upcoming.map(\.subject.number) == [2])
    }

    /// The person would miss one otherwise, and not know it.
    @Test(arguments: [RemindersPanel.Tab.upcoming, .history], [(0, nil), (1, "1 reminder can’t be read"), (2, "2 reminders can’t be read")])
    func thePanelSaysWhatTugCanNotRead(tab: RemindersPanel.Tab, unreadable: (count: Int, text: String?)) async {
        let file = #"{"reminders":[\#(Array(repeating: "{}", count: unreadable.count).joined(separator: ","))]}"#
        let store = ReminderStore(scheduler: scheduler, storage: MemoryStorage(["reminders.json": Data(file.utf8)]), now: { [clock] in clock.now })
        func said() -> String? {
            let window = draw(RemindersPanel(reminders: store, tab: tab, noteTitle: { _ in nil }, show: { _ in }, close: {}))
            return spoken(in: window).first { $0.hasSuffix("can’t be read") }
        }
        #expect(said() == unreadable.text)
        await store.set(.pr(1), .in1Hour)
        clock.now += 2 * 3600
        await store.sync()
        #expect(said() == unreadable.text)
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

    /// A date field keeps a 5 for a moment, because it could become a 50.
    @Test func whatWasJustTypedCounts() async throws {
        clock.now = .now
        await store.set(.pr(1), .in3Days)
        let view = CustomReminderSheet(reminders: store, request: .init(.pr(1))).environment(\.locale, Locale(identifier: "en_GB"))
        let sheet = draw(view), date = try #require(views(NSDatePicker.self, in: sheet.contentView).first)
        #expect(sheet.makeFirstResponder(date))
        // Over the day, the month, the year and the hour to the minutes.
        await type("\t\t\t\t5", in: sheet)
        #expect(press("Set Reminder", in: sheet))
        func minute() -> Int? { store.upcoming.first.map { Calendar.current.component(.minute, from: $0.dueAt) } }
        await until { minute() == 5 }
        #expect(minute() == 5)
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
