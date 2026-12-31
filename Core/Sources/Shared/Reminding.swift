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

/// What the Calendar window needs besides that. An event can have several reminders to come, each with a rule.
@MainActor public protocol EventReminding: Reminding {
    /// The earliest first, with the history.
    var all: [Reminder] { get }
    /// With an entry, the reminders also take its place.
    func add(_ rules: [ReminderRule], to event: ReminderSubject, replacing entry: Reminder.ID?) async
}
