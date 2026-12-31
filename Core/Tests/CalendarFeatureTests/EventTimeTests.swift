import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

@Suite struct EventTimeTests {
    private let lisbon = calendar()

    @Test(arguments: ["Europe/Lisbon", "America/New_York", "Asia/Tokyo"])
    func aWholeDayIsTheSameEverywhere(zone: String) {
        #expect(days("2027-01-14").days(in: calendar(in: zone)) == day("2027-01-14")...day("2027-01-14"))
        #expect(Day(days("2027-01-14").start(in: calendar(in: zone)), in: calendar(in: zone)) == day("2027-01-14"))
    }

    /// 14 January at 23:00 in Lisbon is the 15th in Tokyo.
    @Test func aMomentIsOnTheDayOfTheMac() {
        let time = moments("2027-01-14T23:00:00Z", "2027-01-14T23:30:00Z")
        #expect(time.days(in: lisbon) == day("2027-01-14")...day("2027-01-14"))
        #expect(time.days(in: calendar(in: "Asia/Tokyo")) == day("2027-01-15")...day("2027-01-15"))
        #expect(time.start(in: lisbon) == at("2027-01-14T23:00:00Z"))
    }

    @Test func aDayIsTextInAFile() throws {
        #expect(String(decoding: try JSONEncoder().encode(day("2027-01-04")), as: UTF8.self) == #""2027-01-04""#)
        #expect(try JSONDecoder().decode(Day.self, from: Data(#""2027-01-04""#.utf8)) == day("2027-01-04"))
    }

    @Test(arguments: ["2027-1-4", "2027-02-30", "2027-13-01", "", "2027-01-04T10:00:00Z"])
    func aDayThatDoesNotExistIsAnError(text: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Day.self, from: Data(#""\#(text)""#.utf8)) }
    }

    /// The clocks in Lisbon change on 28 March 2027.
    @Test func daysAndMonthsAreAdded() {
        #expect(day("2027-01-31").adding(1, .month) == day("2027-02-28") && day("2028-01-31").adding(1, .month) == day("2028-02-29"))
        #expect(day("2027-03-28").adding(1) == day("2027-03-29") && day("2026-12-31").adding(1) == day("2027-01-01"))
        #expect(day("2027-03-31").adding(-1, .month) == day("2027-02-28") && day("2027-01-14").adding(59) == day("2027-03-14"))
    }

    /// The end that macOS gives a whole day depends on the calendar.
    @Test(arguments: [
        ("2027-01-14T23:59:59Z", "2027-01-14"), ("2027-01-15T00:00:00Z", "2027-01-14"), ("2027-01-14T00:00:00Z", "2027-01-14"),
        ("2027-01-15T23:59:59Z", "2027-01-15"),
    ])
    func aWholeDayCanEndInThreeWays(end: String, last: String) {
        let time = EventTime(isAllDay: true, start: at("2027-01-14T00:00:00Z"), end: at(end), in: lisbon)
        #expect(time == days("2027-01-14", last))
    }

    @Test func otherEventsKeepTheirMoments() {
        let start = at("2027-01-14T16:00:00Z"), end = at("2027-01-14T16:30:00Z")
        #expect(EventTime(isAllDay: false, start: start, end: end, in: lisbon) == .moments(start, to: end))
    }

    /// Someone can change the file. A range that ends before it starts would end Tug.
    @Test func anEndBeforeTheStartIsTheStart() {
        #expect(days("2027-01-15", "2027-01-14").days(in: lisbon) == day("2027-01-15")...day("2027-01-15"))
        #expect(moments("2027-01-15T10:00:00Z", "2027-01-13T10:00:00Z").days(in: lisbon) == day("2027-01-15")...day("2027-01-15"))
    }

    /// In Cairo, the clocks go from 0:00 to 1:00 on 30 April 2027, so that day has no 0:00.
    @Test func aDayWithoutMidnightHasAStart() {
        let cairo = calendar(in: "Africa/Cairo")
        #expect(day("2027-04-30").start(in: cairo) == at("2027-04-29T22:00:00Z"))
        #expect(Day(day("2027-04-30").start(in: cairo), in: cairo) == day("2027-04-30"))
    }

    /// Such as the Buddhist one, where it is the year 2570.
    @Test func aMacWithAnotherCalendarHasTheSameDays() {
        var buddhist = Calendar(identifier: .buddhist)
        (buddhist.timeZone, buddhist.firstWeekday) = (TimeZone(identifier: "Asia/Bangkok")!, 4)
        let own = Calendar.gregorian(like: buddhist)
        #expect(Day(at("2027-01-14T18:00:00Z"), in: own) == day("2027-01-15") && own.firstWeekday == 4)
    }
}

@Suite struct MonthGridTests {
    private func grid(_ text: String, firstWeekday: Int = 2) -> [[Day]] {
        MonthGrid(around: day(text), in: calendar(firstWeekday: firstWeekday)).weeks
    }

    @Test(arguments: [
        ("2027-01-14", 2, 5, "2026-12-28", "2027-01-31"), ("2027-01-31", 1, 6, "2026-12-27", "2027-02-06"),
        ("2027-02-01", 2, 4, "2027-02-01", "2027-02-28"),
    ])
    func aMonthHasWholeWeeks(text: String, firstWeekday: Int, count: Int, first: String, last: String) {
        let weeks = grid(text, firstWeekday: firstWeekday)
        #expect(weeks.count == count && weeks.allSatisfy { $0.count == 7 })
        #expect(weeks.first?.first == day(first) && weeks.last?.last == day(last))
    }

    @Test func theDaysComeOneAfterTheOther() {
        let all = grid("2027-03-14").flatMap(\.self)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.adding(1) == $1 } && all.count == 35)
    }
}
