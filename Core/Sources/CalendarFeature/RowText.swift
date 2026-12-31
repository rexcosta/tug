import Shared

extension EventText {
    /// "until 16:30", or the last day when it goes on after this one. Nil for all day, and for an event without a length.
    func until(_ row: DayRow) -> String? {
        if row.isAllDay || row.start != nil && row.start == row.end { return nil }
        return "until \(row.end.map(clock) ?? date(row.event.time.days(in: calendar).upperBound))"
    }
}

extension CalendarStore {
    var text: EventText { EventText(today: today, calendar: calendar) }
}

extension CalendarEvent {
    static let onlyInTug = "Only in Tug"

    /// The name of its calendar.
    var home: String { calendar?.name ?? Self.onlyInTug }
}
