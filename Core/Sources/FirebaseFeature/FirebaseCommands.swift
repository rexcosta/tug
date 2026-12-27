import SwiftUI

/// The Firebase menu of the menu bar.
public struct FirebaseCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let firebase: FirebaseStore

    public init(firebase: FirebaseStore) { self.firebase = firebase }

    public var body: some Commands {
        CommandMenu("Firebase") {
            Button("Show Firebase") { openWindow(id: FirebaseWindow.id) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            OpenProjectButton(project: firebase.selectedProject)
        }
    }
}
