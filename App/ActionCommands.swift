import DashboardCore
import SwiftUI

/// The Actions menu of the menu bar.
struct ActionCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let actions: ActionStore

    var body: some Commands {
        CommandMenu("Actions") {
            Button("Show Actions") { openWindow(id: "actions") }
                .keyboardShortcut("a", modifiers: [.command, .shift])
        }
    }
}
