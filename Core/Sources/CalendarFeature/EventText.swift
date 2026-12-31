import Foundation

/// The words about a day and an event. Today decides about "Today" and "Tomorrow", and about the year, which shows only when it is another one.
struct EventText {
    let today: Day
    let calendar: Calendar

    /// "January 2027"
    func month(of day: Day) -> String { day.start(in: calendar).formatted(style.month(.wide).year()) }

    /// "Today, Thursday 14 January"
    func header(of day: Day) -> String {
        let date = write(day, style.weekday(.wide).day().month(.wide))
        return name(of: day).map { "\($0), \(date)" } ?? date
    }

    /// "Today, 16:00 – 16:30"
    func when(_ time: EventTime) -> String {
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

    /// "until 16:30", or the last day when it goes on after this one. Nil for all day, and for an event without a length.
    func until(_ row: DayRow) -> String? {
        if row.isAllDay || row.start != nil && row.start == row.end { return nil }
        return "until \(row.end.map(clock) ?? date(row.event.time.days(in: calendar).upperBound))"
    }

    /// "16:00"
    func clock(_ moment: Date) -> String { moment.formatted(style.hour().minute()) }

    /// "22:00", or "10:00 PM"
    var longestClock: String { clock(today.start(in: calendar).addingTimeInterval(22 * 3600)) }

    /// "14 January"
    func date(_ day: Day) -> String { write(day, style.day().month(.wide)) }

    private func name(of day: Day) -> String? { day == today ? "Today" : day == today.adding(1) ? "Tomorrow" : nil }

    private func write(_ day: Day, _ style: Date.FormatStyle) -> String {
        day.start(in: calendar).formatted(day.year == today.year ? style : style.year())
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone) }
}

extension CalendarStore {
    var text: EventText { EventText(today: today, calendar: calendar) }
}

extension CalendarEvent {
    static let onlyInTug = "Only in Tug"

    /// The name of its calendar.
    var home: String { calendar?.name ?? Self.onlyInTug }
}
