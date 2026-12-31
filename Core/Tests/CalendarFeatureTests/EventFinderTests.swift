import Foundation
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

/// An hour of a weekly lunch. Without a planned start, it is where the series has it.
private func lunch(
    _ start: String, id: String = "A", planned: String? = nil, title: String = "Team lunch", in calendar: MacCalendarInfo = .work, repeats: Bool = true
) -> MacEvent {
    macEvent(title, .moments(at(start), to: at(start).addingTimeInterval(3600)), in: calendar, id: id, planned: planned, repeats: repeats)
}

/// What the Calendar app does here, it did in the same way on a real Mac: a day that moves alone keeps its planned start, and mostly gets a new ID.
/// "All future events" gets a new ID, and new planned starts.
@Suite struct EventFinderTests {
    /// On Wednesdays at 9:00, from 6 January 2027 on.
    private let series = ["01-06", "01-13", "01-20", "01-27", "02-03"].map { lunch("2027-\($0)T09:00:00Z") }
    /// 6 January moved to the 7th.
    private var one: [MacEvent] { [lunch("2027-01-07T09:00:00Z", id: "B", planned: "2027-01-06T09:00:00Z")] + series[1...] }
    /// Then the 13th and all after it moved to 10:00.
    private var later: [MacEvent] { one[..<1] + ["01-13", "01-20", "01-27", "02-03"].map { lunch("2027-\($0)T10:00:00Z", id: "C") } }
    /// Then the 20th and all after it moved to Thursday.
    private var thursdays: [MacEvent] { later[..<2] + ["01-21", "01-28", "02-04"].map { lunch("2027-\($0)T10:00:00Z", id: "D") } }

    /// What becomes of a reminder of this event, when the Calendar app had all of `before` and now has all of `after`. All of them are still to come.
    private func fate(
        of event: MacEvent, _ before: [MacEvent], _ after: [MacEvent], at time: String = "2027-01-01T12:00:00Z",
        calendars: [MacCalendarInfo] = [.work, .home], zone: String = "Europe/Lisbon"
    ) -> EventFate {
        let known = ReminderSubject(event, among: before, in: calendar())
        return MacReading(calendars: calendars, events: after).look(for: known, at: at(time), in: calendar(in: zone)).fate
    }

    private func found(_ event: MacEvent, _ all: [MacEvent], zone: String = "Europe/Lisbon") -> EventFate {
        .found(ReminderSubject(event, among: all, in: calendar(in: zone)))
    }

    // MARK: What a reminder keeps

    @Test func aReminderKnowsItsEvent() {
        let known = ReminderSubject(series[1], among: series, in: calendar()), work = ReminderSubject.Event.Mac.Home(id: "work-1", name: "Work", account: "Example Mail")
        #expect(known.title == "Team lunch" && known.event?.time == series[1].time && known.id == "event:A 2027-01-13T09:00:00Z")
        #expect(known.event?.mac == .init(
            id: "A", planned: .moment(at("2027-01-13T09:00:00Z")), repeats: true, calendar: work, isOnlyOfDay: true, isOnlyOfWeek: true
        ))
        // The day that moved keeps the start that the series gave it.
        #expect(ReminderSubject(one[0], among: one, in: calendar()).event?.mac?.planned == .moment(at("2027-01-06T09:00:00Z")))
        let whole = macEvent("Holiday", days("2027-01-13", "2027-01-14"), repeats: true)
        #expect(ReminderSubject(whole, among: [whole], in: calendar()).event?.mac?.planned == .day(day("2027-01-13")))
        #expect(ReminderSubject(macEvent(" ", id: "E"), among: [], in: calendar()).title == "New Event")
    }

    /// Whether another one could be mistaken for it later on.
    @Test func aReminderKnowsWhetherItsEventIsTheOnlyOne() {
        let wednesday = lunch("2027-01-13T09:00:00Z")
        func isOnly(_ other: MacEvent, firstWeekday: Int = 2) -> [Bool] {
            let event = ReminderSubject(wednesday, among: [other, wednesday, wednesday], in: calendar(firstWeekday: firstWeekday)).event
            return [event?.mac?.isOnlyOfDay == true, event?.mac?.isOnlyOfWeek == true]
        }
        #expect(isOnly(lunch("2027-01-13T19:00:00Z", id: "X")) == [false, false])
        #expect(isOnly(lunch("2027-01-15T09:00:00Z", title: "Another title")) == [true, false])
        #expect(isOnly(lunch("2027-01-13T19:00:00Z", id: "X", title: "Another title")) == [true, true])
        #expect(isOnly(lunch("2027-01-13T09:00:00Z", in: .home)) == [true, true])
        // 17 January is a Sunday: here the last day of the week, and in some countries the first one of the next.
        #expect(isOnly(lunch("2027-01-17T09:00:00Z")) == [true, false] && isOnly(lunch("2027-01-17T09:00:00Z"), firstWeekday: 1) == [true, true])
        #expect(isOnly(lunch("2027-01-18T09:00:00Z")) == [true, true])
    }

    // MARK: A series that changes

    @Test func oneDayMoves() {
        #expect(fate(of: series[0], series, one) == found(one[0], one))
        // To another week, next to the one that is there.
        let far = [lunch("2027-01-18T15:00:00Z", id: "B", planned: "2027-01-06T09:00:00Z")] + series[1...]
        #expect(fate(of: series[0], series, far) == found(far[0], far) && fate(of: series[1], series, far) == found(series[1], far))
        #expect(fate(of: series[2], series, far) == found(series[2], far))
    }

    @Test func allFromOneDayOnMove() {
        #expect(fate(of: one[2], one, later) == found(later[2], later))
        #expect(fate(of: later[2], later, thursdays) == found(thursdays[2], thursdays))
        #expect(fate(of: later[1], later, thursdays) == found(later[1], thursdays))
        // Both while Tug was closed.
        #expect(fate(of: one[2], one, thursdays) == found(thursdays[2], thursdays))
    }

    /// A daily one has others in its week. So the day has to say which one it is.
    @Test func allDaysFromOneOnMove() {
        let daily = (11...15).map { lunch("2027-01-\($0)T09:00:00Z") }, moved = daily[..<2] + (13...15).map { lunch("2027-01-\($0)T10:00:00Z", id: "C") }
        #expect(fate(of: daily[3], daily, Array(moved)) == found(moved[3], Array(moved)))
        #expect(fate(of: daily[1], daily, Array(moved)) == found(daily[1], Array(moved)))
    }

    @Test func theSeriesGetsAnotherTitleAndTime() {
        let all = ["01-06", "01-13", "01-20"].map { lunch("2027-\($0)T10:00:00Z", title: "Lunch") }
        #expect(fate(of: series[1], series, all) == found(all[1], all))
    }

    @Test func aDeletedOneIsMissing() {
        #expect(fate(of: series[2], series, []) == .missing)
        #expect(fate(of: series[2], series, series.filter { $0 != series[2] }) == .missing)
        // A series that doesn't repeat any more has only its first day.
        #expect(fate(of: series[2], series, [lunch("2027-01-06T09:00:00Z", repeats: false)]) == .missing)
    }

    /// Its reminder must not go to the other one.
    @Test func oneOfTwoIsDeleted() {
        let tuesday = lunch("2027-01-12T18:00:00Z"), thursday = lunch("2027-01-14T18:00:00Z")
        #expect(fate(of: thursday, [tuesday, thursday], [tuesday]) == .missing)
        let morning = lunch("2027-01-12T10:00:00Z", id: "X", repeats: false), evening = lunch("2027-01-12T18:00:00Z", id: "Y", repeats: false)
        #expect(fate(of: morning, [morning, evening], [evening]) == .missing)
    }

    /// Nobody knows which one it is now.
    @Test func twoThatFitAreNone() {
        let both = [lunch("2027-01-13T12:00:00Z", id: "X"), lunch("2027-01-13T18:00:00Z", id: "Y")]
        #expect(fate(of: series[1], series, both) == .missing)
    }

    /// The person did the first one, and it is gone since then. Its reminders must not go to the next one of that week.
    @Test func afterItsStartTheNextOneIsAnother() {
        let monday = lunch("2027-01-11T18:00:00Z", repeats: false), friday = lunch("2027-01-15T18:00:00Z", id: "X", repeats: false)
        #expect(fate(of: monday, [monday], [friday], at: "2027-01-11T17:59:59Z") == found(friday, [friday]))
        #expect(fate(of: monday, [monday], [friday], at: "2027-01-11T18:00:00Z") == .missing)
        // Its series has another day now, or the person has moved it on that day, when it was late already.
        let thursday = lunch("2027-01-14T09:00:00Z"), evening = lunch("2027-01-11T20:00:00Z", id: "X", repeats: false)
        #expect(fate(of: series[1], series, [thursday], at: "2027-01-13T12:00:00Z") == found(thursday, [thursday]))
        #expect(fate(of: monday, [monday], [evening], at: "2027-01-11T18:05:00Z") == found(evening, [evening]))
    }

    // MARK: One that doesn't repeat

    @Test func oneMovesByMonths() {
        let dentist = lunch("2027-01-13T09:00:00Z", repeats: false), moved = lunch("2027-05-13T08:00:00Z", repeats: false)
        #expect(fate(of: dentist, [dentist], [moved]) == found(moved, [moved]))
        #expect(fate(of: dentist, [dentist], series) == found(series[1], series))
    }

    /// A whole day can become one with a time. Its series still has it at 0:00.
    @Test func aWholeDayGetsATime() {
        let wednesdays = ["2027-01-06", "2027-01-13", "2027-01-20"].map { macEvent("Holiday", days($0), id: "A", repeats: true) }
        let moved = macEvent("Holiday", moments("2027-02-10T12:00:00Z", "2027-02-10T13:00:00Z"), id: "B", planned: "2027-01-13T00:00:00Z", repeats: true)
        let all = [wednesdays[0], moved, wednesdays[2]]
        #expect(fate(of: wednesdays[1], wednesdays, all) == found(moved, all))
    }

    /// There, the day starts at another moment. It is the same day.
    @Test func aWholeDayStaysItselfInAnotherTimeZone() {
        let before = ["2027-01-13", "2027-01-20"].map { macEvent("Holiday", days($0), id: "A", repeats: true) }
        let after = ["2027-01-13", "2027-01-20"].map { macEvent("Holiday", days($0), id: "A", planned: "\($0)T05:00:00Z", repeats: true) }
        #expect(fate(of: before[1], before, after, zone: "America/New_York") == .found(ReminderSubject(before[1], among: before, in: calendar())))
    }

    // MARK: Calendars

    /// Better a reminder too many than one that is lost.
    @Test func theOtherCalendarCountsWhenItIsAllThatIsLeft() {
        let mine = lunch("2027-01-13T09:00:00Z"), other = lunch("2027-01-13T09:00:00Z", in: .home)
        #expect(fate(of: mine, [other, mine], [other, mine]) == found(mine, [other, mine]) && fate(of: mine, [other, mine], [other]) == found(other, [other]))
    }

    /// Such as from an account to another one, where it gets a new ID.
    @Test func oneGoesToAnotherCalendar() {
        let mine = lunch("2027-01-13T09:00:00Z"), there = lunch("2027-01-13T09:00:00Z", id: "X", in: .home, repeats: false)
        #expect(fate(of: mine, [mine], [there]) == found(there, [there]))
        #expect(fate(of: mine, [mine], [there], calendars: [.home]) == found(there, [there]))
        // When it keeps its ID, the person can also change it.
        let single = lunch("2027-01-13T09:00:00Z", repeats: false), changed = lunch("2027-02-10T12:00:00Z", title: "Lunch", in: .home, repeats: false)
        #expect(fate(of: single, [single], [changed]) == found(changed, [changed]))
        // One day of a series that had moved alone.
        let moved = lunch("2027-01-07T09:00:00Z", id: "X", in: .home, repeats: false)
        #expect(fate(of: one[0], one, [moved] + series[1...]) == found(moved, [moved] + series[1...]))
        // What is in its own calendar counts first.
        let later = lunch("2027-01-13T10:00:00Z", id: "C")
        #expect(fate(of: mine, [mine], [there, later]) == found(later, [there, later]))
        // Only the same event is it, and only one.
        for other in [lunch("2027-01-13T10:00:00Z", id: "X", in: .home), lunch("2027-01-13T09:00:00Z", id: "X", title: "Lunch", in: .home)] {
            #expect(fate(of: mine, [mine], [other]) == .missing)
        }
        #expect(fate(of: mine, [mine], [there, lunch("2027-01-13T09:00:00Z", id: "Y", in: .holidays)]) == .missing)
    }

    /// Such as on a new Mac, or after an account was added again.
    @Test func aCalendarCanHaveAnotherID() {
        let work = MacCalendarInfo(id: "work-2", name: "Work", account: "Example Mail", color: .blue), moved = lunch("2027-01-13T12:00:00Z", id: "X", in: work)
        #expect(fate(of: series[1], series, [moved], calendars: [.home, work]) == found(moved, [moved]))
        #expect(fate(of: series[1], series, [], calendars: [.home, work]) == .missing)
        // Two of that name, or one in another account.
        let copy = MacCalendarInfo(id: "work-4", name: "Work", account: "Example Mail", color: .red)
        #expect(fate(of: series[1], series, [], calendars: [.home, work, copy]) == .unknown)
        let school = MacCalendarInfo(id: "work-3", name: "Work", account: "School", color: .blue)
        #expect(fate(of: series[1], series, [], calendars: [.home, school]) == .unknown)
        // The person can give it another name.
        let renamed = MacCalendarInfo(id: "work-1", name: "Team", account: "Example Mail", color: .blue)
        #expect(fate(of: series[1], series, [], calendars: [.home, renamed]) == .missing)
    }

    @Test func withoutItsCalendarNobodyKnows() {
        #expect(fate(of: series[1], series, [], calendars: [.home]) == .unknown)
        #expect(fate(of: series[1], series, [], calendars: []) == .unknown)
    }
}
