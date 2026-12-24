import SwiftUI

/// The Cleanup menu of the menu bar.
struct CleanupCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandMenu("Cleanup") {
            Button("Show Cleanup") { openWindow(id: "cleanup") }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Choose What Tug May Clean…") { openSettings() }
        }
    }
}
