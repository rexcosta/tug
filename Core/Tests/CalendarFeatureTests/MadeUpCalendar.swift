import Foundation
import Shared
import TestSupport
@testable import CalendarFeature

/// One that is only in Tug.
func event(_ title: String = "Renew the domain", _ time: EventTime) -> CalendarEvent {
    CalendarEvent(OwnEvent(id: UUID(), title: title, notes: "", time: time))
}

/// It is 14 January 2027, 14:20 in Lisbon.
@MainActor final class CalendarSetup {
    let mac = FakeMacCalendar()
    let storage = MemoryStorage()
    var now = at("2027-01-14T14:20:00Z")
    /// That of the Mac.
    var calendar = TestSupport.calendar()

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

extension OtherFeatures {
    /// Most tests need only the reminders.
    @MainActor init(reminders: any EventReminding = FakeReminders()) {
        self.init(reminders: reminders, actions: FakeActions(), noteTitle: { _ in nil }, show: { _ in })
    }
}

extension CalendarWindow {
    init(calendar: CalendarStore, others: OtherFeatures) {
        self.init(calendar: calendar, reminders: others.reminders, actions: others.actions, noteTitle: others.noteTitle, show: others.show)
    }
}

extension CalendarStore {
    /// Without reminders.
    var days: [DayRows] { days(with: []) }
    var list: [String] { list(with: []) }

    /// What the list shows, by day, such as "2027-01-14 Dentist", or "2027-01-14 09:00 Dentist" for a reminder. A day without anything has only
    /// its date.
    func list(with reminders: [Reminder]) -> [String] {
        days(with: reminders).flatMap { day in
            let date = String(format: "%04d-%02d-%02d", day.day.year, day.day.month, day.day.day)
            return day.items.isEmpty ? [date] : day.items.map { item in
                switch item {
                case .event(let row): "\(date) \(row.event.title)"
                case .reminder(let reminder): "\(date) \(text.clock(reminder.dueAt)) \(reminder.subject.name)"
                }
            }
        }
    }
}
