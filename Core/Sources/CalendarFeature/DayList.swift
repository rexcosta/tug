import Shared
import SwiftUI

/// What is on the chosen day, and on the days after it that have something.
struct DayList: View {
    @Environment(CalendarStore.self) private var calendar
    let others: OtherFeatures

    /// The selection is in a view of its own. Here, each click would work out the days again.
    var body: some View { DayRowList(days: calendar.days(with: others.reminders.all), others: others) }
}

private struct DayRowList: View {
    @Environment(CalendarStore.self) private var calendar
    let days: [DayRows]
    let others: OtherFeatures

    var body: some View {
        let text = calendar.text

        List(selection: selection) {
            if calendar.isWaiting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    ListNote("Reading your calendar…")
                }
            }
            ForEach(days) { day in
                Section(text.header(of: day.day)) {
                    if day.items.isEmpty, !calendar.isWaiting { ListNote("No events") }
                    ForEach(day.items) { item in
                        switch item {
                        case .event(let row):
                            EventRow(row: row, text: text, reminders: others.reminders).tag(CalendarStore.Selection.event(row.event.id, on: day.day))
                        case .reminder(let reminder):
                            ReminderRow(reminder: reminder, text: text, others: others).tag(CalendarStore.Selection.reminder(reminder.id))
                        }
                    }
                }
            }
            ListNote("Until \(text.date(calendar.lastDay)). Choose a later day to see more.")
        }
        .safeAreaPadding(.top, 6)
        .contextMenu(forSelectionType: CalendarStore.Selection.self) { rows in
            if let row = rows.first { RowMenu(row: row, calendar: calendar, others: others) }
        } primaryAction: { rows in
            // A double-click. An event is on the right already.
            if case .reminder(let reminder) = page(of: rows.first) { others.show(reminder.subject) }
        }
        // Another day starts at the top.
        .id(calendar.chosenDay)
    }

    /// The right side keeps an event that isn't in the list, such as one of another day. So the list can't select nothing.
    private var selection: Binding<CalendarStore.Selection?> {
        Binding(get: { calendar.selection }, set: { if let row = $0 { calendar.selection = row } })
    }

    private func page(of row: CalendarStore.Selection?) -> CalendarStore.Page? { row.flatMap { calendar.page(of: $0, in: others.reminders.all) } }
}

private struct EventRow: View {
    @Environment(CalendarStore.self) private var calendar
    let row: DayRow
    let text: EventText
    let reminders: any EventReminding

    var body: some View {
        // Without a time when it began on a day before.
        TimeRow(
            time: row.isAllDay ? "all day" : row.start.map(text.clock) ?? "", title: oneLine(row.event.title),
            detail: [text.until(row), row.event.home].compactMap(\.self).joined(separator: ", "), text: text
        ) {
            EventMark(calendar: row.event.calendar, size: 9)
        } extra: {
            ReminderMark(reminders: reminders, id: calendar.subjectID(of: row.event))
        }
    }
}

/// A reminder of Tug. It has the name and the words of the panel.
private struct ReminderRow: View {
    let reminder: Reminder
    let text: EventText
    let others: OtherFeatures

    var body: some View {
        let isUnread = others.reminders.hasGoneOff(reminder) && !reminder.isRead

        TimeRow(
            time: text.clock(reminder.dueAt), title: oneLine(reminder.subject.name(noteTitle: others.noteTitle)),
            detail: reminder.detail(in: text.calendar), text: text
        ) {
            Image(systemName: isUnread ? "alarm.fill" : "alarm")
                .font(.system(size: 10))
                .rowColor(isUnread ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .accessibilityLabel(isUnread ? "Unread reminder" : "Reminder")
        } extra: {
            EmptyView()
        }
    }
}

/// When something is, a mark, and what it is.
private struct TimeRow<Mark: View, Extra: View>: View {
    let time: String
    let title: String
    let detail: String
    let text: EventText
    @ViewBuilder let mark: Mark
    /// At the end of the first line.
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ZStack(alignment: .trailingFirstTextBaseline) {
                // All rows are as wide as the longest time, which depends on the language of the Mac.
                Group {
                    Text("all day")
                    Text(text.longestClock)
                }
                .hidden()
                Text(time).foregroundStyle(.secondary)
            }
            .font(.callout)
            .monospacedDigit()
            .fixedSize()
            mark.frame(width: 9)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                    extra
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .help(title)
        .accessibilityElement(children: .combine)
    }
}

/// For a right-click on a row. The stores are passed in, because a menu has no environment.
private struct RowMenu: View {
    let row: CalendarStore.Selection
    let calendar: CalendarStore
    let others: OtherFeatures

    var body: some View {
        switch calendar.page(of: row, in: others.reminders.all) {
        case .event(let event):
            if event.isFound {
                Menu("Remind Me") { EventReminderTimes(reminders: others.reminders, event: calendar.subject(of: event)) }
                Menu("Run Action") { RunActionItems(target: .event(event, in: calendar.calendar), actions: others.actions) }
            }
            if let own = calendar.own(event) {
                Divider()
                OwnEventButtons(event: own, calendar: calendar)
            }
        case .reminder(let reminder): Button("Show") { others.show(reminder.subject) }
        case nil: EmptyView()
        }
    }
}
