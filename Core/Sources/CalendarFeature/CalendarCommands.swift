import Shared
import SwiftUI

/// The Calendar menu of the menu bar.
public struct CalendarCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let calendar: CalendarStore
    let actions: any ActionRunning

    public init(calendar: CalendarStore, actions: any ActionRunning) {
        self.calendar = calendar
        self.actions = actions
    }

    public var body: some Commands {
        CommandMenu("Calendar") {
            Button("Show Calendar") { openWindow(id: CalendarWindow.id) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("New Event…") {
                openWindow(id: CalendarWindow.id)
                calendar.newEvent()
            }
            .disabled(calendar.editing != nil)
            Button("Go to Today") {
                openWindow(id: CalendarWindow.id)
                calendar.goToToday()
            }
            Divider()
            ShowRemindersToggle(calendar: calendar)
            Divider()
            Button("Choose Folder for Actions…") { Task { await actions.chooseFolder(for: .events) } }
        }
    }
}

private struct ShowRemindersToggle: View {
    @Bindable var calendar: CalendarStore

    var body: some View { Toggle("Show Reminders", isOn: $calendar.showsReminders) }
}
