import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

private let dayBefore = ReminderRule(1, .days, .before), monthAfter = ReminderRule(1, .months, .after), yearAfter = ReminderRule(12, .months, .after)

/// All reminders of Tug, in the list and in the small month. It is 14 January 2027, 14:20 in Lisbon.
@MainActor @Suite(.timeLimit(.minutes(2))) struct ReminderRowTests {
    private let setup = CalendarSetup(), reminders = FakeReminders()

    private func reminder(_ subject: ReminderSubject, _ due: String, _ rule: ReminderRule? = nil) -> Reminder {
        Reminder(subject: subject, dueAt: at(due), rule: rule)
    }

    // MARK: The list and the month

    @Test func eachReminderIsOnItsDay() async {
        setup.mac.events = [macEvent("Holiday", days("2027-01-20")), macEvent("Team standup", moments("2027-01-20T09:30:00Z", "2027-01-20T09:45:00Z"))]
        let store = await setup.openStore()
        reminders.all = [
            // It went off, and is part of the history.
            reminder(.pr(1), "2027-01-14T09:00:00Z"), reminder(.repository, "2027-01-20T09:00:00Z"), reminder(.aNote, "2027-01-20T09:30:00Z"),
            reminder(.newsItem, "2027-01-20T09:40:00Z"), reminder(.workItem, "2027-01-21T09:00:00Z"),
            reminder(.event(), "2027-02-14T09:00:00Z", monthAfter), reminder(.pr(2), "2027-03-15T09:00:00Z"),
        ]
        #expect(store.list(with: reminders.all) == [
            "2027-01-14 09:00 app-ios #1", "2027-01-20 Holiday", "2027-01-20 09:00 app-ios", "2027-01-20 Team standup",
            "2027-01-20 09:30 Release checklist", "2027-01-20 09:40 Item 7", "2027-01-21 09:00 TEAM-431", "2027-02-14 09:00 Dentist",
        ])
        // As in the panel. The note has another title by now.
        let others = OtherFeatures(reminders: reminders, actions: FakeActions(), noteTitle: { _ in "Release 2.0" }, show: { _ in })
        let rows = spoken(in: draw(DayList(others: others).environment(store), size: NSSize(width: 340, height: 900)))
        #expect(Set(rows).isSuperset(of: [
            "09:00, Unread reminder, app-ios #1, PR 1", "09:00, Reminder, app-ios, Repository of your-org", "09:30, Reminder, Release 2.0, Note",
            "09:40, Reminder, Item 7, Example", "09:00, Reminder, TEAM-431, Crash when saving a draft offline",
            "09:00, Reminder, Dentist, 1 month after 14 January",
        ]))
        #expect(!rows.contains("No events"))
    }

    /// On its own days, the event has the alarm clock.
    @Test func thoseOfAnEventShowOnOtherDays() {
        let store = setup.makeStore(), trip = ReminderSubject.event(days("2027-01-20", "2027-01-21"), title: "Trip")
        store.choose(day("2027-01-13"))
        reminders.all = [
            reminder(.event(), "2027-01-13T16:00:00Z", dayBefore), reminder(.event(), "2027-01-14T15:50:00Z", ReminderRule(10, .minutes, .before)),
            reminder(trip, "2027-01-20T09:00:00Z"), reminder(trip, "2027-01-21T09:00:00Z"), reminder(trip, "2027-01-22T09:00:00Z"),
            reminder(.event(), "2027-02-14T09:00:00Z", monthAfter),
        ]
        #expect(store.list(with: reminders.all) == ["2027-01-13 16:00 Dentist", "2027-01-22 09:00 Trip", "2027-02-14 09:00 Dentist"])
    }

    @Test func stoppedAndHiddenOnesDoNotShow() async {
        func subject(_ title: String, in home: MacCalendarInfo) -> ReminderSubject {
            ReminderSubject(macEvent(title, days("2027-01-10"), in: home), among: [], in: calendar())
        }
        let store = await setup.openStore()
        var stopped = reminder(subject("Stopped", in: .work), "2027-01-20T09:00:00Z")
        stopped.stoppedAt = at("2027-01-14T12:00:00Z")
        reminders.all = [
            stopped, reminder(subject("Review", in: .work), "2027-01-21T09:00:00Z"), reminder(subject("Swimming", in: .home), "2027-01-22T09:00:00Z"),
            reminder(.event(), "2027-01-23T09:00:00Z"), reminder(.aNote, "2027-01-24T09:00:00Z"),
        ]
        func shown() -> [String] { store.list(with: reminders.all).dropFirst().map { String($0.dropFirst(17)) } }
        #expect(shown() == ["Review", "Swimming", "Dentist", "Release checklist"])
        store.hide(true, .work)
        #expect(shown() == ["Swimming", "Dentist", "Release checklist"])
        store.hidesOwn = true
        #expect(shown() == ["Swimming", "Release checklist"] && store.marks(with: reminders.all).keys.sorted() == [day("2027-01-22"), day("2027-01-24")])
    }

    @Test func theMonthSaysHowManyThereAre() async {
        setup.mac.events = [macEvent("Review", days("2027-01-20"))]
        let store = await setup.openStore()
        reminders.all = [reminder(.aNote, "2027-01-20T09:00:00Z"), reminder(.pr(1), "2027-01-20T09:00:00Z"), reminder(.pr(1), "2027-01-21T09:00:00Z")]
        #expect(store.marks(with: reminders.all) == [
            day("2027-01-20"): DayMarks(calendars: [.work], hasOwn: false, count: 1, reminders: 2),
            day("2027-01-21"): DayMarks(calendars: [], hasOwn: false, count: 0, reminders: 1),
        ])
        let window = draw(MonthView(reminders: reminders).environment(store)), month = spoken(in: window), withDots = picture(of: window)
        #expect(month.contains("Wednesday 20 January, 1 event, 2 reminders") && month.contains("Thursday 21 January, 1 reminder"))
        store.showsReminders = false
        window.layoutIfNeeded()
        #expect(spoken(in: window).contains("Thursday 21 January") && picture(of: window) != withDots)
    }

    // MARK: The toggle

    @Test func theToggleIsRemembered() {
        let store = setup.makeStore()
        reminders.all = [reminder(.aNote, "2027-01-20T09:00:00Z")]
        #expect(store.showsReminders && store.list(with: reminders.all).count == 2 && store.marks(with: reminders.all).count == 1)
        store.showsReminders = false
        #expect(store.list(with: reminders.all) == ["2027-01-14"] && store.marks(with: reminders.all).isEmpty)
        #expect(!setup.makeStore().showsReminders && !store.hidesSomething)
    }

    /// The first version had none.
    @Test func withAFileFromBeforeTheyShow() {
        setup.storage.write(Data(#"{"hidden":[],"hidesOwn":true}"#.utf8), to: "calendar.json")
        let store = setup.makeStore()
        #expect(store.showsReminders && store.hidesOwn && setup.storage.setAside.isEmpty)
    }

    // MARK: The right side

    /// Far from what the window reads. The list and the month stay where they are.
    @Test func selectingAReminderShowsItsEvent() async {
        let dentist = macEvent("Dentist", moments("2026-01-20T10:00:00Z", "2026-01-20T10:45:00Z"), place: "Main Street 12")
        setup.mac.events = [dentist]
        let entry = reminder(ReminderSubject(dentist, among: [dentist], in: calendar()), "2027-01-20T09:00:00Z", yearAfter)
        reminders.all = [entry]
        let store = await setup.openStore(), window = draw(EventPage(others: OtherFeatures(reminders: reminders)).environment(store))
        store.selection = .reminder(entry.id)
        window.layoutIfNeeded()
        // Tug hasn't looked for it yet.
        #expect(Set(spoken(in: window)).isSuperset(of: ["Dentist", "Tuesday, 20 January 2026, 10:00 – 10:45", "12 months after"]))
        #expect(!spoken(in: window).contains("Main Street 12") && menuCount(in: window) == 0)

        let following = Task { await store.follow(reminders, center: NotificationCenter()) { _ = try? await Task.sleep(for: $0) } }
        await until { !store.followed.isEmpty }
        window.layoutIfNeeded()
        #expect(spoken(in: window).contains("Main Street 12") && menuCount(in: window) == 2)
        #expect(store.chosenDay == day("2027-01-14") && store.selection == .reminder(entry.id))

        // It is gone now. A reminder after it still comes.
        setup.mac.events = []
        store.refresh()
        await until { store.followed.isEmpty }
        window.layoutIfNeeded()
        #expect(Set(spoken(in: window)).isSuperset(of: ["Dentist", "Not in Calendar anymore", "12 months after"]) && menuCount(in: window) == 0)
        following.cancel()
        await following.value
    }

    @Test func selectingOneOfAnOwnEventShowsIt() {
        let store = setup.makeStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "Bring the old card.", time: days("2027-01-10"))
        store.save(dentist)
        store.leave()
        let entry = reminder(ReminderSubject(dentist), "2027-01-20T09:00:00Z")
        reminders.all = [entry]
        store.selection = .reminder(entry.id)
        let window = draw(EventPage(others: OtherFeatures(reminders: reminders)).environment(store))
        #expect(spoken(in: window).contains("Bring the old card.") && press("Edit…", in: window) && store.editing?.title == "Dentist")
    }

    /// With the arrow keys, opening each at once would open a window or a page at each step.
    @Test func selectingAnotherOneShowsWhatItIs() {
        let store = setup.makeStore(), entry = reminder(.aNote, "2027-01-14T09:00:00Z")
        var shown: [ReminderSubject] = []
        reminders.all = [entry]
        store.selection = .reminder(entry.id)
        let others = OtherFeatures(reminders: reminders, actions: FakeActions(), noteTitle: { _ in "Release 2.0" }, show: { shown.append($0) })
        let window = draw(EventPage(others: others).environment(store))
        #expect(Set(spoken(in: window)).isSuperset(of: ["Release 2.0", "Note", "was today at 09:00"]) && shown.isEmpty)
        #expect(press("Show", in: window) && shown == [.aNote])

        // Someone cleared the history.
        reminders.all = []
        window.layoutIfNeeded()
        #expect(spoken(in: window).contains("Nothing Selected"))
    }

    /// One of an event shows its event on the right already.
    @Test func aDoubleClickShowsWhatItIsAbout() throws {
        let store = setup.makeStore()
        reminders.all = [reminder(.aNote, "2027-01-14T15:00:00Z"), reminder(.event(), "2027-01-15T09:00:00Z"), reminder(.pr(1), "2027-01-16T09:00:00Z")]
        var shown: [ReminderSubject] = []
        let others = OtherFeatures(reminders: reminders, actions: FakeActions(), noteTitle: { _ in nil }, show: { shown.append($0) })
        let list = draw(DayList(others: others).environment(store), size: NSSize(width: 340, height: 420))
        let table = try #require(views(NSTableView.self, in: list.contentView).first)
        func click(twice: Bool) {
            for row in 0..<table.numberOfRows {
                let box = table.convert(table.rect(ofRow: row), to: nil)
                TestSupport.click(at: NSPoint(x: box.midX, y: box.midY), twice: twice, in: list)
            }
        }
        click(twice: false)
        #expect(shown.isEmpty)
        click(twice: true)
        #expect(shown == [.aNote, .pr(1)])
    }

    /// The person can still give it another one.
    @Test func itsEventStaysWhenTheReminderGoes() async {
        let store = setup.makeStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "Bring the old card.", time: days("2027-01-10"))
        store.save(dentist)
        store.leave()
        let entry = reminder(ReminderSubject(dentist), "2027-02-10T09:00:00Z", monthAfter)
        reminders.all = [entry]
        let window = draw(CalendarWindow(calendar: store, others: OtherFeatures(reminders: reminders)), size: NSSize(width: 1040, height: 720))
        store.selection = .reminder(entry.id)
        window.layoutIfNeeded()
        #expect(press("Delete the reminder 1 month after", in: window))
        await until { reminders.all.isEmpty }
        window.layoutIfNeeded()
        #expect(Set(spoken(in: window)).isSuperset(of: ["Bring the old card.", "Reminders"]) && store.chosenDay == day("2027-01-14"))
    }

    /// Such as after its event moved. The window may not have read its days.
    @Test func itsEventStaysWhenItComesAtAnotherTime() async {
        let dentist = macEvent("Dentist", moments("2026-01-20T10:00:00Z", "2026-01-20T10:45:00Z"))
        setup.mac.events = [dentist]
        let store = await setup.openStore(), subject = ReminderSubject(dentist, among: [dentist], in: calendar())
        let old = [reminder(subject, "2027-01-20T09:00:00Z", yearAfter), reminder(.aNote, "2027-01-20T09:00:00Z")]
        reminders.all = old
        let following = Task { await store.follow(reminders, center: NotificationCenter()) { _ = try? await Task.sleep(for: $0) } }
        await until { !store.followed.isEmpty }
        store.selection = .reminder(old[0].id)
        store.remindersChanged(from: old, to: old)
        #expect(store.selection == .reminder(old[0].id))
        store.remindersChanged(from: old, to: [reminder(subject, "2027-01-21T09:00:00Z", yearAfter), old[1]])
        #expect(store.selected?.title == "Dentist")
        await store.read()
        #expect(store.selected?.title == "Dentist" && store.chosenDay == day("2027-01-14"))

        // There is nothing to stay for one about something else.
        store.selection = .reminder(old[1].id)
        store.remindersChanged(from: old, to: [old[0]])
        #expect(store.page(of: .reminder(old[1].id), in: [old[0]]) == nil && store.selected == nil)
        following.cancel()
        await following.value
    }

    // MARK: Right-clicks

    @Test func eachRowHasItsCommands() async {
        setup.mac.events = [macEvent("Review", moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))]
        let store = await setup.openStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-10"))
        store.save(dentist)
        store.leave()
        reminders.all = [
            reminder(.aNote, "2027-01-20T09:00:00Z"), reminder(ReminderSubject(dentist), "2027-02-10T09:00:00Z", monthAfter),
            // Nobody knows whether its event is still there.
            reminder(.macEvent(), "2027-02-14T09:00:00Z", monthAfter),
        ]
        var shown: [ReminderSubject] = []
        let others = OtherFeatures(reminders: reminders, actions: FakeActions(), noteTitle: { _ in nil }, show: { shown.append($0) })
        let menus = rowMenus(in: draw(DayList(others: others).environment(store), size: NSSize(width: 340, height: 900)))
        #expect(menus.map { $0.items.map(\.title) } == [["Remind Me", "Run Action"], ["Show"], ["Remind Me", "Run Action", "", "Edit…", "Delete…"]])
        guard menus.count == 3 else { return }
        #expect(menus[1].choose("Show") && shown == [.aNote])
        #expect(menus[2].choose("Edit…") && store.editing?.title == "Dentist")
        #expect(menus[0].choose("Remind Me", "1 Month After"))
        await until { reminders.all.count == 4 }
        #expect(reminders.all.last?.subject.name == "Review" && reminders.all.last?.rule == monthAfter)
    }
}
