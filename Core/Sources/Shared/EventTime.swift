import Foundation

extension Calendar {
    /// The days in the files are Gregorian, whatever calendar the Mac is set to. The time zone, the language and the first weekday are those of
    /// the given one.
    public static func gregorian(like calendar: Calendar = .current) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.locale = calendar.locale
        gregorian.firstWeekday = calendar.firstWeekday
        return gregorian
    }

    /// For counting days. No time zone and no change of the clocks matters there.
    public static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

/// A day, in no time zone: 14 January stays 14 January wherever the Mac goes. In JSON it is "2027-01-14".
public struct Day: Hashable, Comparable, Codable, Sendable {
    public let year: Int, month: Int, day: Int

    /// The day that this moment is on.
    public init(_ date: Date, in calendar: Calendar) {
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
        day = calendar.component(.day, from: date)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        let parts = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/).map { [$0.1, $0.2, $0.3].compactMap { Int($0) } } ?? []
        let date = parts.count == 3 ? Calendar.utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
        // 30 February becomes 2 March.
        guard let date, case let day = Day(date, in: .utc), [day.year, day.month, day.day] == parts else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "“\(text)” is no day")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    /// "2027-01-14"
    public var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (first: Day, second: Day) -> Bool { (first.year, first.month, first.day) < (second.year, second.month, second.day) }

    /// 0:00, or the first moment after it where the clocks skip it.
    public func start(in calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast)
    }

    /// Such as 10:00, whatever the clocks do that day.
    public func at(_ hour: Int, in calendar: Calendar) -> Date {
        let start = start(in: calendar)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) ?? start
    }

    /// Below zero when the other one is earlier.
    public func days(until other: Day) -> Int {
        Calendar.utc.dateComponents([.day], from: start(in: .utc), to: other.start(in: .utc)).day ?? 0
    }

    /// A month after 31 January is 28 February.
    public func adding(_ amount: Int, _ unit: Calendar.Component = .day) -> Day {
        let start = start(in: .utc)
        return Day(Calendar.utc.date(byAdding: unit, value: amount, to: start) ?? start, in: .utc)
    }
}

/// When an event is. In JSON it has the keys `firstDay` and `lastDay`, or `start` and `end`.
public enum EventTime: Hashable, Codable, Sendable {
    case days(Day, through: Day), moments(Date, to: Date)

    private enum CodingKeys: String, CodingKey { case start, end, firstDay, lastDay }

    /// From what macOS gives. There, a whole day can end at 23:59:59, at 0:00 of the next day, or when it starts.
    public init(isAllDay: Bool, start: Date, end: Date, in calendar: Calendar) {
        let moments = Self.moments(start.inWholeSeconds, to: end.inWholeSeconds), days = moments.days(in: calendar)
        self = isAllDay ? .days(days.lowerBound, through: days.upperBound) : moments
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let first = try container.decodeIfPresent(Day.self, forKey: .firstDay) {
            self = .days(first, through: try container.decode(Day.self, forKey: .lastDay))
        } else {
            self = .moments(try container.decode(Date.self, forKey: .start), to: try container.decode(Date.self, forKey: .end))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .days(let first, let last):
            try container.encode(first, forKey: .firstDay)
            try container.encode(last, forKey: .lastDay)
        case .moments(let start, let end):
            try container.encode(start, forKey: .start)
            try container.encode(end, forKey: .end)
        }
    }

    /// The days that it is on. One that ends at 0:00 isn't on that day any more.
    public func days(in calendar: Calendar) -> ClosedRange<Day> {
        switch self {
        case .days(let first, let last): first...max(first, last)
        case .moments(let start, let end): Day(start, in: calendar)...Day(max(start, end.addingTimeInterval(-1)), in: calendar)
        }
    }

    public func start(in calendar: Calendar) -> Date {
        switch self {
        case .days(let first, _): first.start(in: calendar)
        case .moments(let start, _): start
        }
    }

    /// A whole day has started when its first day is over: until then, a reminder is still worth something.
    public func hasStarted(at now: Date, in calendar: Calendar) -> Bool {
        switch self {
        case .days(let first, _): first.adding(1).start(in: calendar) <= now
        case .moments(let start, _): start <= now
        }
    }
}

extension Date {
    /// macOS and the files keep no more than that.
    public var inWholeSeconds: Date { Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.down)) }
}
