import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

@Suite struct EventDraftTests {
    private func draft(_ time: EventTime, title: String = "Dentist") -> EventDraft {
        EventDraft(OwnEvent(id: UUID(), title: title, notes: "", time: time), in: calendar())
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

    @Test func theEndIsNeverBeforeTheStart() {
        var timed = draft(moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))
        timed.end = at("2027-01-14T15:00:00Z")
        #expect(timed.event.time == moments("2027-01-14T16:00:00Z", "2027-01-14T16:00:00Z"))

        var whole = draft(days("2027-01-14", "2027-01-15"))
        whole.end = at("2027-01-13T12:00:00Z")
        #expect(whole.event.time == days("2027-01-14"))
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
}
