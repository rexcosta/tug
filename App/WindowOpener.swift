import SwiftUI

/// Opens windows from places without a SwiftUI environment, such as a click on a notification. Until a
/// window has appeared and given its `openWindow`, the requests wait.
@MainActor @Observable
final class WindowOpener {
    @ObservationIgnored private var openWindow: OpenWindowAction?
    @ObservationIgnored private var waiting: [String] = []

    func attach(_ openWindow: OpenWindowAction) {
        self.openWindow = openWindow
        let ids = waiting
        waiting = []
        for id in ids { openWindow(id: id) }
    }

    func open(_ id: String) {
        if let openWindow {
            openWindow(id: id)
        } else if !waiting.contains(id) {
            waiting.append(id)
        }
    }
}
