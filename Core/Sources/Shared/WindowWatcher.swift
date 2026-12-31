import AppKit
import SwiftUI

/// Tells when the window around it can be seen, and when it comes to the front. A window that is minimised, covered or on another Space
/// can't be seen.
public struct WindowWatcher: NSViewRepresentable {
    let onVisibility: (Bool) -> Void
    let onFront: () -> Void

    public init(onVisibility: @escaping (Bool) -> Void, onFront: @escaping () -> Void) {
        self.onVisibility = onVisibility
        self.onFront = onFront
    }

    public func makeNSView(context: Context) -> WatchingView { WatchingView() }

    public func updateNSView(_ view: WatchingView, context: Context) {
        view.onVisibility = onVisibility
        view.onFront = onFront
    }

    public final class WatchingView: NSView {
        var onVisibility: (Bool) -> Void = { _ in }
        var onFront: () -> Void = {}

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            center.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            center.addObserver(self, selector: #selector(cameToFront), name: NSWindow.didBecomeKeyNotification, object: window)
            // It may open behind other windows, or minimised, and then nothing changes.
            Task {
                try? await Task.sleep(for: .seconds(1))
                visibilityChanged()
            }
        }

        @objc private func visibilityChanged() { onVisibility(window?.occlusionState.contains(.visible) == true) }
        @objc private func cameToFront() { onFront() }
    }
}
