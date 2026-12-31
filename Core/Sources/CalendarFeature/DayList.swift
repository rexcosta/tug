import Shared
import SwiftUI

/// What is on the chosen day, and on the days after it that have something.
struct DayList: View {
    @Environment(CalendarStore.self) private var calendar
    let reminders: any EventReminding

    var body: some View {
        let text = calendar.text

        List(selection: selection) {
            if calendar.isWaiting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    ListNote("Reading your calendar…")
                }
            }
            ForEach(calendar.days) { day in
                Section(text.header(of: day.day)) {
                    if day.rows.isEmpty, !calendar.isWaiting { ListNote("No events") }
                    ForEach(day.rows, id: \.event.id) { row in
                        EventRow(row: row, text: text, reminders: reminders)
                            .tag(CalendarStore.Selection.event(row.event.id, on: day.day))
                    }
                }
            }
            ListNote("Until \(text.date(calendar.lastDay)). Choose a later day to see more.")
        }
        .safeAreaPadding(.top, 6)
        // Another day starts at the top.
        .id(calendar.chosenDay)
    }

    /// The right side keeps an event that isn't in the list, such as one of another day. So the list can't select nothing.
    private var selection: Binding<CalendarStore.Selection?> {
        Binding(get: { calendar.selection }, set: { if let row = $0 { calendar.selection = row } })
    }
}

private struct EventRow: View {
    @Environment(CalendarStore.self) private var calendar
    let row: DayRow
    let text: EventText
    let reminders: any EventReminding

    var body: some View {
        let subject = calendar.subject(of: row.event)

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ZStack(alignment: .trailingFirstTextBaseline) {
                // All rows are as wide as the longest time, which depends on the language of the Mac.
                Group {
                    Text("all day")
                    Text(text.longestClock)
                }
                .hidden()
                // Empty when it began on a day before.
                Text(row.isAllDay ? "all day" : row.start.map(text.clock) ?? "").foregroundStyle(.secondary)
            }
            .font(.callout)
            .monospacedDigit()
            .fixedSize()
            EventMark(calendar: row.event.calendar, size: 9)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(oneLine(row.event.title)).lineLimit(1)
                    Spacer(minLength: 0)
                    ReminderMark(reminders: reminders, id: subject.id)
                }
                Text([text.until(row), row.event.home].compactMap(\.self).joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .help(row.event.title)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Menu { EventReminderTimes(reminders: reminders, event: subject) } label: { Label("Remind Me", systemImage: "alarm") }
            if let own = calendar.own(row.event) {
                Divider()
                OwnEventButtons(event: own, calendar: calendar)
            }
        }
    }
}
