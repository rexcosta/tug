import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

private let dayBefore = ReminderRule(1, .days, .before), tenMinutes = ReminderRule(10, .minutes, .before), monthAfter = ReminderRule(1, .months, .after)

/// Reminders of events in the Calendar window. It is 14 January 2027, 14:20 in Lisbon.
@MainActor @Suite(.timeLimit(.minutes(2))) struct EventReminderTests {
    private let setup = CalendarSetup(), reminders = FakeReminders()
    /// Today from 16:00 to 16:30.
    private let dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))

    private func reminder(_ rule: ReminderRule, _ due: String, isRead: Bool = false) -> Reminder {
        Reminder(subject: ReminderSubject(dentist), dueAt: at(due), isRead: isRead, rule: rule)
    }

    // MARK: Saving and deleting

    @Test func savingTellsTheReminders() async throws {
        let store = setup.makeStore()
        var draft = EventDraft(dentist, now: setup.now, in: calendar())
        draft.add(tenMinutes)
        draft.add(monthAfter)
        await store.save(draft, telling: reminders)
        #expect(store.selected?.title == "Dentist" && store.list == ["2027-01-14 Dentist"])
        #expect(reminders.saves == [.init(event: ReminderSubject(event: .init(own: dentist.id, time: dentist.time), title: "Dentist"), rules: [tenMinutes, monthAfter])])

        draft = EventDraft(try #require(store.selected.flatMap(store.own)), now: setup.now, in: calendar())
        (draft.title, draft.start) = ("Dentist in Porto", at("2027-01-20T16:00:00Z"))
        draft.delete(.saved("event:1@2"))
        draft.add(dayBefore)
        await store.save(draft, telling: reminders)
        let moved = ReminderSubject(event: .init(own: dentist.id, time: moments("2027-01-20T16:00:00Z", "2027-01-20T16:30:00Z")), title: "Dentist in Porto")
        #expect(reminders.saves.last == .init(event: moved, rules: [dayBefore], gone: ["event:1@2"]))
    }

    /// An event of last week. The sheet has said so.
    @Test func whatIsOverIsNotSet() async {
        let store = setup.makeStore(), lastWeek = moments("2027-01-07T16:00:00Z", "2027-01-07T16:30:00Z")
        var draft = EventDraft(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: lastWeek), now: setup.now, in: calendar())
        draft.add(dayBefore)
        draft.add(monthAfter)
        await store.save(draft, telling: reminders)
        #expect(reminders.saves.map(\.rules) == [[monthAfter]] && store.list == ["2027-01-07 Dentist"])
    }

    /// The sheet may not have said so. The reminders do, as for each that is chosen too late.
    @Test(arguments: [true, false]) func whatPassesWhileTheSheetIsOpenIsNotLeftOut(isNew: Bool) async throws {
        let store = setup.makeStore()
        store.save(dentist)
        if isNew { store.newEvent() } else { store.edit(dentist) }
        var draft = try #require(store.editing)
        // At 14:20, so this one is over from the beginning.
        draft.add(ReminderRule(isNew ? 40 : 100, .minutes, .before))
        draft.add(tenMinutes)
        #expect(store.reminders(of: draft, in: reminders).map(\.isOver) == [true, false])
        (setup.now, reminders.now) = (at("2027-01-14T15:50:20Z"), at("2027-01-14T15:50:20Z"))
        #expect(store.reminders(of: draft, in: reminders).map(\.isOver) == [true, true])
        await store.save(draft, telling: reminders)
        #expect(reminders.saves.map(\.rules) == [[tenMinutes]] && reminders.saves.map(\.openedAt) == [at("2027-01-14T14:20:00Z")])
    }

    @Test func deletingSaysHowManyGo() async {
        let store = setup.makeStore(), note = Reminder(subject: ReminderSubject(note: UUID(), title: "Release"), dueAt: at("2027-01-20T09:00:00Z"))
        store.save(dentist)
        reminders.all = [note]
        #expect(whatGoes(with: dentist, reminders) == nil)
        reminders.all += [reminder(monthAfter, "2027-02-14T09:00:00Z")]
        #expect(whatGoes(with: dentist, reminders) == "Its reminder goes too.")
        reminders.all += [reminder(dayBefore, "2027-01-13T16:00:00Z", isRead: true)]
        #expect(whatGoes(with: dentist, reminders) == "Its 2 reminders go too.")
        await store.delete(dentist, telling: reminders)
        #expect(store.list == ["2027-01-14"] && reminders.all == [note])
    }

    // MARK: The right side

    private func page(_ store: CalendarStore) -> NSWindow { draw(EventPage(others: OtherFeatures(reminders: reminders)).environment(store)) }

    @Test func theRightSideListsThem() async {
        let store = setup.makeStore()
        store.save(dentist)
        reminders.all = [
            reminder(dayBefore, "2027-01-13T16:00:00Z", isRead: true), reminder(ReminderRule(7, .hours, .before), "2027-01-14T09:00:00Z"),
            reminder(tenMinutes, "2027-01-14T15:50:00Z"), reminder(monthAfter, "2027-02-14T09:00:00Z"),
            Reminder(subject: ReminderSubject(note: UUID(), title: "Release"), dueAt: at("2027-01-20T09:00:00Z")),
        ]
        let window = page(store), texts = spoken(in: window)
        #expect(texts.drop { $0 != "Reminders" }.dropFirst().filter { !$0.hasPrefix("Delete") }.prefix(8) == [
            "1 day before", "was 13 January at 16:00", "7 hours before", "was today at 09:00",
            "10 minutes before", "Today at 15:50", "1 month after", "14 February at 09:00",
        ])
        #expect(texts.count { $0.hasPrefix("Delete the reminder ") } == 4 && menuCount(in: window) == 2)

        #expect(press("Delete the reminder 7 hours before", in: window))
        await until { reminders.all.count == 4 }
        window.layoutIfNeeded()
        #expect(!spoken(in: window).contains("7 hours before") && spoken(in: window).contains("1 day before"))
    }

    /// When Tug can't find the event, nobody could say what becomes of a new one.
    @Test func aGoneEventKeepsThose() async {
        let gone = macEvent("Review", moments("2027-01-20T10:00:00Z", "2027-01-20T11:00:00Z")), store = await setup.openStore()
        let subject = ReminderSubject(gone, among: [gone], in: calendar())
        store.show(subject)
        await store.read()
        #expect(!spoken(in: page(store)).contains("Reminders"))
        reminders.all = [Reminder(subject: subject, dueAt: at("2027-01-20T09:50:00Z"), rule: tenMinutes, stoppedAt: at("2027-01-14T12:00:00Z"))]
        let window = page(store), texts = spoken(in: window)
        #expect(texts.contains("10 minutes before") && texts.count { $0 == "Not in Calendar anymore" } == 2 && menuCount(in: window) == 0)
        #expect(press("Delete the reminder 10 minutes before", in: window))
    }

    // MARK: Events of the Calendar app

    /// A day of a series that was moved. Its planned start finds it again.
    @Test func anEventOfCalendarGetsAReminder() async throws {
        let standup = standup(moments("2027-01-14T16:00:00Z", "2027-01-14T16:15:00Z"), planned: "2027-01-13T09:30:00Z")
        let next = self.standup(moments("2027-01-15T09:30:00Z", "2027-01-15T09:45:00Z"), planned: "2027-01-15T09:30:00Z")
        setup.mac.events = [standup, next]
        reminders.all = [Reminder(subject: ReminderSubject(next, among: [standup, next], in: calendar()), dueAt: at("2027-01-15T09:20:00Z"), rule: tenMinutes)]
        let store = setup.makeStore(), window = draw(CalendarWindow(calendar: store, others: OtherFeatures(reminders: reminders)), size: NSSize(width: 1040, height: 720))
        let following = Task { await store.follow(reminders, center: NotificationCenter()) { _ = try? await Task.sleep(for: $0) } }
        await until { !store.isWaiting && reminders.fates.count == 1 }
        store.selection = .event(standup.eventID, on: day("2027-01-14"))

        let subject = store.subject(of: try #require(store.selected)), mac = ReminderSubject.Event.Mac(
            id: "standup-1", planned: .moment(at("2027-01-13T09:30:00Z")), repeats: true,
            calendar: .init(id: "work-1", name: "Work", account: "Example Mail"), isOnlyOfDay: true, isOnlyOfWeek: false
        )
        #expect(subject == ReminderSubject(event: .init(mac: mac, time: standup.time), title: "Team standup"))
        #expect(press("1 Month After", in: draw(VStack { EventReminderTimes(reminders: reminders, event: subject) })))
        // Tug follows it from now on.
        await until { store.followed[subject.id] == standup }
        #expect(store.followed.count == 2 && store.followed[subject.id] == standup)
        #expect(reminders.all.last?.subject == subject && reminders.all.map(\.rule) == [tenMinutes, monthAfter])

        // Also when the window has gone on to other days.
        store.move(months: 8)
        await until { !store.isWaiting }
        #expect(store.subject(of: try #require(store.selected)).id == subject.id)
        following.cancel()
        await following.value
        withExtendedLifetime(window) {}
    }

    /// Each row asks for it, and there can be thousands of events. So it is the same ID, but found without a look at the others.
    @Test func aRowNeedsOnlyItsOwnEvent() async {
        let holiday = macEvent("Holiday", days("2027-01-14", "2027-01-16"), planned: "2027-01-13T00:00:00Z", repeats: true)
        let moved = standup(moments("2027-01-14T16:00:00Z", "2027-01-14T16:15:00Z"), planned: "2027-01-13T09:30:00Z"), review = macEvent("Review")
        setup.mac.events = [holiday, moved, review]
        let store = await setup.openStore(), gone = ReminderSubject(macEvent("Gone", repeats: true), among: [], in: calendar())
        store.save(dentist)
        let events = [holiday, moved, review].map(CalendarEvent.init) + [CalendarEvent(dentist), CalendarEvent(gone, in: calendar())].compactMap(\.self)
        #expect(events.map(store.subjectID) == events.map { store.subject(of: $0).id } && Set(events.map(store.subjectID)).count == 5)

        await confirmation("It looked at what was read", expectedCount: 0) { looked in
            withObservationTracking { _ = events.map(store.subjectID) } onChange: { looked() }
            await store.read()
        }
    }

    private func standup(_ time: EventTime, planned: String) -> MacEvent {
        macEvent("Team standup", time, id: "standup-1", planned: planned, repeats: true)
    }

    @Test func aRowHasTheAlarmClock() async {
        let review = macEvent("Review", moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))
        setup.mac.events = [review]
        let store = await setup.openStore()
        store.save(dentist)
        let list = draw(DayList(others: OtherFeatures(reminders: reminders)).environment(store))
        #expect(spoken(in: list).contains("16:00, Dentist, until 16:30, Only in Tug") && spoken(in: list).contains("10:00, Review, until 11:00, Work"))

        reminders.all = [
            reminder(tenMinutes, "2027-01-14T15:50:00Z"),
            Reminder(subject: store.subject(of: CalendarEvent(review)), dueAt: at("2027-02-14T09:00:00Z"), rule: monthAfter),
        ]
        list.layoutIfNeeded()
        let rows = spoken(in: list)
        #expect(rows.contains("16:00, Dentist, Reminder: \(reminderTime(at("2027-01-14T15:50:00Z"))), until 16:30, Only in Tug"))
        #expect(rows.contains("10:00, Review, Reminder: \(reminderTime(at("2027-02-14T09:00:00Z"))), until 11:00, Work"))
    }

    // MARK: The sheet

    private func sheet(_ draft: EventDraft, _ store: CalendarStore) -> NSWindow { draw(EventSheet(draft: draft, reminders: reminders).environment(store)) }

    @Test func theSheetHasThoseOfTheEvent() async {
        let store = setup.makeStore(), over = reminder(dayBefore, "2027-01-13T16:00:00Z", isRead: true), next = reminder(tenMinutes, "2027-01-14T15:50:00Z")
        store.save(dentist)
        reminders.all = [over, next]
        let sheet = sheet(EventDraft(dentist, now: setup.now, in: calendar()), store), texts = spoken(in: sheet)
        #expect(texts.drop { $0 != "1 day before" }.filter { !$0.hasPrefix("Delete") }.prefix(4) == ["1 day before", "already over", "10 minutes before", "Today at 15:50"])

        // Nothing is deleted before the person saves.
        #expect(press("Delete the reminder 10 minutes before", in: sheet))
        sheet.layoutIfNeeded()
        #expect(!spoken(in: sheet).contains("10 minutes before") && reminders.all == [over, next])
        #expect(press("Save", in: sheet))
        await until { !reminders.saves.isEmpty }
        #expect(reminders.saves == [.init(event: ReminderSubject(dentist), gone: [next.id])])
    }

    /// What is over can't be chosen, and what is there already neither. Custom… adds fields.
    @Test func theSheetOffersTheRest() {
        let store = setup.makeStore()
        var draft = EventDraft(dentist, now: setup.now, in: calendar())
        reminders.all = [reminder(tenMinutes, "2027-01-14T15:50:00Z")]
        let menu = draw(VStack { DraftReminderTimes(draft: Binding(get: { draft }, set: { draft = $0 }), reminders: reminders).environment(store) })
        #expect(!press("1 Day Before", in: menu) && !press("10 Minutes Before", in: menu) && draft.rules.isEmpty)
        #expect(press("1 Hour Before", in: menu) && press("1 Month After", in: menu) && draft.rules == [ReminderRule(1, .hours, .before), monthAfter])
        #expect(press("Custom…", in: menu) && draft.rules.last == ReminderRule(2, .days, .before))
    }

    /// Return creates the event with what is in the fields.
    @Test func aRuleOfTheirOwnIsInTheSheet() async throws {
        let store = setup.makeStore()
        store.choose(day("2027-01-30"))
        store.newEvent()
        var draft = try #require(store.editing)
        draft.addCustom()
        let sheet = sheet(draft, store)
        #expect(spoken(in: sheet).contains("28 January at 10:00"))
        let amount = try #require(views(NSTextField.self, in: sheet.contentView).first { $0.isEditable && $0.stringValue == "2" })
        #expect(sheet.makeFirstResponder(amount))
        let editor = try #require(sheet.firstResponder as? NSTextView)
        editor.insertText("", replacementRange: NSRange(location: 0, length: 1))
        sheet.layoutIfNeeded()
        #expect(spoken(in: sheet).contains("A reminder needs a number from 0 to 999.") && !press("Create", in: sheet))
        editor.insertText("5", replacementRange: NSRange(location: 0, length: 0))
        sheet.layoutIfNeeded()
        #expect(press("Create", in: sheet))
        await until { !reminders.saves.isEmpty }
        #expect(reminders.saves.map(\.rules) == [[ReminderRule(5, .days, .before)]] && store.list == ["2027-01-30 New Event"])
    }

    /// With many, the sheet would be higher than the screen.
    @Test func manyFitInTheSheet() throws {
        let store = setup.makeStore()
        reminders.all = (1...40).map { Reminder(subject: ReminderSubject(dentist), dueAt: at("2027-01-14T16:00:00Z") - Double($0) * 60, rule: ReminderRule($0, .minutes, .before)) }
        let sheet = sheet(EventDraft(dentist, now: setup.now, in: calendar()), store)
        #expect(try #require(sheet.contentView).fittingSize.height < 560)
    }
}
