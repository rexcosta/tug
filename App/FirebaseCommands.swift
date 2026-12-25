import DashboardCore
import SwiftUI

/// The Firebase menu of the menu bar.
struct FirebaseCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let firebase: FirebaseStore

    var body: some Commands {
        CommandMenu("Firebase") {
            Button("Show Firebase") { openWindow(id: "firebase") }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            OpenProjectButton(project: firebase.selectedProject)
        }
    }
}
