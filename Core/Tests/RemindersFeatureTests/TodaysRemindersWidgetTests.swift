import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import RemindersFeature

/// On the clock of this Mac, because that says which day is today. The clocks change nowhere in these days.
private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
}

@MainActor @Suite struct TodaysRemindersWidgetTests {
    private final class Shown { var subjects: [ReminderSubject] = [] }

    private let scheduler = FakeScheduler(), clock = Clock(), title = Title(), shown = Shown()
    private let store: ReminderStore
    private let widget: TodaysRemindersWidget

    init() {
        store = ReminderStore(scheduler: scheduler, storage: MemoryStorage(), now: { [clock] in clock.now })
        widget = TodaysRemindersWidget(reminders: store, noteTitle: { [title] _ in title.tell() }, show: { [shown] in shown.subjects.append($0) })
    }

    /// The person sets them on the 13th at 8:00. Then it is the 14th at 12:00, and what was due has gone off.
    private func set(_ reminders: KeyValuePairs<ReminderSubject, Date>) async {
        clock.now = time(13, 8)
        for (subject, date) in reminders { await store.set(subject, at: date) }
        clock.now = time(14, 12)
        await store.sync()
        scheduler.goOff(Set(store.history.map(\.id)))
    }

    private func draw() -> NSWindow { TestSupport.draw(widget.content, size: NSSize(width: 340, height: 220)) }

    /// From the top to the bottom.
    private var rows: [String] { store.today.map { "\($0.subject.name) \(store.hasGoneOff($0) ? "missed" : "to come")" } }

    // MARK: What there is to show

    @Test func withoutRemindersForTodayItSaysSo() async {
        #expect(widget.state == .empty("No reminders for today."))
        await set([.pr(1): time(14, 9), .pr(2): time(15, 9)])
        #expect(widget.state == .ready)
        // Now the first one is read, and the other one is for tomorrow.
        _ = await store.enterHistory()
        #expect(widget.state == .empty("No reminders for today."))
    }

    @Test func whatThePersonMissedComesFirst() async {
        await set([.pr(1): time(13, 9), .pr(2): time(14, 9), .pr(3): time(14, 18), .pr(4): time(14, 15), .pr(5): time(15, 9)])
        #expect(rows == ["app-ios #2 missed", "app-ios #1 missed", "app-ios #4 to come", "app-ios #3 to come"])
    }

    /// The store looks at the clock only now and then. Until it does, a reminder that is due stays where it was.
    @Test func aroundMidnightAReminderNeverShowsTwiceOrNotAtAll() async {
        clock.now = time(14, 23, 50)
        await store.set(.pr(1), at: time(14, 23, 59))
        await store.set(.pr(2), at: time(15, 0))
        await store.set(.pr(3), at: time(15, 0, 30))
        #expect(rows == ["app-ios #1 to come"])
        clock.now = time(15, 0)
        #expect(rows == ["app-ios #1 to come"])
        await store.sync()
        #expect(rows == ["app-ios #2 missed", "app-ios #1 missed", "app-ios #3 to come"])
        #expect(press("app-ios #1, Unread, \(reminderTime(time(14, 23, 59))) · PR 1", in: draw()))
    }

    /// By itself, also when nothing is to come. The clock runs here, and has a second left. This Mac isn't in the time zone of the store.
    @Test(arguments: [[], [Reminder(subject: .pr(2), dueAt: at("2026-10-15T03:30:00Z"))]])
    func atMidnightAnotherDayIsToday(next: [Reminder]) async {
        let midnight = at("2026-10-14T18:30:00Z"), missed = Reminder(subject: .pr(1), dueAt: at("2026-10-14T03:30:00Z"))
        let storage = MemoryStorage(), ahead = midnight.timeIntervalSinceNow - 1
        storage.save(["reminders": [missed] + next], to: "reminders.json")
        let store = ReminderStore(
            scheduler: scheduler, storage: storage, now: { .now + ahead }, calendar: { TestSupport.calendar(in: "Asia/Kolkata") }
        )
        await store.sync()
        // On a busy Mac, it can be midnight already.
        #expect(store.today == [missed] && store.isToday(missed) || .now + ahead >= midnight)
        await until { !store.isToday(missed) }
        #expect(store.today == [missed] + next && !store.isToday(missed))
    }

    /// Between its look at the clock and the plan for the next one, such as while macOS gets a reminder.
    @Test func midnightCanPassWhileTheStoreIsBusy() async {
        clock.now = time(14, 23, 59)
        scheduler.beforeScheduling = { @MainActor [clock] in clock.now = time(15, 0) }
        await store.set(.pr(1), at: time(15, 9))
        await until { !store.today.isEmpty }
        #expect(rows == ["app-ios #1 to come"])
    }

    // MARK: The rows

    /// What the person missed can fill the card. Then the next one would be a surprise.
    @Test func theNextOneOfTodayAlwaysHasARow() async {
        await set([
            .pr(1): time(13, 9), .pr(2): time(13, 10), .pr(3): time(13, 11), .pr(4): time(14, 8), .pr(5): time(14, 9), .pr(6): time(14, 10),
            .pr(7): time(14, 18), .pr(8): time(14, 15),
        ])
        // Below the title of the window.
        let names = spoken(in: draw()).dropFirst().map { $0.prefix { $0 != "," } }
        #expect(names == ["app-ios #6", "app-ios #5", "app-ios #4", "app-ios #8", "4 more"])
    }

    @Test(arguments: [
        (ReminderSubject.pr(1), "app-ios #1", "PR 1"), (.repository, "app-ios", "Repository of your-org"), (.aNote, "Release 2.0", "Note"),
        (.newsItem, "Item 7", "Example"), (.workItem, "TEAM-431", "Crash when saving a draft offline"),
    ])
    func aRowSaysWhatItIsAboutAndWhen(subject: ReminderSubject, name: String, detail: String) async {
        await set([subject: time(14, 15, 30)])
        #expect(press("\(name), \(clockTime(time(14, 15, 30))) · \(detail)", in: draw()))
    }

    /// The day only when it isn't today.
    @Test func aMissedReminderSaysSoAndOnWhichDay() async {
        await set([.pr(1): time(13, 9), .pr(2): time(14, 9)])
        let window = draw()
        #expect(press("app-ios #1, Unread, \(reminderTime(time(13, 9))) · PR 1", in: window))
        #expect(press("app-ios #2, Unread, \(clockTime(time(14, 9))) · PR 2", in: window))
    }

    @Test func anItemCanBeMissedAndToComeAtTheSameTime() async {
        await set([.pr(1): time(14, 9)])
        await store.set(.pr(1), at: time(14, 15))
        let window = draw()
        #expect(press("app-ios #1, Unread, \(clockTime(time(14, 9))) · PR 1", in: window))
        #expect(press("app-ios #1, \(clockTime(time(14, 15))) · PR 1", in: window))
    }

    @Test func theRowsFollowTheTitlesOfNotesAndTheTime() async {
        await set([.aNote: time(14, 15)])
        let window = draw()
        title.now = "Release 3.0"
        window.layoutIfNeeded()
        #expect(press("Release 3.0, \(clockTime(time(14, 15))) · Note", in: window))
        clock.now = time(14, 15)
        await store.sync()
        window.layoutIfNeeded()
        #expect(press("Release 3.0, Unread, \(clockTime(time(14, 15))) · Note", in: window))
    }

    // MARK: Clicks

    /// As a click on its notification does.
    @Test func aClickOnAMissedReminderShowsItAndReadsIt() async {
        await set([.pr(1): time(14, 9), .pr(2): time(14, 10)])
        #expect(press("app-ios #1", in: draw()) && shown.subjects == [.pr(1)])
        await until { scheduler.shown.count == 1 }
        #expect(rows == ["app-ios #2 missed"] && scheduler.shown == [store.today[0].id])
    }

    /// Reading it would take back its notification.
    @Test func aClickOnAReminderThatIsToComeOnlyShowsIt() async {
        await set([.pr(1): time(14, 15)])
        #expect(press("app-ios #1", in: draw()) && shown.subjects == [.pr(1)])
        await store.sync()
        // The notification never left macOS.
        #expect(store.today.map(\.isRead) == [false] && scheduler.ids == [store.today[0].id] && scheduler.scheduled == 1)
    }

    /// The panel reads all that it shows. But the dashboard is open all day, also while nobody looks.
    @Test func showingTheWidgetReadsNothing() async {
        await set([.pr(1): time(13, 9), .pr(2): time(14, 9)])
        let window = draw()
        await store.sync()
        #expect(store.unreadCount == 2 && scheduler.shown.count == 2)
        withExtendedLifetime(window) {}
    }

    // MARK: Right-clicks

    /// Right-clicks the only row, which is in the middle, and chooses a command, also one in a submenu. Returns the titles of all commands.
    @discardableResult private func rightClick(_ choices: String...) throws -> [String] {
        let window = draw()
        var menu = try #require(menu(at: NSPoint(x: 170, y: 110), in: window))
        let titles = menu.items.map(\.title)
        for choice in choices {
            let item = try #require(menu.item(withTitle: choice))
            if let submenu = item.submenu { menu = submenu } else { menu.performActionForItem(at: menu.index(of: item)) }
        }
        return titles
    }

    @Test func aMissedReminderCanBeReadWithoutShowingIt() async throws {
        await set([.pr(1): time(14, 9)])
        #expect(try rightClick("Mark as Read") == ["Mark as Read", "Remind Again"])
        await until { scheduler.shown.isEmpty }
        #expect(rows.isEmpty && store.history.count == 1 && scheduler.shown.isEmpty && shown.subjects.isEmpty)
    }

    /// The new reminder takes its place, or the person would still have missed it.
    @Test func aMissedReminderCanBeSetAgain() async throws {
        await set([.pr(1): time(14, 9)])
        try rightClick("Remind Again", "In 1 Hour")
        await until { scheduler.ids.count == 1 && scheduler.shown.isEmpty }
        #expect(rows == ["app-ios #1 to come"] && store.today[0].dueAt == time(14, 13) && store.history.isEmpty)
    }

    @Test func aReminderThatIsToComeCanGetAnotherTime() async throws {
        await set([.pr(1): time(14, 15)])
        #expect(try rightClick("Change", "In 1 Hour") == ["Change", "Delete"])
        await until { store.today.first?.dueAt == time(14, 13) }
        #expect(store.upcoming.map(\.dueAt) == [time(14, 13)])
    }

    /// Its times go by the event, as in the panel. The other reminders of the event stay.
    @Test func aReminderOfAnEventGetsAnotherRule() async throws {
        clock.now = time(14, 12)
        let event = ReminderSubject.event(.moments(time(14, 16), to: time(14, 16, 30)))
        await store.add([ReminderRule(1, .hours, .before), ReminderRule(1, .days, .after)], to: event)
        #expect(press("Dentist, \(clockTime(time(14, 15))) · 1 hour before", in: draw()) && shown.subjects == [event])
        #expect(try rightClick("Change", "10 Minutes Before") == ["Change", "Delete"])
        await until { store.today.first?.dueAt == time(14, 15, 50) }
        #expect(store.upcoming.map(\.rule) == [ReminderRule(10, .minutes, .before), ReminderRule(1, .days, .after)])
        try rightClick("Change", "Custom…")
        #expect(store.customizing?.subject == event && store.customizing?.replacing == store.today[0].id && store.customizing?.hasRule == true)
    }

    /// Its event isn't in Calendar any more, so it doesn't come. The panel says so.
    @Test func aStoppedReminderIsNotForToday() async {
        clock.now = time(14, 12)
        let event = ReminderSubject.macEvent(.moments(time(14, 16), to: time(14, 16, 30)))
        await store.add([ReminderRule(1, .hours, .before)], to: event)
        #expect(rows == ["Dentist to come"])
        await store.apply([event.id: .missing])
        #expect(rows.isEmpty && store.upcoming.count == 1 && widget.state == .empty("No reminders for today."))
    }

    @Test func aReminderThatIsToComeCanBeDeleted() async throws {
        await set([.pr(1): time(14, 15)])
        try rightClick("Delete")
        await until { scheduler.ids.isEmpty }
        #expect(rows.isEmpty && store.upcoming.isEmpty && scheduler.ids.isEmpty)
    }

    /// The window of the item has the sheet for it.
    @Test func bothCanGetATimeOfThePersonsOwn() async throws {
        await set([.pr(1): time(14, 15)])
        try rightClick("Change", "Custom…")
        #expect(store.customizing?.subject == .pr(1) && store.customizing?.replacing == nil)
        await set([.pr(1): time(14, 9)])
        try rightClick("Remind Again", "Custom…")
        #expect(store.customizing?.subject == .pr(1) && store.customizing?.replacing == store.today[0].id)
    }

    // MARK: On the dashboard

    /// All reminders are in memory, and their panel is no window.
    @Test func itReadsNothingAndHasNoWindow() {
        #expect(widget.refreshInterval == nil && widget.problem == nil && widget.windowID == nil)
        #expect(widget.title == "Today’s Reminders" && widget.symbol == "alarm")
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(widget.id == "reminders.today") }
}
