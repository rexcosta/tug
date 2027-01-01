import Foundation

/// What a window needs to show and set reminders about its items.
@MainActor public protocol Reminding: AnyObject {
    func upcoming(for id: ReminderSubject.ID) -> Reminder?
    func unread(for id: ReminderSubject.ID) -> Reminder?
    /// With an entry of the history, the reminder also takes the place of that entry.
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async
    /// Opens the sheet for a time of the person's own.
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?)
    func remove(_ id: Reminder.ID) async
}

/// What Tug knows of the event of a reminder, after a look at the Calendar app.
public enum EventFate: Equatable, Sendable {
    /// As it is now, maybe with another ID.
    case found(ReminderSubject)
    /// Its calendar is there, but the event isn't.
    case missing
    /// Its calendar is gone, so nobody knows.
    case unknown
}

/// What the Calendar window needs besides that. An event can have several reminders to come, each with a rule.
@MainActor public protocol EventReminding: Reminding {
    /// The earliest first, with the history.
    var all: [Reminder] { get }
    /// Whether it is part of the history.
    func hasGoneOff(_ reminder: Reminder) -> Bool
    /// When a reminder with this rule comes. Nil when that is over.
    func date(of rule: ReminderRule, for time: EventTime) -> Date?
    /// With an entry, the reminders also take its place.
    func add(_ rules: [ReminderRule], to event: ReminderSubject, replacing entry: Reminder.ID?) async
    /// Opens the sheet for a rule of the person's own.
    func customizeRule(for event: ReminderSubject, replacing entry: Reminder.ID?)
    /// The reminders of these events follow what became of them.
    func apply(_ fates: [ReminderSubject.ID: EventFate]) async
    /// The person changed an event that is only in Tug, and has seen in the sheet what that does to its reminders. They may have missed what has
    /// passed since it opened: a reminder that moved is unread then, and a new one can't be set anymore.
    func save(_ event: ReminderSubject, adding rules: [ReminderRule], deleting gone: Set<Reminder.ID>, openedAt: Date) async
    /// To come and in the history, also in macOS.
    func removeAll(of subjects: Set<ReminderSubject.ID>) async
}
