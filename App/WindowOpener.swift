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

extension View {
    /// Gives the window's `openWindow` to `WindowOpener`. Every window does, because macOS may reopen
    /// any one of them alone, such as only the Notes window after a restart.
    func attachesWindowOpener() -> some View {
        modifier(AttachesWindowOpener())
    }
}

private struct AttachesWindowOpener: ViewModifier {
    @Environment(WindowOpener.self) private var windows
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear { windows.attach(openWindow) }
    }
}
