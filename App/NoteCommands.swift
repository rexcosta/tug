import DashboardCore
import SwiftUI

/// The Notes menu of the menu bar.
struct NoteCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let notes: NoteStore

    var body: some Commands {
        CommandMenu("Notes") {
            Button("Show Notes") { openWindow(id: "notes") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Note") {
                notes.add()
                openWindow(id: "notes")
            }
            .keyboardShortcut("n")
        }
    }
}
