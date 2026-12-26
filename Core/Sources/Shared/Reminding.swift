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
