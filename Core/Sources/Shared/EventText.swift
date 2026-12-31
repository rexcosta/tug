import Foundation

/// The words about a day and an event. Today decides about "Today" and "Tomorrow", and about the year, which shows only when it is another one.
public struct EventText {
    public let today: Day
    public let calendar: Calendar

    public init(today: Day, calendar: Calendar) { (self.today, self.calendar) = (today, calendar) }

    /// "January 2027"
    public func month(of day: Day) -> String { day.start(in: calendar).formatted(style.month(.wide).year()) }

    /// "Today, Thursday 14 January"
    public func header(of day: Day) -> String {
        let date = write(day, style.weekday(.wide).day().month(.wide))
        return name(of: day).map { "\($0), \(date)" } ?? date
    }

    /// "Today, 16:00 – 16:30"
    public func when(_ time: EventTime) -> String {
        let days = time.days(in: calendar), isOneDay = days.lowerBound == days.upperBound
        let day = name(of: days.lowerBound) ?? header(of: days.lowerBound), first = date(days.lowerBound)
        return switch time {
        case .days: isOneDay ? "\(day), all day" : "\(first) – \(date(days.upperBound)), all day"
        case .moments(let start, let end) where start == end: "\(day), \(clock(start))"
        case .moments(let start, let end) where isOneDay: "\(day), \(clock(start)) – \(clock(end))"
        // 0:00 is on the day after the last one.
        case .moments(let start, let end): "\(first) \(clock(start)) – \(date(Day(end, in: calendar))) \(clock(end))"
        }
    }

    /// "14 January at 16:00", "20 January, all day" or "21 January – 22 January, all day"
    public func start(of time: EventTime) -> String {
        let days = time.days(in: calendar), first = date(days.lowerBound)
        return switch time {
        case .moments(let start, _): "\(first) at \(clock(start))"
        case .days: "\(days.lowerBound == days.upperBound ? first : "\(first) – \(date(days.upperBound))"), all day"
        }
    }

    /// "Today at 09:00", "14 February at 09:00", or in a sentence "today at 09:00"
    public func moment(_ moment: Date, inSentence: Bool = false) -> String {
        let day = Day(moment, in: calendar), name = name(of: day)
        return "\((inSentence ? name?.lowercased() : name) ?? date(day)) at \(clock(moment))"
    }

    /// "16:00"
    public func clock(_ moment: Date) -> String { moment.formatted(style.hour().minute()) }

    /// "22:00", or "10:00 PM"
    public var longestClock: String { clock(today.start(in: calendar).addingTimeInterval(22 * 3600)) }

    /// "14 January"
    public func date(_ day: Day) -> String { write(day, style.day().month(.wide)) }

    private func name(of day: Day) -> String? { day == today ? "Today" : day == today.adding(1) ? "Tomorrow" : nil }

    private func write(_ day: Day, _ style: Date.FormatStyle) -> String {
        day.start(in: calendar).formatted(day.year == today.year ? style : style.year())
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone) }
}
