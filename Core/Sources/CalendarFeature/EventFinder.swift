import Foundation
import Shared

extension ReminderSubject {
    init(_ event: OwnEvent) { self.init(event: Event(own: event.id, time: event.time), title: event.title) }

    /// What a reminder keeps of an event of the Calendar app. `all` has what else is in its week.
    init(_ event: MacEvent, among all: [MacEvent], in calendar: Calendar) {
        let home = event.calendar, first = event.firstDay(in: calendar), week = first.startOfWeek(in: calendar)
        let others = all.filter { $0.calendar.id == home.id && ($0.id == event.id || $0.shownTitle == event.shownTitle) && $0.eventID != event.eventID }
            .map { $0.firstDay(in: calendar) }
        let planned: EventStart = if case .days = event.time { .day(Day(event.planned, in: calendar)) } else { .moment(event.planned) }

        let mac = Event.Mac(
            id: event.id, planned: planned, repeats: event.repeats, calendar: .init(id: home.id, name: home.name, account: home.account),
            isOnlyOfDay: !others.contains(first), isOnlyOfWeek: !others.contains { $0.startOfWeek(in: calendar) == week }
        )
        self.init(event: Event(mac: mac, time: event.time), title: event.shownTitle)
    }
}

extension MacReading {
    /// What became of the event of a reminder. In a series, a day that changes mostly gets a new ID, and so do all days from one on.
    func look(for known: ReminderSubject, at now: Date, in calendar: Calendar) -> (fate: EventFate, event: MacEvent?) {
        guard let event = known.event, let mac = event.mac else { return (.unknown, nil) }
        let home = home(of: mac)
        guard let found = find(mac, title: known.name, time: event.time, home: home?.id, at: now, in: calendar) else {
            return (home == nil ? .unknown : .missing, nil)
        }
        return (.found(ReminderSubject(found, among: events, in: calendar)), found)
    }

    /// On another Mac, and after an account was added again, a calendar has another ID.
    private func home(of mac: ReminderSubject.Event.Mac) -> MacCalendarInfo? {
        if let same = calendars.first(where: { $0.id == mac.calendar.id }) { return same }
        let alike = calendars.filter { $0.name == mac.calendar.name && $0.account == mac.calendar.account }
        return alike.count == 1 ? alike[0] : nil
    }

    private func find(
        _ mac: ReminderSubject.Event.Mac, title: String, time: EventTime, home: String?, at now: Date, in calendar: Calendar
    ) -> MacEvent? {
        let planned = switch mac.planned {
        case .day(let day): day.start(in: calendar)
        case .moment(let date): date
        }
        let same = events.filter { $0.id == mac.id && ($0.planned == planned || !$0.repeats && !mac.repeats) }
        // Better a reminder too many than one that is lost: so one in another calendar counts too.
        if let event = same.first(where: { $0.calendar.id == home }) ?? same.first { return event }

        func only(_ found: [MacEvent]) -> MacEvent? { found.count == 1 ? found[0] : nil }
        let alike = events.filter { $0.calendar.id == home && ($0.id == mac.id || $0.shownTitle == title) }
        // Only this day moved.
        if let event = only(alike.filter { $0.planned == planned }) { return event }
        // The series got another time, or another weekday. When there were two, one is gone, and nobody knows which.
        let first = time.days(in: calendar).lowerBound, week = first.startOfWeek(in: calendar)
        if mac.isOnlyOfDay, let event = only(alike.filter { $0.firstDay(in: calendar) == first }) { return event }
        // After its start, only its own series counts: another one with its title is the next training of that week, and not the one that is over.
        let hasStarted = time.hasStarted(at: now, in: calendar), ofWeek = alike.filter { $0.firstDay(in: calendar).startOfWeek(in: calendar) == week }
        if mac.isOnlyOfWeek, let event = only(ofWeek.filter { !hasStarted || $0.id == mac.id }) { return event }
        // It went to another calendar, and got a new ID there.
        return only(events.filter { $0.shownTitle == title && $0.time == time })
    }
}

extension MacEvent {
    fileprivate func firstDay(in calendar: Calendar) -> Day { time.days(in: calendar).lowerBound }
}
