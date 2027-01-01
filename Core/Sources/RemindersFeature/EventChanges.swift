import Foundation
import Shared

extension Reminder {
    /// So soon comes one whose time is over because its event is sooner than expected.
    private static let atOnce: TimeInterval = 5
    /// How long an event has to be missing after its start before its reminders go. An account that syncs again looks as if all its events were
    /// deleted.
    private static let timeToComeBack: TimeInterval = 60 * 60

    /// What becomes of it when Tug has looked for its event. Nil: it goes.
    func after(_ fate: EventFate, at now: Date, in calendar: Calendar) -> Reminder? {
        switch fate {
        case .found(let event): following(event, at: now.inWholeSeconds, in: calendar)
        case .missing: withoutEvent(at: now.inWholeSeconds, in: calendar)
        case .unknown: self
        }
    }

    private func following(_ event: ReminderSubject, at now: Date, in calendar: Calendar) -> Reminder {
        var new = self
        (new.subject, new.stoppedAt) = (event, nil)
        guard let rule, let time = event.event?.time else { return new }

        // In another time zone, a whole day hasn't moved, but its reminders have.
        let due = rule.date(for: time, in: calendar), hasMoved = time != subject.event?.time
        let hasGoneOff = isDue(at: now), isPutOff = isOffRule && dueAt > now
        // Two for one moment are a second apart. So the time of its rule can be over while it is still to come. Time zones are further apart.
        let isNext = dueAt > now && dueAt < due + 60
        if due > now, hasMoved || !hasGoneOff && !isPutOff {
            (new.dueAt, new.isRead, new.isOffRule) = (due, false, false)
        } else if !hasGoneOff, !isPutOff, !isNext {
            // After the start it is too late for a sound: it goes to the history, and is unread there.
            let isTooLate = hasMoved && time.hasStarted(at: now, in: calendar)
            (new.dueAt, new.isRead, new.isOffRule) = (isTooLate ? now : now + Self.atOnce, false, true)
        }
        return new
    }

    /// Before its start, the event may still come back. One that goes away later did happen, and its reminders have all that they need.
    private func withoutEvent(at now: Date, in calendar: Calendar) -> Reminder? {
        guard let event = subject.event else { return self }
        var new = self
        if !event.time.hasStarted(at: now, in: calendar) {
            if stoppedAt == nil, !isDue(at: now) { new.stoppedAt = now }
        } else if let stoppedAt {
            // The hour begins with the first look after the start: until then, the Mac may have slept.
            if !event.time.hasStarted(at: stoppedAt, in: calendar) {
                new.stoppedAt = now
            } else if stoppedAt + Self.timeToComeBack <= now {
                return nil
            }
        }
        return new
    }
}
