import Foundation
import Observation
import Shared

/// Looks for the events that have reminders, and tells the reminders what became of them. Without such reminders, it reads nothing.
@MainActor @Observable
final class EventFollower {
    /// As they are now, by the IDs that their reminders have and had.
    private(set) var events: [ReminderSubject.ID: MacEvent] = [:]
    /// What became of all of them, by the IDs that their reminders had.
    private(set) var fates: [ReminderSubject.ID: EventFate] = [:]

    @ObservationIgnored private let mac: any MacCalendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private var wishes: AsyncStream<Void>.Continuation?

    init(mac: any MacCalendar, now: @escaping () -> Date, calendar: @escaping () -> Calendar) {
        self.mac = mac
        self.now = now
        self.calendar = calendar
    }

    /// Any number of these while it looks is one more look.
    func lookAgain() { wishes?.yield() }

    /// Until the task is cancelled. It looks once after the other, so that the last answer counts. After each look, it calls `then`.
    func follow(_ reminders: any EventReminding, then: () -> Void) async {
        let (looks, wishes) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.wishes = wishes
        wishes.yield()
        for await _ in looks {
            await look(for: reminders)
            then()
        }
    }

    private func look(for reminders: any EventReminding) async {
        let calendar = Calendar.gregorian(like: calendar()), subjects = Set(reminders.all.map(\.subject).filter { $0.event?.mac != nil })
        let days = subjects.compactMap { $0.event?.time.days(in: calendar) }
        guard let first = days.map(\.lowerBound).min(), let last = days.map(\.upperBound).max() else {
            (events, fates) = ([:], [:])
            return
        }
        // An event can move far.
        guard let reading = await read(first.adding(-2, .year)...last.adding(2, .year), in: calendar), !Task.isCancelled else {
            if mac.access != .full { (events, fates) = ([:], [:]) }
            return
        }
        let (fates, events) = await Self.look(for: subjects, in: reading, at: now(), calendar)
        (self.events, self.fates) = (events, fates)
        await reminders.apply(fates)
    }

    /// In parts, because macOS gives four years at most, and leaves out the rest without a word. The window can read between them.
    private func read(_ days: ClosedRange<Day>, in calendar: Calendar) async -> MacReading? {
        var all = MacReading(calendars: [], events: []), known: Set<CalendarEvent.ID> = [], first = days.lowerBound
        while first <= days.upperBound {
            let next = min(first.adding(2, .year), days.upperBound.adding(1))
            guard let part = await mac.read(first.start(in: calendar)..<next.start(in: calendar)) else { return nil }
            all.calendars = part.calendars
            // One that goes on after the end of a part is in the next one too.
            all.events += part.events.filter { known.insert($0.eventID).inserted }
            first = next
        }
        return all
    }

    /// Not on the main thread: a full calendar has thousands of events in these years.
    @concurrent private static func look(
        for subjects: Set<ReminderSubject>, in reading: MacReading, at now: Date, _ calendar: Calendar
    ) async -> (fates: [ReminderSubject.ID: EventFate], events: [ReminderSubject.ID: MacEvent]) {
        var fates: [ReminderSubject.ID: EventFate] = [:], events: [ReminderSubject.ID: MacEvent] = [:]
        for subject in subjects {
            let (fate, event) = reading.look(for: subject, at: now, in: calendar)
            fates[subject.id] = fate
            // Also by the ID that it had: a click on an old notification has that one.
            events[subject.id] = event
            if case .found(let new) = fate { events[new.id] = event }
        }
        return (fates, events)
    }
}
