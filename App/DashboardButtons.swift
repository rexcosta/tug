import ActionsFeature
import CalendarFeature
import CleanupFeature
import ComputerFeature
import EmulatorsFeature
import FirebaseFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import SessionsFeature
import SwiftUI

/// The buttons of the features in the toolbar of the main window.
struct DashboardButtons: ToolbarContent {
    let news: NewsStore
    let emulators: EmulatorStore
    let reminders: RemindersButton

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "GitHub", symbol: "arrow.triangle.pull", key: "G", id: GitHubWindow.id) }
        ToolbarItem(placement: .primaryAction) { NewsButton(news: news) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Notes", symbol: "note.text", key: "N", id: NotesWindow.id) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Calendar", symbol: "calendar", key: "C", id: CalendarWindow.id) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Cleanup", symbol: "internaldrive", key: "K", id: CleanupWindow.id) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Firebase", symbol: "flame", key: "F", id: FirebaseWindow.id) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Jira", symbol: "checklist", key: "J", id: JiraWindow.id) }
        ToolbarItem(placement: .primaryAction) { EmulatorsButton(emulators: emulators) }
        ToolbarItem(placement: .primaryAction) {
            WindowButton(title: "Computer", symbol: "desktopcomputer", key: "C", keys: "⌥⌘C", id: ComputerWindow.id)
        }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Claude Sessions", symbol: "asterisk", key: "L", id: SessionsWindow.id) }
        ToolbarItem(placement: .primaryAction) { WindowButton(title: "Actions", symbol: "terminal", key: "A", id: ActionsWindow.id) }
        ToolbarItem(placement: .primaryAction) { reminders }
    }
}

/// Opens a window. Its menu has the shortcut, and this only names it.
private struct WindowButton: View {
    @Environment(\.openWindow) private var openWindow
    let title: String
    let symbol: String
    let key: String
    /// The whole shortcut, for a window whose letter another window has with Shift.
    var keys: String?
    let id: String

    var body: some View {
        Button { openWindow(id: id) } label: { Label(title, systemImage: symbol) }
            .help("\(title) (\(keys ?? "⇧⌘\(key)"))")
    }
}
