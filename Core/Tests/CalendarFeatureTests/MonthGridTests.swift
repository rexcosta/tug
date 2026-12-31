import Shared
import Testing
import TestSupport
@testable import CalendarFeature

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
