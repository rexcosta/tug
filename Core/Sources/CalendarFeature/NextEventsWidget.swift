import Shared
import SwiftUI

/// "What comes next?" The events of the next 60 days, those of the Calendar app and those that are only in Tug.
public struct NextEventsWidget: DashboardWidget {
    let calendar: CalendarStore
    let reminders: any EventReminding
    let actions: any ActionRunning

    public init(calendar: CalendarStore, reminders: any EventReminding, actions: any ActionRunning) {
        self.calendar = calendar
        self.reminders = reminders
        self.actions = actions
    }

    public var id: String { "calendar.next" }
    public var title: String { "Next Events" }
    public var symbol: String { "calendar" }
    public var windowID: String? { CalendarWindow.id }

    public var state: WidgetState {
        guard calendar.knowsNext else { return .loading }
        if !calendar.next.isEmpty { return .ready }
        guard let line = AccessLine(calendar.access) else { return .empty("No events in the next \(CalendarStore.length) days.") }
        return line.button.map { .needsSetup(line.text, button: $0) } ?? .empty(line.text)
    }

    public var content: some View { NextEvents(calendar: calendar, reminders: reminders, actions: actions) }

    /// What changes in the Calendar app shows at once. This is for the events that are over.
    public var refreshInterval: Duration? { .seconds(60) }
    public func refresh() async { await calendar.lookAhead() }
    public var isQuick: Bool { true }
    public func setUp() { calendar.changeAccess() }
}

private struct NextEvents: View {
    let calendar: CalendarStore
    let reminders: any EventReminding
    let actions: any ActionRunning

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetRows(calendar.next) { NextEventRow(event: $0, calendar: calendar, reminders: reminders, actions: actions) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Else these would look like all there is.
            if let line = AccessLine(calendar.access) {
                HStack(spacing: 8) {
                    Text("Only events from Tug").foregroundStyle(.secondary).lineLimit(1).help(line.text)
                    Spacer(minLength: 0)
                    if let button = line.button { Button(button) { calendar.changeAccess() } }
                }
            }
        }
    }
}

/// An event: its title, and under it when it is and in which calendar.
private struct NextEventRow: View {
    @Environment(\.widgetWindow) private var window
    let event: CalendarEvent
    let calendar: CalendarStore
    let reminders: any EventReminding
    let actions: any ActionRunning

    var body: some View {
        let title = oneLine(event.title), detail = "\(calendar.text.when(event.time)) · \(event.home)"

        WidgetRow {
            calendar.show(next: event)
            window?.open()
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(title)
                    Spacer(minLength: 0)
                    ReminderMark(reminders: reminders, id: calendar.subjectID(of: event))
                }
                HStack(spacing: 5) {
                    EventMark(calendar: event.calendar, size: 8)
                    Text(detail)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .help("\(title)\n\(detail)")
        }
        .contextMenu { NextEventMenu(event: event, calendar: calendar, reminders: reminders, actions: actions) }
    }
}

/// The same as in the list of the window. A view of its own, because what a reminder keeps of its event depends on the others of that week: here,
/// Tug works it out only for an open menu.
private struct NextEventMenu: View {
    let event: CalendarEvent
    let calendar: CalendarStore
    let reminders: any EventReminding
    let actions: any ActionRunning

    var body: some View {
        Menu("Remind Me") { EventReminderTimes(reminders: reminders, event: calendar.subject(ofNext: event)) }
        Menu("Run Action") { RunActionItems(target: .event(event, in: calendar.calendar), actions: actions) }
    }
}
