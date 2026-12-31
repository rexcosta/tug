import Foundation
import Shared

extension Reminder {
    /// What the notification of an event says when it comes. Off its rule, "in 10 minutes" or "a month ago" isn't true any more.
    func text(of event: ReminderSubject.Event, in calendar: Calendar) -> String {
        let words = EventText(today: Day(dueAt, in: calendar), calendar: calendar), days = event.time.days(in: calendar)
        let first = words.date(days.lowerBound), last = words.date(days.upperBound)

        if let rule, rule.side == .after, rule.amount > 0 {
            return isOffRule ? "You did this on \(last)" : "You did this \(rule.howLongAgo) ago, on \(last)"
        }
        guard case .moments(let start, let end) = event.time else { return first == last ? "\(first), all day" : "\(first) – \(last), all day" }
        guard let rule, !isOffRule else {
            if rule?.side == .after { return "You did this on \(last)" }
            return "\(start < dueAt ? "Started" : "Starts") on \(first) at \(words.clock(start))"
        }
        if rule.side == .after { return "Ends now, at \(words.clock(end))" }
        if rule.amount == 0 { return "Starts now, at \(words.clock(start))" }
        return rule.unit < .days ? "Starts in \(rule.length), at \(words.clock(start))" : "Starts on \(first) at \(words.clock(start))"
    }
}

extension ReminderRule {
    /// "a month", "an hour", "3 days"
    fileprivate var howLongAgo: String { amount == 1 ? "\(unit == .hours ? "an" : "a") \(unit.one)" : length }
}
