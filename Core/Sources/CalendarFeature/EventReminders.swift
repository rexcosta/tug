import Shared
import SwiftUI

/// The reminders of an event on the right side: those to come, and those that went off until they leave the history.
struct EventReminders: View {
    @Environment(CalendarStore.self) private var calendar
    let event: CalendarEvent
    let others: OtherFeatures

    var body: some View {
        let reminders = others.reminders, subject = calendar.subject(of: event), all = reminders.all.filter { $0.subject.id == subject.id }

        // While Tug can't find the event, nobody could say what becomes of a new one.
        if event.isFound || !all.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Text("Reminders").font(.headline)
                    if event.isFound { Menu("Add Reminder") { EventReminderTimes(reminders: reminders, event: subject) }.fixedSize() }
                }
                if !all.isEmpty {
                    ReminderGrid {
                        ForEach(all) { reminder in
                            ReminderLine(title: reminder.title, time: others.when(reminder, in: calendar.text)) {
                                Task { await reminders.remove(reminder.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The reminders of an event in its sheet, as they are once the person saves it.
struct DraftReminders: View {
    @Environment(CalendarStore.self) private var calendar
    @Binding var draft: EventDraft
    let reminders: any EventReminding

    /// With more, they scroll. Else the sheet could be higher than the screen.
    private static let mostRows = 5

    var body: some View {
        let rows = calendar.reminders(of: draft, in: reminders)

        VStack(alignment: .leading, spacing: 8) {
            // It comes first, so that it stays where it is.
            Menu("Add Reminder") { DraftReminderTimes(draft: $draft, reminders: reminders) }.fixedSize()
            if rows.count > Self.mostRows {
                ScrollView { lines(rows).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 124)
            } else if !rows.isEmpty {
                lines(rows)
            }
            ForEach($draft.added) { $new in
                if new.isCustom {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        RuleFields(draft: $new.rule) { reminders.date(of: $0, for: draft.event.time).map { calendar.text.moment($0) } }
                        DeleteButton(title: "of your own") { draft.delete(.new(new.id)) }
                    }
                }
            }
        }
    }

    private func lines(_ rows: [EventDraft.ReminderRow]) -> some View {
        ReminderGrid {
            ForEach(rows) { row in
                ReminderLine(title: row.title, time: row.isOver ? "already over" : calendar.text.moment(row.date)) { draft.delete(row.id) }
            }
        }
    }
}

/// The times that the sheet offers. What is there already is off, as is what would be over.
struct DraftReminderTimes: View {
    @Environment(CalendarStore.self) private var calendar
    @Binding var draft: EventDraft
    let reminders: any EventReminding

    var body: some View {
        let time = draft.event.time, taken = Set(calendar.reminders(of: draft, in: reminders).map(\.date))
        RuleTimes(
            time: time, isOff: { rule in reminders.date(of: rule, for: time).map(taken.contains) ?? true }, choose: { draft.add($0) },
            customize: { draft.addCustom() }
        )
    }
}

// MARK: - A line

private struct ReminderGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View { Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) { content } }
}

/// "10 minutes before", when that is, and a button that deletes it.
private struct ReminderLine: View {
    let title: String
    let time: String
    let delete: () -> Void

    var body: some View {
        GridRow {
            Text(title)
            Text(time).foregroundStyle(.secondary)
            DeleteButton(title: title, delete: delete)
        }
        .lineLimit(1)
    }
}

private struct DeleteButton: View {
    /// Of the reminder.
    let title: String
    let delete: () -> Void

    var body: some View {
        Button(action: delete) { Image(systemName: "trash") }
            .buttonStyle(.borderless)
            .help("Delete this reminder")
            .accessibilityLabel("Delete the reminder \(title)")
    }
}

// MARK: - Words

extension OtherFeatures {
    /// "Today at 15:50", or "was today at 09:00" for one that went off.
    @MainActor func when(_ reminder: Reminder, in text: EventText) -> String {
        if reminder.stoppedAt != nil { return Reminder.notInCalendar }
        return reminders.hasGoneOff(reminder) ? "was \(text.moment(reminder.dueAt, inSentence: true))" : text.moment(reminder.dueAt)
    }
}

extension Reminder {
    /// Which one of its event it is. When it was put off, its time says so.
    fileprivate var title: String { subject.event.flatMap { event in rule?.title(for: event.time) } ?? "Reminder" }
}

/// What the person should know before the event goes. Nil without reminders.
@MainActor func whatGoes(with event: OwnEvent, _ reminders: any EventReminding) -> String? {
    let id = ReminderSubject.id(ofEvent: event.id)
    return switch reminders.all.count(where: { $0.subject.id == id }) {
    case 0: nil
    case 1: "Its reminder goes too."
    case let count: "Its \(count) reminders go too."
    }
}
