import Foundation
import TestSupport
@testable import CalendarFeature

/// The calendar of a Mac in this time zone, with weeks that start on Monday. In winter, Lisbon has the time of UTC.
func calendar(in zone: String = "Europe/Lisbon", firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: "en_GB")
    calendar.firstWeekday = firstWeekday
    return calendar
}

/// "2027-01-14"
func day(_ text: String) -> Day { Day(at("\(text)T12:00:00Z"), in: calendar(in: "UTC")) }

func days(_ first: String, _ last: String? = nil) -> EventTime { .days(day(first), through: day(last ?? first)) }

func moments(_ start: String, _ end: String) -> EventTime { .moments(at(start), to: at(end)) }

/// One that is only in Tug.
func event(_ title: String = "Renew the domain", _ time: EventTime) -> CalendarEvent {
    CalendarEvent(id: .own(UUID()), title: title, time: time, place: nil, notes: "")
}
