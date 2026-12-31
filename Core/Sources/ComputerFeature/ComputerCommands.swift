import SwiftUI

/// The Computer menu of the menu bar.
public struct ComputerCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some Commands {
        CommandMenu("Computer") {
            Button("Show Computer") { openWindow(id: ComputerWindow.id) }
                // ⇧⌘C is the Calendar's.
                .keyboardShortcut("c", modifiers: [.command, .option])
        }
    }
}
