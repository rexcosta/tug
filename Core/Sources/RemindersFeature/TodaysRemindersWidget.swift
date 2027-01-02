import Shared
import SwiftUI

/// "What is due today, and what did I miss?" The unread reminders of any day, and then those that are still to come today.
public struct TodaysRemindersWidget: DashboardWidget {
    let reminders: ReminderStore
    /// The title that a note has now. Nil when the note is gone.
    let noteTitle: (UUID) -> String?
    /// Shows what a reminder is about.
    let show: (ReminderSubject) -> Void

    public init(reminders: ReminderStore, noteTitle: @escaping (UUID) -> String?, show: @escaping (ReminderSubject) -> Void) {
        self.reminders = reminders
        self.noteTitle = noteTitle
        self.show = show
    }

    public var id: String { "reminders.today" }
    public var title: String { "Today’s Reminders" }
    public var symbol: String { "alarm" }
    /// Reminders have only a panel, behind the alarm clock in the toolbar.
    public var windowID: String? { nil }

    public var state: WidgetState { reminders.today.isEmpty ? .empty("No reminders for today.") : .ready }

    public var content: some View { TodaysReminders(reminders: reminders, noteTitle: noteTitle, show: show) }
}

private struct TodaysReminders: View {
    let reminders: ReminderStore
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void

    var body: some View {
        let today = reminders.today

        // Those that the person missed can fill the card, and the next one must not be a surprise.
        WidgetRows(today, keeping: today.first { !reminders.hasGoneOff($0) }?.id) {
            TodaysReminderRow(reminders: reminders, reminder: $0, noteTitle: noteTitle, show: show)
        }
    }
}

private struct TodaysReminderRow: View {
    let reminders: ReminderStore
    let reminder: Reminder
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void

    private var subject: ReminderSubject { reminder.subject }
    private var isMissed: Bool { reminders.hasGoneOff(reminder) }
    /// The day only when it isn't today.
    private var time: String { reminders.isToday(reminder) ? clockTime(reminder.dueAt) : reminderTime(reminder.dueAt) }

    var body: some View {
        let name = subject.name(noteTitle: noteTitle), detail = reminder.detail(in: .current)

        WidgetRow(action: open) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                HStack(spacing: 4) {
                    // Not `ReminderMark`: it knows only the subject, which can also have a reminder that is still to come.
                    if isMissed { Image(systemName: "alarm.fill").imageScale(.small).foregroundStyle(.orange).accessibilityLabel("Unread") }
                    Text("\(time) · \(detail)")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .help("\(name)\n\(detail)")
        // As in the panel.
        .contextMenu {
            if isMissed {
                Button("Mark as Read", action: read)
                Menu("Remind Again") { ReminderTimes(reminders: reminders, subject: subject, replacing: reminder.id) }
            } else {
                Menu("Change") { OtherTimes(reminders: reminders, reminder: reminder) }
                Button("Delete") { Task { await reminders.remove(reminder.id) } }
            }
        }
    }

    private func open() {
        show(subject)
        // One that is still to come would lose its notification.
        if isMissed { read() }
    }

    private func read() { Task { await reminders.setRead(true, reminder.id) } }
}
