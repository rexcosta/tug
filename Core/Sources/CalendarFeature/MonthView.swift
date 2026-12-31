import Shared
import SwiftUI

/// The month of the chosen day. A click on a day chooses it.
struct MonthView: View {
    @Environment(CalendarStore.self) private var calendar
    let reminders: any EventReminding

    var body: some View {
        let month = calendar.month, marks = calendar.marks(with: reminders.all)

        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(calendar.text.month(of: calendar.chosenDay)).font(.headline)
                Spacer()
                Button { calendar.move(months: -1) } label: { Image(systemName: "chevron.left").frame(width: 20, height: 20) }
                    .help("The month before")
                    .accessibilityLabel("Previous Month")
                Button("Today") { calendar.goToToday() }
                    .disabled(calendar.chosenDay == calendar.today)
                    .help("Go to today")
                Button { calendar.move(months: 1) } label: { Image(systemName: "chevron.right").frame(width: 20, height: 20) }
                    .help("The month after")
                    .accessibilityLabel("Next Month")
            }
            .buttonStyle(.borderless)
            .padding(.leading, 8)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(letters.enumerated()), id: \.offset) { Text($0.element).font(.caption).frame(maxWidth: .infinity) }
                }
                .foregroundStyle(.secondary)
                // Each day says its weekday.
                .accessibilityHidden(true)
                ForEach(month.weeks, id: \.first) { week in
                    GridRow {
                        ForEach(week, id: \.self) { day in
                            DayButton(day: day, marks: marks[day], isInMonth: day.month == calendar.chosenDay.month)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// "M", "T", "W" and so on, from the first day of the week on.
    private var letters: [String] {
        let letters = calendar.calendar.veryShortStandaloneWeekdaySymbols, first = calendar.calendar.firstWeekday - 1
        return Array(letters[first...] + letters[..<first])
    }
}

private struct DayButton: View {
    @Environment(CalendarStore.self) private var calendar
    let day: Day
    let marks: DayMarks?
    let isInMonth: Bool
    @State private var isPointedAt = false

    /// More would not fit below a day.
    private static let mostDots = 4

    var body: some View {
        let isToday = day == calendar.today, isChosen = day == calendar.chosenDay

        Button { calendar.choose(day) } label: {
            VStack(spacing: 3) {
                Text(String(day.day))
                    .monospacedDigit()
                    .fontWeight(isToday || isChosen ? .semibold : .regular)
                    .rowColor(isToday ? AnyShapeStyle(.tint) : isInMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                HStack(spacing: 2) {
                    ForEach((marks?.calendars ?? []).prefix(Self.mostDots)) { EventMark(calendar: $0, size: 5) }
                    if marks?.hasOwn == true { EventMark(calendar: nil, size: 5) }
                    if marks.map({ $0.reminders > 0 }) == true { Circle().frame(width: 5, height: 5).rowColor(.secondary) }
                }
                .frame(height: 5)
                .opacity(isInMonth ? 1 : 0.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary.opacity(isPointedAt ? 1 : 0)), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // As in a selected row: what is on the accent color can only be white.
        .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .environment(\.backgroundProminence, isChosen ? .increased : .standard)
        .onHover { isPointedAt = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// "Wednesday 20 January, 2 events, 1 reminder"
    private var label: String {
        let counts = [(marks?.count ?? 0, "event"), (marks?.reminders ?? 0, "reminder")].filter { $0.0 > 0 }
        return ([calendar.text.header(of: day)] + counts.map { "\($0) \($1)\($0 == 1 ? "" : "s")" }).joined(separator: ", ")
    }
}

/// A dot in the color of a calendar, or a ring for what is only in Tug.
struct EventMark: View {
    /// Nil for what is only in Tug.
    let calendar: MacCalendarInfo?
    let size: CGFloat

    var body: some View {
        Group {
            if let calendar { Circle().rowColor(calendar.color) } else { Circle().strokeBorder(lineWidth: size > 6 ? 2 : 1.2).rowColor(.teal) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
