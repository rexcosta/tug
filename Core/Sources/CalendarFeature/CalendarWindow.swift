import AppKit
import Shared
import SwiftUI

/// A small month, what comes from the chosen day on, and the selected event.
public struct CalendarWindow: View {
    public static let id = "calendar"

    let calendar: CalendarStore
    let reminders: any EventReminding
    @State private var isChoosing = false

    public init(calendar: CalendarStore, reminders: any EventReminding) {
        self.calendar = calendar
        self.reminders = reminders
    }

    public var body: some View {
        @Bindable var calendar = calendar

        NavigationSplitView {
            VStack(spacing: 0) {
                MonthView()
                Divider()
                // Before the list, which can be of any height. With a fixed one, the text would make the window higher than the screen.
                if let line = AccessLine(calendar.access) { AccessView(line: line).layoutPriority(1) }
                DayList(reminders: reminders)
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 520)
        } detail: {
            EventPage(reminders: reminders)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Calendar")
        .navigationSubtitle(calendar.text.month(of: calendar.chosenDay))
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(calendar)
        .onAppear { calendar.lookAtTheDay() }
        .task(id: calendar.readTrigger) { await calendar.read() }
        .onChange(of: followed) { calendar.lookAgain() }
        .onDisappear { calendar.leave() }
        .sheet(item: $calendar.editing) { EventSheet(draft: $0, reminders: reminders) }
        .confirmationDialog(
            "Delete “\(calendar.deleting?.title ?? "")”?",
            isPresented: Binding(get: { calendar.deleting != nil }, set: { if !$0 { calendar.deleting = nil } }), presenting: calendar.deleting
        ) { event in
            Button("Delete", role: .destructive) { Task { await calendar.delete(event, telling: reminders) } }
            Button("Cancel", role: .cancel) {}
        } message: { event in
            if let text = whatGoes(with: event, reminders) { Text(text) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isChoosing = true } label: {
                    // Filled while something is hidden: else an event would seem to be missing.
                    Label("Calendars", systemImage: "line.3.horizontal.decrease.circle\(calendar.hidesSomething ? ".fill" : "")")
                }
                .help("Choose which calendars show")
                .popover(isPresented: $isChoosing, arrowEdge: .bottom) { CalendarChooser(calendar: calendar) }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { calendar.newEvent() } label: { Label("New Event", systemImage: "plus") }
                    .help("New event on the chosen day, only in Tug")
            }
        }
        // Last, so that the sheet has it too.
        .environment(calendar)
    }

    /// The events of the Calendar app that have reminders. Tug looks for a new one at once.
    private var followed: Set<ReminderSubject.ID> { Set(reminders.all.map(\.subject).filter { $0.event?.mac != nil }.map(\.id)) }
}

/// What the window says while Tug can't see the Calendar app. Nil with full access.
struct AccessLine: Equatable {
    let text: String
    /// Nil when the person can't change it.
    let button: String?

    init?(_ access: CalendarAccess) {
        switch access {
        case .notAsked: (text, button) = ("Tug can show the events of your Calendar app here, and never changes them.", "Allow Access…")
        case .refused: (text, button) = ("Tug can’t see your Calendar events.", "Open System Settings")
        case .restricted: (text, button) = ("Tug can’t see your Calendar events.", nil)
        case .full: return nil
        }
    }
}

private struct AccessView: View {
    @Environment(CalendarStore.self) private var calendar
    let line: AccessLine

    private static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(line.text)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let button = line.button { Button(button) { change() } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        Divider()
    }

    /// macOS asks only once. After that, only System Settings can change it.
    private func change() {
        if calendar.access == .notAsked {
            Task { await calendar.requestAccess() }
        } else if let settings = Self.settings {
            NSWorkspace.shared.open(settings)
        }
    }
}
