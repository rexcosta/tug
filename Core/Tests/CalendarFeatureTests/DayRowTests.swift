import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

@Suite struct DayRowTests {
    /// From 13 January, as in the list of the window.
    private func rows(_ events: CalendarEvent..., from first: String = "2027-01-13", count: Int = 60) -> [DayRows] {
        dayRows(of: events, from: day(first), count: count, in: calendar())
    }

    private func titles(_ rows: [DayRows]) -> [String] { rows.flatMap { $0.rows.map(\.event.title) } }

    @Test func anEventOverMidnightIsOnBothDays() {
        let party = event("Party", moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z"))
        #expect(rows(party, from: "2027-01-14") == [
            DayRows(day: day("2027-01-14"), rows: [DayRow(event: party, start: at("2027-01-14T22:00:00Z"), end: nil, isAllDay: false)]),
            DayRows(day: day("2027-01-15"), rows: [DayRow(event: party, start: nil, end: at("2027-01-15T02:00:00Z"), isAllDay: false)]),
        ])
    }

    @Test func oneThatEndsAtMidnightIsOnItsDayOnly() {
        let (start, end) = (at("2027-01-14T22:00:00Z"), at("2027-01-15T00:00:00Z"))
        let film = event("Film", .moments(start, to: end))
        #expect(rows(film, from: "2027-01-14") == [
            DayRows(day: day("2027-01-14"), rows: [DayRow(event: film, start: start, end: end, isAllDay: false)]),
        ])
    }

    @Test func aDayInTheMiddleIsAllDay() {
        let trip = event("Trip", moments("2027-01-13T15:00:00Z", "2027-01-15T11:00:00Z")), all = rows(trip)
        #expect(all.map(\.day) == [day("2027-01-13"), day("2027-01-14"), day("2027-01-15")])
        #expect(all[1].rows == [DayRow(event: trip, start: nil, end: nil, isAllDay: true)])
        #expect(all.map(\.rows[0].isAllDay) == [false, true, false])
    }

    @Test(arguments: ["2027-01-14T00:00:00Z", "2027-01-14T10:00:00Z"])
    func oneWithoutALengthShows(time: String) {
        let call = event("Call", moments(time, time))
        #expect(rows(call, from: "2027-01-14") == [
            DayRows(day: day("2027-01-14"), rows: [DayRow(event: call, start: at(time), end: at(time), isAllDay: false)]),
        ])
    }

    /// One that began on the day before has no time either, so it comes before those with one.
    @Test func wholeDaysComeFirst() {
        let list = rows(
            event("Standup", moments("2027-01-14T09:30:00Z", "2027-01-14T09:45:00Z")), event("Zoo", moments("2027-01-14T08:00:00Z", "2027-01-14T09:00:00Z")),
            event("Call", moments("2027-01-14T09:30:00Z", "2027-01-14T10:00:00Z")), event("Night train", moments("2027-01-13T23:00:00Z", "2027-01-14T07:00:00Z")),
            event("Trip", days("2027-01-14")), event("Holiday", days("2027-01-12", "2027-01-14")), from: "2027-01-14"
        )
        #expect(titles(list) == ["Holiday", "Trip", "Night train", "Zoo", "Call", "Standup"])
    }

    @Test func onlyTheFirstDayShowsWithoutEvents() {
        let list = rows(event("Dentist", days("2027-01-20")), from: "2027-01-14")
        #expect(list.map(\.day) == [day("2027-01-14"), day("2027-01-20")] && list.map(\.rows.count) == [0, 1])
    }

    /// The clocks change on 28 March: this one is from 0:30 to 23:30.
    @Test func aDayWith23HoursIsOneDay() {
        let list = rows(event("Fair", moments("2027-03-28T00:30:00Z", "2027-03-28T22:30:00Z")), from: "2027-03-27", count: 3)
        #expect(list.map(\.day) == [day("2027-03-27"), day("2027-03-28")] && list.map(\.rows.count) == [0, 1])
    }

    /// The first and the last day of the list count, and no others.
    @Test func aLongEventIsOnlyWhereTheListIs() {
        let list = rows(event("Parental leave", days("2026-11-01", "2027-06-30")), from: "2027-01-14", count: 3)
        #expect(list.map(\.day) == [day("2027-01-14"), day("2027-01-15"), day("2027-01-16")] && list.allSatisfy { $0.rows.count == 1 })
        #expect(titles(rows(event("Before", days("2027-01-13")), event("After", days("2027-01-17")), from: "2027-01-14", count: 3)).isEmpty)
    }
}
