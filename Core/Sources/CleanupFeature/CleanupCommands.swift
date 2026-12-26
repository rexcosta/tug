import SwiftUI

/// The Cleanup menu of the menu bar.
public struct CleanupCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    public init() {}

    public var body: some Commands {
        CommandMenu("Cleanup") {
            Button("Show Cleanup") { openWindow(id: CleanupWindow.id) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Choose What Tug May Clean…") { openSettings() }
        }
    }
}
