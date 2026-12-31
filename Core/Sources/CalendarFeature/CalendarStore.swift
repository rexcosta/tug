import Foundation
import Observation
import Shared

/// What the Calendar window shows, and what the person chose there.
@MainActor @Observable
public final class CalendarStore {
    /// A row. An event over several days has one on each.
    enum Selection: Hashable, Sendable { case event(CalendarEvent.ID, on: Day) }

    /// What `events.json` holds.
    private struct EventFile: Codable { var events: [OwnEvent] }

    private static let eventPath = "events.json"
    /// How many days the list covers.
    static let length = 60

    private(set) var today: Day
    /// The first day of the list. The small month shows the month that it is in.
    private(set) var chosenDay: Day
    /// What the right side shows.
    var selection: Selection?
    /// That of the Mac, but always Gregorian.
    private(set) var calendar: Calendar

    /// In the order in which the person made them.
    private var ownEvents: [OwnEvent]

    @ObservationIgnored private let storage: any Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendarOfTheMac: () -> Calendar

    init(storage: any Storage, now: @escaping () -> Date, calendar calendarOfTheMac: @escaping () -> Calendar) {
        self.storage = storage
        self.now = now
        self.calendarOfTheMac = calendarOfTheMac
        let calendar = Calendar.gregorian(like: calendarOfTheMac())
        self.calendar = calendar
        today = Day(now(), in: calendar)
        chosenDay = Day(now(), in: calendar)
        ownEvents = storage.load(EventFile.self, from: Self.eventPath)?.events ?? []
    }

    // MARK: What shows

    var month: MonthGrid { MonthGrid(around: chosenDay, in: calendar) }

    /// The chosen day, and those after it that have something.
    var days: [DayRows] { dayRows(of: events, from: chosenDay, count: Self.length, in: calendar) }

    private var events: [CalendarEvent] { ownEvents.map(CalendarEvent.init) }

    /// Nil when nothing is selected, or when the event is gone.
    var selected: CalendarEvent? {
        guard case .event(let id, _) = selection else { return nil }
        return events.first { $0.id == id }
    }

    // MARK: Days

    func choose(_ day: Day) { chosenDay = day }
    func goToToday() { chosenDay = today }
    /// To the same day of another month, or to its last one when it is too short.
    func move(months: Int) { chosenDay = chosenDay.adding(months, .month) }

    /// Midnight has passed, or the Mac has another time zone. Who looks at today goes on to the new day.
    func timeChanged() {
        calendar = .gregorian(like: calendarOfTheMac())
        let isToday = chosenDay == today
        today = Day(now(), in: calendar)
        if isToday { chosenDay = today }
    }

    /// The window closed. The next one starts with today, and with nothing selected.
    func leave() {
        goToToday()
        selection = nil
    }

    // MARK: Events that are only in Tug

    /// Adds an event, or changes the one with its ID. The window goes to it.
    func save(_ event: OwnEvent) {
        if let index = ownEvents.firstIndex(where: { $0.id == event.id }) {
            ownEvents[index] = event
        } else {
            ownEvents.append(event)
        }
        saveEvents()
        chosenDay = event.time.days(in: calendar).lowerBound
        selection = .event(.own(event.id), on: chosenDay)
    }

    func delete(_ id: OwnEvent.ID) {
        ownEvents.removeAll { $0.id == id }
        saveEvents()
        if case .event(.own(id), _) = selection { selection = nil }
    }

    private func saveEvents() { storage.save(EventFile(events: ownEvents), to: Self.eventPath) }
}
