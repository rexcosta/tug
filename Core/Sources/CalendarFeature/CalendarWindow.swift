import AppKit
import Shared
import SwiftUI

/// A small month, what comes from the chosen day on, and the selected event.
public struct CalendarWindow: View {
    public static let id = "calendar"

    let calendar: CalendarStore
    let others: OtherFeatures
    @State private var isChoosing = false

    /// `noteTitle`: the title that a note has now, or nil when it is gone. `show` does what a click on a reminder in the panel does.
    public init(
        calendar: CalendarStore, reminders: any EventReminding, actions: any ActionRunning, noteTitle: @escaping (UUID) -> String?,
        show: @escaping (ReminderSubject) -> Void
    ) {
        self.calendar = calendar
        others = OtherFeatures(reminders: reminders, actions: actions, noteTitle: noteTitle, show: show)
    }

    public var body: some View {
        @Bindable var calendar = calendar
        let reminders = others.reminders

        NavigationSplitView {
            VStack(spacing: 0) {
                MonthView(reminders: reminders)
                Divider()
                // Before the list, which can be of any height. With a fixed one, a text would make the window higher than the screen.
                if let line = AccessLine(calendar.access) { AccessView(line: line).layoutPriority(1) }
                DayList(others: others)
                if calendar.unreadableCount > 0 {
                    Divider()
                    UnreadableLine(calendar.unreadableCount, "event", in: CalendarStore.eventPath)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 520)
        } detail: {
            EventPage(others: others)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Calendar")
        .navigationSubtitle(calendar.text.month(of: calendar.chosenDay))
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(calendar)
        .onAppear { calendar.lookAtTheDay() }
        .task(id: calendar.readTrigger) { await calendar.read() }
        .onChange(of: followed) { calendar.lookAgain() }
        .onChange(of: reminders.all) { old, new in calendar.remindersChanged(from: old, to: new) }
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
                Toggle(isOn: $calendar.showsReminders) { Label("Reminders", systemImage: "alarm") }
                    .help(calendar.showsReminders ? "Hide the reminders of Tug" : "Show the reminders of Tug")
            }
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

    /// The events of the Calendar app that have reminders, as those know them. After a new one, Tug looks for them at once.
    private var followed: Set<ReminderSubject> { Set(others.reminders.all.map(\.subject).filter { $0.event?.mac != nil }) }
}

/// What the window gets from other features.
struct OtherFeatures {
    let reminders: any EventReminding
    let actions: any ActionRunning
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void
}

/// What the window and the widget say while Tug can't see the Calendar app. Nil with full access.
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

extension CalendarStore {
    private static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")

    /// For the button of an `AccessLine`. macOS asks only once. After that, only System Settings can change it.
    func changeAccess() {
        if access == .notAsked {
            Task { await requestAccess() }
        } else if let settings = Self.settings {
            NSWorkspace.shared.open(settings)
        }
    }
}

private struct AccessView: View {
    @Environment(CalendarStore.self) private var calendar
    let line: AccessLine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(line.text)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let button = line.button { Button(button) { calendar.changeAccess() } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        Divider()
    }
}
