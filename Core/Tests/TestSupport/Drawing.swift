import AppKit
import SwiftUI

/// Draws a view in a window that doesn't show. What the view reads and starts when it appears, it does here too.
@MainActor public func draw(_ view: some View, size: NSSize = NSSize(width: 860, height: 560)) -> NSWindow {
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.setContentSize(size)
    window.layoutIfNeeded()
    return window
}

/// The views of AppKit of this kind, such as the switches in a form of SwiftUI.
@MainActor public func views<Kind: NSView>(_ type: Kind.Type, in view: NSView?) -> [Kind] {
    guard let view else { return [] }
    return [view as? Kind].compactMap(\.self) + view.subviews.flatMap { views(type, in: $0) }
}
