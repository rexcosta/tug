import Foundation
import Observation
import Shared
import TestSupport
@testable import CalendarFeature

/// Keeps reminders for the calendar, and what it says about their events. It is 14 January 2027, 14:20 in Lisbon.
@MainActor @Observable final class FakeReminders: EventReminding {
    /// An event that the person saved in the sheet.
    struct Saved: Equatable {
        var event: ReminderSubject
        var rules: [ReminderRule] = []
        var gone: Set<Reminder.ID> = []
        /// When the sheet opened.
        var openedAt = at("2027-01-14T14:20:00Z")
    }

    private var kept: [Reminder] = []
    /// How often someone asked for all of them.
    @ObservationIgnored private(set) var looks = 0
    /// What came of each look at the Calendar app.
    private(set) var fates: [[ReminderSubject.ID: EventFate]] = []
    private(set) var saves: [Saved] = []
    var now = at("2027-01-14T14:20:00Z")

    var all: [Reminder] {
        get {
            looks += 1
            return kept
        }
        set { kept = newValue }
    }

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { kept.first { $0.subject.id == id && !hasGoneOff($0) } }
    func unread(for id: ReminderSubject.ID) -> Reminder? { kept.first { $0.subject.id == id && hasGoneOff($0) && !$0.isRead } }
    func hasGoneOff(_ reminder: Reminder) -> Bool { reminder.isDue(at: now) }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func customizeRule(for event: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async { kept.removeAll { $0.id == id } }
    func removeAll(of subjects: Set<ReminderSubject.ID>) async { kept.removeAll { subjects.contains($0.subject.id) } }

    func date(of rule: ReminderRule, for time: EventTime) -> Date? {
        let date = rule.date(for: time, in: calendar())
        return date > now ? date : nil
    }

    func add(_ rules: [ReminderRule], to event: ReminderSubject, replacing entry: Reminder.ID?) async {
        kept = kept.filter { $0.id != entry } + rules.map { Reminder(subject: event, dueAt: $0.date(for: event.event!.time, in: calendar()), rule: $0) }
    }

    func save(_ event: ReminderSubject, adding rules: [ReminderRule], deleting gone: Set<Reminder.ID>, openedAt: Date) async {
        saves.append(Saved(event: event, rules: rules, gone: gone, openedAt: openedAt))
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
