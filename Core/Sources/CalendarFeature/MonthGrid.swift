import Foundation
import Shared

/// The whole weeks that a month is in.
struct MonthGrid: Equatable {
    let weeks: [[Day]]

    /// Also those of the months next to it.
    var days: ClosedRange<Day> { weeks[0][0]...weeks[weeks.count - 1][6] }

    /// The weeks start on the first weekday of the calendar.
    init(around day: Day, in calendar: Calendar) {
        let first = day.adding(1 - day.day), last = first.adding(1, .month).adding(-1)
        let weekday = Calendar.utc.component(.weekday, from: first.start(in: .utc))
        let start = first.adding(-((weekday - calendar.firstWeekday + 7) % 7))
        weeks = stride(from: 0, to: 6 * 7, by: 7)
            .map { week in (0..<7).map { start.adding(week + $0) } }
            .filter { $0[0] <= last }
    }
}
