import Foundation
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

@Suite struct EventDraftTests {
    private func draft(_ time: EventTime, title: String = "Dentist") -> EventDraft {
        EventDraft(OwnEvent(id: UUID(), title: title, notes: "", time: time), now: at("2027-01-14T14:20:00Z"), in: calendar())
    }

    @Test(arguments: [
        ("2027-01-14", "2027-01-14T14:20:00Z", moments("2027-01-14T15:00:00Z", "2027-01-14T16:00:00Z")),
        // The next full hour is on another day.
        ("2027-01-14", "2027-01-14T23:20:00Z", moments("2027-01-14T23:00:00Z", "2027-01-15T00:00:00Z")),
        ("2027-01-20", "2027-01-14T14:20:00Z", moments("2027-01-20T10:00:00Z", "2027-01-20T11:00:00Z")),
        // In summer, Lisbon is an hour ahead of UTC.
        ("2027-06-20", "2027-01-14T14:20:00Z", moments("2027-06-20T09:00:00Z", "2027-06-20T10:00:00Z")),
    ])
    func aNewEventStartsAtTheNextHour(chosen: String, now: String, time: EventTime) {
        let draft = EventDraft(on: day(chosen), now: at(now), in: calendar())
        #expect(draft.isNew && !draft.isAllDay && draft.title.isEmpty && draft.notes.isEmpty && draft.event.time == time)
    }

    @Test func theEndMovesAlong() {
        var timed = draft(moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))
        timed.start = at("2027-01-14T18:00:00Z")
        #expect(timed.event.time == moments("2027-01-14T18:00:00Z", "2027-01-14T18:30:00Z"))

        // A field for a day can give any time of it. On 28 March, the clocks change.
        var whole = draft(days("2027-01-14", "2027-01-15"))
        whole.start = at("2027-03-27T23:30:00Z")
        #expect(whole.event.time == days("2027-03-27", "2027-03-28"))
        whole.start = at("2027-03-28T00:00:00Z")
        #expect(whole.event.time == days("2027-03-28", "2027-03-29"))
    }

    /// The person can be in the middle of typing. So what was typed stays, also when the start comes after it.
    @Test func anEndBeforeTheStartStaysAndIsAProblem() {
        var timed = draft(moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))
        timed.end = at("2027-01-02T11:00:00Z")
        #expect(timed.end == at("2027-01-02T11:00:00Z") && timed.problem == "The end is before the start.")
        timed.start = at("2027-01-02T10:00:00Z")
        #expect(timed.problem == nil && timed.event.time == moments("2027-01-02T10:00:00Z", "2027-01-02T11:00:00Z"))
        timed.end = timed.start
        #expect(timed.problem == nil)

        var whole = draft(days("2027-01-14", "2027-01-15"))
        whole.end = at("2027-01-12T12:00:00Z")
        #expect(Day(whole.end, in: calendar()) == day("2027-01-12") && whole.problem == "The end is before the start.")
        whole.start = at("2027-01-12T12:00:00Z")
        #expect(whole.problem == nil && whole.event.time == days("2027-01-12"))
    }

    /// macOS takes "28" for the year 28. And Tug can't read a day of the year 10000 again.
    @Test(arguments: [("0028", false), ("0999", false), ("1000", true), ("9999", true)]) func aYearHasFourDigits(year: String, isFine: Bool) {
        var whole = draft(days("2027-01-14"))
        whole.start = at("\(year)-01-14T12:00:00Z")
        #expect(whole.problem == (isFine ? nil : "The year needs four digits."))

        var timed = draft(moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))
        timed.end = at("\(year)-01-14T12:00:00Z")
        #expect(timed.problem == (isFine ? (year < "2027" ? "The end is before the start." : nil) : "The year needs four digits."))
    }

    @Test func theEndCanGetToTheYear10000() {
        var newYear = draft(days("2027-12-31", "2028-01-01"))
        newYear.start = at("9999-12-31T12:00:00Z")
        #expect(newYear.problem == "The year needs four digits.")
    }

    @Test func allDayAndBack() {
        let night = moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z"), evening = moments("2027-01-14T23:00:00Z", "2027-01-15T00:00:00Z")
        for (time, wholeDays) in [(night, days("2027-01-14", "2027-01-15")), (evening, days("2027-01-14"))] {
            var draft = draft(time)
            draft.isAllDay = true
            #expect(draft.event.time == wholeDays && Day(draft.end, in: calendar()) == wholeDays.days(in: calendar()).upperBound)
            draft.isAllDay = false
            #expect(draft.event.time == time)
        }
    }

    /// The days that the person chose meanwhile stay.
    @Test func allDayAndBackOnOtherDays() {
        var night = draft(moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z"))
        night.isAllDay = true
        night.start = at("2027-01-20T12:00:00Z")
        night.end = at("2027-01-22T12:00:00Z")
        night.isAllDay = false
        #expect(night.event.time == moments("2027-01-20T22:00:00Z", "2027-01-22T02:00:00Z"))

        night.isAllDay = true
        night.end = night.start
        night.isAllDay = false
        #expect(night.event.time == moments("2027-01-20T22:00:00Z", "2027-01-20T22:00:00Z"))
    }

    /// It never had any.
    @Test func aWholeDayGetsTimes() {
        var whole = draft(days("2027-01-14", "2027-01-15"))
        #expect(whole.isAllDay && !whole.isNew)
        whole.isAllDay = false
        #expect(whole.event.time == moments("2027-01-14T10:00:00Z", "2027-01-15T11:00:00Z"))
    }

    @Test(arguments: [("", "New Event"), (" \n", "New Event"), (" Dentist ", "Dentist")]) func withoutATitleItIsNewEvent(typed: String, title: String) {
        #expect(draft(days("2027-01-14"), title: typed).event.title == title)
    }

    // MARK: Reminders

    /// What the sheet says about them on 14 January at 14:20.
    private func reminders(_ draft: EventDraft, _ saved: [Reminder] = []) -> [String] {
        draft.reminders(saved, now: at("2027-01-14T14:20:00Z")).map { "\($0.title): \($0.isOver ? "over" : $0.date.formatted(.iso8601))" }
    }

    private func reminder(of draft: EventDraft, _ rule: ReminderRule, _ due: String, isOffRule: Bool = false) -> Reminder {
        Reminder(subject: ReminderSubject(draft.event), dueAt: at(due), rule: rule, isOffRule: isOffRule)
    }

    /// The person adds them.
    @Test func aNewEventHasNoReminders() {
        let new = EventDraft(on: day("2027-01-20"), now: at("2027-01-14T14:20:00Z"), in: calendar())
        #expect(new.rules.isEmpty && new.gone.isEmpty && reminders(new).isEmpty)
    }

    /// Before the person saves. One that went off can come again.
    @Test func theSheetSaysWhenEachComes() {
        var draft = draft(moments("2027-01-08T16:00:00Z", "2027-01-08T16:30:00Z"))
        let old = reminder(of: draft, ReminderRule(1, .days, .before), "2027-01-07T16:00:00Z")
        draft.add(ReminderRule(1, .months, .after))
        #expect(reminders(draft, [old]) == ["1 day before: over", "1 month after: 2027-02-08T09:00:00Z"])
        draft.start = at("2027-01-09T16:00:00Z")
        #expect(reminders(draft, [old]) == ["1 day before: over", "1 month after: 2027-02-09T09:00:00Z"])
        draft.start = at("2027-01-20T16:00:00Z")
        #expect(reminders(draft, [old]) == ["1 day before: 2027-01-19T16:00:00Z", "1 month after: 2027-02-20T09:00:00Z"])
        draft.isAllDay = true
        #expect(reminders(draft, [old]) == ["1 day before: 2027-01-19T09:00:00Z", "1 month after: 2027-02-20T09:00:00Z"])
        draft.add(ReminderRule(2, .days, .before))
        #expect(reminders(draft, [old]).first == "2 days before: 2027-01-18T09:00:00Z")
    }

    /// It keeps its new time until the event moves.
    @Test func onePutOffSaysWhenItComes() {
        var draft = draft(moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))
        let putOff = reminder(of: draft, ReminderRule(10, .minutes, .before), "2027-01-14T16:55:00Z", isOffRule: true)
        draft.title = "Dentist in Porto"
        #expect(reminders(draft, [putOff]) == ["10 minutes before: 2027-01-14T16:55:00Z"])
        draft.start = at("2027-01-14T18:00:00Z")
        #expect(reminders(draft, [putOff]) == ["10 minutes before: 2027-01-14T17:50:00Z"])
    }

    /// Each kind, and only those of this event are there.
    @Test func eachCanBeDeleted() throws {
        var draft = draft(moments("2027-01-20T16:00:00Z", "2027-01-20T16:30:00Z"))
        let old = reminder(of: draft, ReminderRule(1, .days, .before), "2027-01-19T16:00:00Z")
        let other = Reminder(subject: ReminderSubject(note: UUID(), title: "Release"), dueAt: at("2027-01-19T09:00:00Z"))
        draft.add(ReminderRule(1, .hours, .before))
        draft.addCustom()
        // Those with fields say themselves when they come.
        #expect(reminders(draft, [old, other]) == ["1 day before: 2027-01-19T16:00:00Z", "1 hour before: 2027-01-20T15:00:00Z"])
        for row in draft.reminders([old, other], now: at("2027-01-14T14:20:00Z")) { draft.delete(row.id) }
        #expect(reminders(draft, [old, other]).isEmpty && draft.gone == [old.id] && draft.rules == [ReminderRule(2, .days, .before)])
        draft.delete(.new(try #require(draft.added.first).id))
        #expect(draft.rules.isEmpty && draft.added.isEmpty)
    }

    @Test func aRuleOfTheirOwnNeedsANumber() {
        var draft = draft(days("2027-01-20"))
        draft.addCustom()
        #expect(draft.problem == nil)
        draft.added[0].rule.amount = "1000"
        #expect(draft.rules.isEmpty && draft.problem == "A reminder needs a number from 0 to 999.")
        draft.end = at("2027-01-19T12:00:00Z")
        #expect(draft.problem == "The end is before the start.")
    }
}
