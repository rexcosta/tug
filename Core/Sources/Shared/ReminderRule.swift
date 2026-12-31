import Foundation

/// When a reminder of an event comes. Before counts from the start, and after from the end.
public struct ReminderRule: Codable, Hashable, Sendable {
    public enum Unit: String, Codable, CaseIterable, Sendable { case minutes, hours, days, weeks, months }
    public enum Side: String, Codable, CaseIterable, Sendable { case before, after }

    public let amount: Int, unit: Unit, side: Side

    /// No days are no minutes. So there is one rule for the start, and one for the end.
    public init(_ amount: Int, _ unit: Unit, _ side: Side) {
        (self.amount, self.unit, self.side) = (amount, amount == 0 ? .minutes : unit, side)
    }

    /// The hour of a whole day, and of what comes some days after an event.
    private static let hour = 9

    /// Minutes and hours are exact. Days, weeks and months before keep the time of the start, and after the event they come at 9:00.
    public func date(for time: EventTime, in calendar: Calendar) -> Date {
        // A month has another length in other calendars.
        let calendar = Calendar.gregorian(like: calendar), days = time.days(in: calendar), date: Date
        if side == .after, unit >= .days {
            date = days.upperBound.adding(amount, unit.component).at(Self.hour, in: calendar)
        } else {
            let from = switch (time, side) {
            case (.days, .before): days.lowerBound.at(Self.hour, in: calendar)
            case (.days, .after): days.upperBound.at(Self.hour, in: calendar)
            case (.moments(let start, _), .before): start
            case (.moments(let start, let end), .after): max(start, end)
            }
            date = calendar.date(byAdding: unit.component, value: side == .before ? -amount : amount, to: from) ?? from
        }
        // macOS and the files keep whole seconds.
        return Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// What a menu has. Minutes and hours make no sense for a whole day.
    public static func offered(for time: EventTime) -> [ReminderRule] {
        let all = [
            Self(0, .minutes, .before), Self(10, .minutes, .before), Self(1, .hours, .before), Self(1, .days, .before), Self(1, .weeks, .before),
            Self(1, .days, .after), Self(1, .weeks, .after), Self(1, .months, .after),
        ]
        return if case .days = time { all.filter { $0.amount == 0 || $0.unit >= .days } } else { all }
    }

    // MARK: Words

    /// "10 minutes"
    public var length: String { "\(amount) \(amount == 1 ? unit.one : unit.rawValue)" }

    /// "10 minutes before"
    public func title(for time: EventTime) -> String {
        guard amount == 0 else { return "\(length) \(side.rawValue)" }
        return switch time {
        case .days(let first, let last) where first < last: "On the \(side == .before ? "first" : "last") day"
        case .days: "On the day"
        case .moments: side == .before ? "When it starts" : "When it ends"
        }
    }

    /// "10 Minutes Before"
    public func menuTitle(for time: EventTime) -> String { title(for: time).capitalized.replacingOccurrences(of: "The", with: "the") }
}

extension ReminderRule.Unit: Comparable {
    /// "minute"
    public var one: String { String(rawValue.dropLast()) }

    var component: Calendar.Component {
        switch self {
        case .minutes: .minute
        case .hours: .hour
        case .days: .day
        case .weeks: .weekOfYear
        case .months: .month
        }
    }

    /// The shorter one comes first.
    public static func < (first: Self, second: Self) -> Bool { allCases.firstIndex(of: first)! < allCases.firstIndex(of: second)! }
}
