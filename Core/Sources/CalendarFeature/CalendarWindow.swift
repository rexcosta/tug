import AppKit
import Combine
import Shared
import SwiftUI

/// A small month, what comes from the chosen day on, and the selected event.
public struct CalendarWindow: View {
    public static let id = "calendar"

    /// Midnight has passed, the Mac is in another time zone, or its weeks start on another day. macOS says so on any thread.
    private static let timeNotices = Publishers.MergeMany(
        [.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification].map { NotificationCenter.default.publisher(for: $0) }
    ).receive(on: DispatchQueue.main)

    let calendar: CalendarStore
    @State private var isChoosing = false

    public init(calendar: CalendarStore) { self.calendar = calendar }

    public var body: some View {
        @Bindable var calendar = calendar

        NavigationSplitView {
            VStack(spacing: 0) {
                MonthView()
                Divider()
                // Before the list, which can be of any height. With a fixed one, the text would make the window higher than the screen.
                if let line = AccessLine(calendar.access) { AccessView(line: line).layoutPriority(1) }
                DayList()
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 520)
        } detail: {
            EventPage()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Calendar")
        .navigationSubtitle(calendar.text.month(of: calendar.chosenDay))
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(calendar)
        .task(id: calendar.readTrigger) { await calendar.read() }
        .task { await calendar.followChanges() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in calendar.cameToFront() }
        .onReceive(Self.timeNotices) { _ in calendar.timeChanged() }
        .onDisappear { calendar.leave() }
        .sheet(item: $calendar.editing) { EventSheet(draft: $0) }
        .confirmationDialog(
            "Delete “\(calendar.deleting?.title ?? "")”?",
            isPresented: Binding(get: { calendar.deleting != nil }, set: { if !$0 { calendar.deleting = nil } }), presenting: calendar.deleting
        ) { event in
            Button("Delete", role: .destructive) { calendar.delete(event.id) }
            Button("Cancel", role: .cancel) {}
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
