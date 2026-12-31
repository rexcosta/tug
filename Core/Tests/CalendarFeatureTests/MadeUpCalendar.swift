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

/// It is 14 January 2027, 14:20 in Lisbon.
@MainActor final class CalendarSetup {
    let mac = FakeMacCalendar()
    let storage = MemoryStorage()
    var now = at("2027-01-14T14:20:00Z")
    /// That of the Mac.
    var calendar = CalendarFeatureTests.calendar()

    /// As after a start of Tug.
    func makeStore() -> CalendarStore {
        CalendarStore(mac: mac, storage: storage, now: { self.now }, calendar: { self.calendar })
    }

    /// One that has read what the window shows.
    func openStore() async -> CalendarStore {
        let store = makeStore()
        await store.read()
        return store
    }
}

extension CalendarStore {
    /// What the list shows, by day, such as "2027-01-14 Dentist". A day without events has only its date.
    var list: [String] {
        days.flatMap { day in
            let date = String(format: "%04d-%02d-%02d", day.day.year, day.day.month, day.day.day)
            return day.rows.isEmpty ? [date] : day.rows.map { "\(date) \($0.event.title)" }
        }
    }
}
