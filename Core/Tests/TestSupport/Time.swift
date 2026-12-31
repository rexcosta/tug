import Foundation
import Shared

public func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

/// The calendar of a Mac in this time zone, with weeks that start on Monday. In winter, Lisbon has the time of UTC.
public func calendar(in zone: String = "Europe/Lisbon", firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: "en_GB")
    calendar.firstWeekday = firstWeekday
    return calendar
}

/// "2027-01-14"
public func day(_ text: String) -> Day { Day(at("\(text)T12:00:00Z"), in: calendar(in: "UTC")) }

public func days(_ first: String, _ last: String? = nil) -> EventTime { .days(day(first), through: day(last ?? first)) }

public func moments(_ start: String, _ end: String) -> EventTime { .moments(at(start), to: at(end)) }

/// Waits until the main actor has done its part, for `patience` at most.
@MainActor public func until(_ isDone: () -> Bool) async {
    let deadline = ContinuousClock.now + patience
    while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
}

/// How long a test waits for something before it fails. Most tests share the main actor. So on a busy Mac, one can wait for seconds until
/// it is its turn. A test that passes never waits this long.
public let patience: Duration = .seconds(30)
