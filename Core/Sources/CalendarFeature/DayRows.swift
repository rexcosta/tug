import Foundation
import Shared

/// An event of either kind, as the window shows it.
struct CalendarEvent: Identifiable, Hashable, Sendable {
    enum ID: Hashable, Sendable {
        /// Only in Tug.
        case own(UUID)
        /// From the Calendar app. All days of a repeating event have one ID there, and two calendars can have the same event.
        case mac(String, planned: Date, calendar: String)
    }

    /// What Tug has of it. Of an event that it can't find, that is only what a reminder knows.
    enum Source: Hashable, Sendable { case own(UUID), mac(MacEvent), reminder(ReminderSubject) }

    let id: ID
    let source: Source
    var title: String
    var time: EventTime
    /// Nil for one that is only in Tug.
    var calendar: MacCalendarInfo?
    var place: String?
    var notes: String
}

extension CalendarEvent {
    /// Whether it is there. Else it is only what a reminder has of it.
    var isFound: Bool { if case .reminder = source { false } else { true } }

    /// What an event has without a title, as in the Calendar app.
    static let noTitle = "New Event"

    init(_ event: OwnEvent) {
        self.init(id: .own(event.id), source: .own(event.id), title: event.title, time: event.time, place: nil, notes: event.notes)
    }

    init(_ event: MacEvent) {
        self.init(
            id: event.eventID, source: .mac(event), title: event.shownTitle, time: event.time, calendar: event.calendar,
            place: event.place.flatMap { $0.isBlank ? nil : $0 }, notes: event.notes.isBlank ? "" : event.notes
        )
    }

    /// What a reminder has of its event.
    init?(_ subject: ReminderSubject, in calendar: Calendar) {
        guard let event = subject.event else { return nil }
        if let own = event.own {
            self.init(id: .own(own), source: .reminder(subject), title: subject.name, time: event.time, place: nil, notes: "")
        } else if let mac = event.mac {
            let home = MacCalendarInfo(mac.calendar)
            self.init(
                id: .mac(mac.id, planned: event.time.start(in: calendar), calendar: home.id), source: .reminder(subject), title: subject.name,
                time: event.time, calendar: home, place: nil, notes: ""
            )
        } else {
            return nil
        }
    }
}

extension MacEvent {
    /// What tells it from all others.
    var eventID: CalendarEvent.ID { .mac(id, planned: planned, calendar: calendar.id) }
    var shownTitle: String { title.isBlank ? CalendarEvent.noTitle : title }
}

/// What an event is on one day. One over several days has a row on each.
struct DayRow: Equatable {
    let event: CalendarEvent
    /// Nil when it began before this day, or lasts all of it.
    let start: Date?
    /// Nil when it goes on after this day, or lasts all of it.
    let end: Date?
    let isAllDay: Bool
}

struct DayRows: Identifiable, Equatable {
    let day: Day
    let rows: [DayRow]
    var reminders: [Reminder] = []

    var id: Day { day }

    /// By time, after what is all day. An event comes before a reminder for the same moment.
    var items: [DayItem] { (rows.map(DayItem.event) + reminders.map(DayItem.reminder)).sorted { $0.time < $1.time } }
}

/// A row of the list.
enum DayItem: Identifiable, Equatable {
    enum ID: Hashable { case event(CalendarEvent.ID), reminder(Reminder.ID) }

    case event(DayRow), reminder(Reminder)

    var id: ID {
        switch self {
        case .event(let row): .event(row.event.id)
        case .reminder(let reminder): .reminder(reminder.id)
        }
    }

    /// What is all day, or began before the day, has none.
    fileprivate var time: Date {
        switch self {
        case .event(let row): row.start ?? .distantPast
        case .reminder(let reminder): reminder.dueAt
        }
    }
}

/// What is on each of these days: whole days first, and the rest by time. The first day always comes, and others only when they have something.
func dayRows(of events: [CalendarEvent], _ reminders: [Reminder] = [], from first: Day, count: Int, in calendar: Calendar) -> [DayRows] {
    let last = first.adding(count - 1), reminders = Dictionary(grouping: reminders) { Day($0.dueAt, in: calendar) }
    var rows: [Day: [DayRow]] = [first: []]

    for event in events {
        let days = event.time.days(in: calendar)
        var day = max(days.lowerBound, first)
        while day <= min(days.upperBound, last) {
            rows[day, default: []].append(DayRow(event, on: day, of: days))
            day = day.adding(1)
        }
    }
    let days = Set(rows.keys).union(reminders.keys.filter { (first...last).contains($0) })
    return days.sorted().map { DayRows(day: $0, rows: (rows[$0] ?? []).sorted(by: comesFirst), reminders: reminders[$0] ?? []) }
}

extension DayRow {
    fileprivate init(_ event: CalendarEvent, on day: Day, of days: ClosedRange<Day>) {
        self.event = event
        if case .moments(let start, let end) = event.time {
            self.start = day == days.lowerBound ? start : nil
            self.end = day == days.upperBound ? end : nil
        } else {
            (start, end) = (nil, nil)
        }
        isAllDay = start == nil && end == nil
    }
}

private func comesFirst(_ first: DayRow, _ second: DayRow) -> Bool {
    if first.isAllDay != second.isAllDay { return first.isAllDay }
    // One that began before this day has no time here.
    let (start, other) = (first.start ?? .distantPast, second.start ?? .distantPast)
    return start == other ? first.event.title.localizedStandardCompare(second.event.title) == .orderedAscending : start < other
}

/// What the small month shows below a day.
struct DayMarks: Equatable {
    /// Those that have something on it.
    let calendars: [MacCalendarInfo]
    /// Whether an event is on it that is only in Tug.
    let hasOwn: Bool
    /// How many events and reminders there are.
    let count: Int
    var reminders = 0
}
