import SwiftUI

/// The Claude menu of the menu bar.
public struct SessionCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some Commands {
        CommandMenu("Claude") {
            Button("Show Claude Sessions") { openWindow(id: SessionsWindow.id) }
                // ⇧⌘C is the Calendar's.
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }
}
