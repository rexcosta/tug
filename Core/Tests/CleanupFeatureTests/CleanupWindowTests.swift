import SwiftUI
import Testing
import TestSupport
@testable import CleanupFeature

@MainActor @Suite struct CleanupWindowTests {
    private let sweeper = FakeSweeper()

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))
        access.add([URL(filePath: "/Users/me/Projects")])
        sweeper.findings = [finding("swift-build", "/Users/me/Projects/a/.build")]
        let store = CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"))
        let window = draw(CleanupWindow(cleanup: store))
        // It scans by itself when it appears, and then says when.
        await until { window.subtitle.hasPrefix("Scanned") }
        #expect(sweeper.scans.count == 1 && store.groups.count == 1 && window.subtitle.hasPrefix("Scanned"))
    }

    @Test func theSettingsNeedOnlyWhatTheyAreGiven() {
        let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))
        access.add([URL(filePath: "/Users/me/Projects")])
        let store = CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"))
        let window = draw(CleanupSettings(cleanup: store), size: NSSize(width: 560, height: 600))
        // Each tool has one.
        #expect(count(NSSwitch.self, in: window.contentView) == access.catalog.tools.count)
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(CleanupWindow.id == "cleanup") }

    private func count(_ type: (some NSView).Type, in view: NSView?) -> Int {
        guard let view else { return 0 }
        return view.subviews.reduce(view.isKind(of: type) ? 1 : 0) { $0 + count(type, in: $1) }
    }
}
