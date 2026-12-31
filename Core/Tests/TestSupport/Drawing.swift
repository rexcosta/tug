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

/// Presses the first button or checkbox whose label starts like this, as VoiceOver does. False when there is none.
@MainActor public func press(_ label: String, in window: NSWindow) -> Bool {
    described {
        func button(in element: AnyObject) -> AnyObject? {
            let role = element.accessibilityRole?()
            if role == .button || role == .checkBox, element.accessibilityLabel?()?.hasPrefix(label) == true { return element }
            return (element.accessibilityChildren?() ?? []).lazy.compactMap { button(in: $0 as AnyObject) }.first
        }
        return button(in: window)?.accessibilityPerformPress?() ?? false
    }
}

/// Types into the field with the cursor, with pauses as of a person, in which SwiftUI draws again. A tab goes on to the next part of a date.
@MainActor public func type(_ keys: String, in window: NSWindow) async {
    for key in keys.map(String.init) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "\t" ? 48 : 0
        )
        if let event { window.firstResponder?.keyDown(with: event) }
        try? await Task.sleep(for: .milliseconds(50))
        window.layoutIfNeeded()
    }
}

/// What VoiceOver can say about the window: the labels and the texts of all that it finds there.
@MainActor public func spoken(in window: NSWindow) -> [String] {
    described {
        func texts(in element: AnyObject) -> [String] {
            // Several methods have this name, each with a type of its own.
            let value: (() -> Any?)? = element.accessibilityValue
            let own = [element.accessibilityLabel?() ?? nil, value?() as? String].compactMap(\.self).filter { !$0.isEmpty }
            return own + (element.accessibilityChildren?() ?? []).flatMap { texts(in: $0 as AnyObject) }
        }
        // The rows of a list say nothing there, but their views do.
        return texts(in: window) + views(NSTableRowView.self, in: window.contentView).flatMap { texts(in: $0) }
    }
}

/// SwiftUI describes its views only while something such as VoiceOver wants that, and only this old method can say so.
/// Its elements have the methods of NSAccessibilityProtocol, but don't say that they conform.
@MainActor private func described<Value>(_ look: () -> Value) -> Value {
    let describe = NSSelectorFromString("accessibilitySetValue:forAttribute:"), attribute = "AXEnhancedUserInterface"
    _ = NSApplication.shared.perform(describe, with: true, with: attribute)
    defer { _ = NSApplication.shared.perform(describe, with: false, with: attribute) }
    return look()
}
