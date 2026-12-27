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

/// Presses the first button whose label starts like this, as VoiceOver does. False when there is none.
@MainActor public func press(_ label: String, in window: NSWindow) -> Bool {
    // SwiftUI describes its views only while something such as VoiceOver wants that, and only this old method can say so.
    let describe = NSSelectorFromString("accessibilitySetValue:forAttribute:"), attribute = "AXEnhancedUserInterface"
    _ = NSApplication.shared.perform(describe, with: true, with: attribute)
    defer { _ = NSApplication.shared.perform(describe, with: false, with: attribute) }

    // Its elements have the methods of NSAccessibilityProtocol, but don't say that they conform.
    func button(in element: AnyObject) -> AnyObject? {
        if element.accessibilityRole?() == .button, element.accessibilityLabel?()?.hasPrefix(label) == true { return element }
        return (element.accessibilityChildren?() ?? []).lazy.compactMap { button(in: $0 as AnyObject) }.first
    }
    return button(in: window)?.accessibilityPerformPress?() ?? false
}
