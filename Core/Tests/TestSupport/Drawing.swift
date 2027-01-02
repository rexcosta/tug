import AppKit
import SwiftUI

/// Draws a view in a window that doesn't show. What the view reads and starts when it appears, it does here too.
///
/// A test needs `isSeen` when it waits for something that the view reads only while someone can see it. Else the window says after a second that
/// nobody can, as `WindowWatcher` asks it then, and on a busy Mac a test still waits at that moment.
@MainActor public func draw(_ view: some View, size: NSSize = NSSize(width: 860, height: 560), isSeen: Bool = false) -> NSWindow {
    let controller = NSHostingController(rootView: view)
    let window = isSeen ? SeenWindow(contentViewController: controller) : NSWindow(contentViewController: controller)
    window.setContentSize(size)
    window.layoutIfNeeded()
    return window
}

/// A window that says that someone can see it, though it never shows.
public final class SeenWindow: NSWindow {
    public var isSeen = true
    public override var occlusionState: NSWindow.OcclusionState { isSeen ? .visible : [] }
}

/// How the window looks, to compare with another picture of it.
@MainActor public func picture(of window: NSWindow) -> Data? {
    guard let view = window.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: picture)
    return picture.tiffRepresentation
}

/// The views of AppKit of this kind, such as the switches in a form of SwiftUI.
@MainActor public func views<Kind: NSView>(_ type: Kind.Type, in view: NSView?) -> [Kind] {
    guard let view else { return [] }
    return [view as? Kind].compactMap(\.self) + view.subviews.flatMap { views(type, in: $0) }
}

/// Presses the first button or checkbox whose label starts like this, as VoiceOver does. False when there is none.
@MainActor public func press(_ label: String, in window: NSWindow) -> Bool {
    described {
        let control = first(in: window) {
            let role = $0.accessibilityRole?()
            return (role == .button || role == .checkBox) && $0.accessibilityLabel?()?.hasPrefix(label) == true
        }
        return control?.accessibilityPerformPress?() ?? false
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

/// What the pointer shows when it rests on something in the window.
@MainActor public func helps(in window: NSWindow) -> [String] {
    described {
        func helps(in element: AnyObject) -> [String] {
            let own = [element.accessibilityHelp?() ?? nil].compactMap(\.self).filter { !$0.isEmpty }
            return own + (element.accessibilityChildren?() ?? []).flatMap { helps(in: $0 as AnyObject) }
        }
        return helps(in: window)
    }
}

/// Far away from the screens, for a window that has to show, such as for a click or for a question over it.
@MainActor public func moveAway(_ window: NSWindow) {
    window.alphaValue = 0
    window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
}

/// Clicks as the mouse does, twice for a double-click. Only a window that shows gets clicks, so it shows meanwhile.
@MainActor public func click(at point: NSPoint, twice: Bool = false, in window: NSWindow) {
    moveAway(window)
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    for count in 1...(twice ? 2 : 1) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            mouseEvent(type, at: point, count: count, in: window).map { event in ClickedApplication.during(event) { window.sendEvent(event) } }
        }
        window.layoutIfNeeded()
    }
}

/// An app says which event it handles only when that came out of its queue. But to take one from there ends the program of the tests.
private final class ClickedApplication: NSApplication {
    private static var event: NSEvent?
    override var currentEvent: NSEvent? { Self.event }

    static func during(_ event: NSEvent, _ handle: () -> Void) {
        let app = NSApplication.shared, usual: AnyClass? = object_setClass(app, Self.self)
        Self.event = event
        handle()
        Self.event = nil
        usual.map { _ = object_setClass(app, $0) }
    }
}

/// What a right-click at this point opens.
@MainActor public func menu(at point: NSPoint, in window: NSWindow) -> NSMenu? {
    mouseEvent(.rightMouseDown, at: point, count: 1, in: window).flatMap { window.contentView?.menu(for: $0) }
}

/// What a right-click on each row of a list opens, from the top to the bottom, without the rows that have no menu.
@MainActor public func rowMenus(in window: NSWindow) -> [NSMenu] {
    views(NSTableView.self, in: window.contentView).flatMap { table in
        (0..<table.numberOfRows).compactMap { row in
            let box = table.convert(table.rect(ofRow: row), to: nil)
            return mouseEvent(.rightMouseDown, at: NSPoint(x: box.midX, y: box.midY), count: 1, in: window).flatMap { table.menu(for: $0) }
        }
    }
}

extension NSMenu {
    /// Chooses a command, also one in a submenu. False when there is none, or when it is off.
    @MainActor public func choose(_ titles: String...) -> Bool {
        var menu = self
        for title in titles {
            menu.delegate?.menuNeedsUpdate?(menu)
            guard let item = menu.item(withTitle: title), item.isEnabled else { return false }
            if let submenu = item.submenu { menu = submenu } else { menu.performActionForItem(at: menu.index(of: item)) }
        }
        return true
    }
}

@MainActor private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, count: Int, in window: NSWindow) -> NSEvent? {
    NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: count, pressure: 1
    )
}

/// Whether VoiceOver finds something of this kind, such as a menu.
@MainActor public func has(_ role: NSAccessibility.Role, in window: NSWindow) -> Bool {
    described { first(in: window) { $0.accessibilityRole?() == role } != nil }
}

/// What VoiceOver says for each menu there. SwiftUI gives it as a title with attributes, which the method for titles can't return.
@MainActor public func menuNames(in window: NSWindow) -> [String] {
    described {
        func names(in element: AnyObject) -> [String] {
            let title = element.accessibilityRole?() == .menuButton ? element.perform(NSSelectorFromString("accessibilityTitle")) : nil
            let own = title.map { [($0.takeUnretainedValue() as? NSAttributedString)?.string ?? ""] } ?? []
            return own + (element.accessibilityChildren?() ?? []).flatMap { names(in: $0 as AnyObject) }
        }
        return names(in: window)
    }
}

/// How many menus VoiceOver finds there.
@MainActor public func menuCount(in window: NSWindow) -> Int { menuNames(in: window).count }

/// SwiftUI describes its views only while something such as VoiceOver wants that, and only this old method can say so.
@MainActor private func described<Value>(_ look: () -> Value) -> Value {
    let describe = NSSelectorFromString("accessibilitySetValue:forAttribute:"), attribute = "AXEnhancedUserInterface"
    _ = NSApplication.shared.perform(describe, with: true, with: attribute)
    defer { _ = NSApplication.shared.perform(describe, with: false, with: attribute) }
    return look()
}

/// The elements of SwiftUI have the methods of NSAccessibilityProtocol, but don't say that they conform.
@MainActor private func first(in element: AnyObject, where isWanted: (AnyObject) -> Bool) -> AnyObject? {
    if isWanted(element) { return element }
    for child in element.accessibilityChildren?() ?? [] {
        if let found = first(in: child as AnyObject, where: isWanted) { return found }
    }
    return nil
}
