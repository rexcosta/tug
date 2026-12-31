import Foundation
import Shared
import TestSupport
@testable import CalendarFeature

/// Keeps reminders for the calendar, and what it says about their events.
@MainActor final class FakeReminders: EventReminding {
    private var kept: [Reminder] = []
    /// How often someone asked for all of them.
    private(set) var looks = 0
    /// What came of each look at the Calendar app.
    private(set) var fates: [[ReminderSubject.ID: EventFate]] = []

    var all: [Reminder] {
        get {
            looks += 1
            return kept
        }
        set { kept = newValue }
    }

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { kept.first { $0.subject.id == id } }
    func unread(for id: ReminderSubject.ID) -> Reminder? { nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func customizeRule(for event: ReminderSubject, replacing entry: Reminder.ID?) {}
    func date(of rule: ReminderRule, for time: EventTime) -> Date? { rule.date(for: time, in: calendar()) }
    func remove(_ id: Reminder.ID) async { kept.removeAll { $0.id == id } }
    func removeAll(of subjects: Set<ReminderSubject.ID>) async { kept.removeAll { subjects.contains($0.subject.id) } }

    func add(_ rules: [ReminderRule], to event: ReminderSubject, replacing entry: Reminder.ID?) async {
        kept = kept.filter { $0.id != entry } + rules.map { Reminder(subject: event, dueAt: $0.date(for: event.event!.time, in: calendar()), rule: $0) }
    }

    func save(_ event: ReminderSubject, adding rules: [ReminderRule], deleting gone: Set<Reminder.ID>) async {
        kept.removeAll { gone.contains($0.id) }
        await add(rules, to: event, replacing: nil)
    }

    func apply(_ fates: [ReminderSubject.ID: EventFate]) async {
        self.fates.append(fates)
        kept = kept.map { reminder in
            var reminder = reminder
            if case .found(let event) = fates[reminder.subject.id] { reminder.subject = event }
            return reminder
        }
    }
}
