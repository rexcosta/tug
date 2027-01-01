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

/// Waits until the main actor has done its part, for `limit` at most. Most tests share the main actor. When others keep it for long between two
/// looks, that hardly counts, because the work had no turn then either.
nonisolated(nonsending) public func until(within limit: Duration = patience, _ isDone: () -> Bool) async {
    var left = limit, last = ContinuousClock.now
    while !isDone(), left > .zero {
        try? await Task.sleep(for: .milliseconds(1))
        // A `Gate` has an actor of its own, and would not notice otherwise.
        await MainActor.run {}
        let now = ContinuousClock.now
        left -= min(now - last, .milliseconds(50))
        last = now
    }
}

/// How long a test waits for something before it fails. Most tests share the main actor. So on a busy Mac, one can wait for seconds until
/// it is its turn. A test that passes never waits this long.
public let patience: Duration = .seconds(30)
