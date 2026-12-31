import DevSweepKit
import SwiftUI
import Testing
import TestSupport
@testable import CleanupFeature

@MainActor @Suite struct CleanupWindowTests {
    private let sweeper = FakeSweeper()

    private func makeStore() -> CleanupStore {
        let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))
        access.add([URL(filePath: "/Users/me/Projects")])
        return CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"), readSpace: { nil })
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        sweeper.findings = [finding("swift-build", "/Users/me/Projects/a/.build")]
        let store = makeStore()
        let window = draw(CleanupWindow(cleanup: store))
        // It scans by itself when it appears, and then says when.
        await until { window.subtitle.hasPrefix("Scanned") }
        #expect(sweeper.scans.count == 1 && store.groups.count == 1 && window.subtitle.hasPrefix("Scanned"))
    }

    /// What shows only in an open row, while Tug deletes, and after that.
    @Test func aDeletionNeedsOnlyWhatItIsGiven() async throws {
        sweeper.findings = [finding("swift-build", "/Users/me/Projects/a/.build")]
        sweeper.unread = [UnreadFolder(url: URL(filePath: "/Users/me/Projects/b"), reason: .noPermission)]
        let gate = Gate()
        sweeper.beforeCleaning = { _ in await gate.pass() }
        let store = makeStore()
        let window = draw(CleanupWindow(cleanup: store))
        await until { store.scannedAt != nil && !store.isScanning }
        window.layoutIfNeeded()
        let list = try #require(views(NSOutlineView.self, in: window.contentView).first)
        list.expandItem(list.item(atRow: 1))
        window.layoutIfNeeded()
        #expect(list.numberOfRows == 3)

        store.ask()
        let plan = try #require(store.question)
        let deletion = Task { await store.delete(plan) }
        await gate.waitForArrival()
        window.layoutIfNeeded()
        #expect(store.progress != nil)
        await gate.open()
        await deletion.value
        window.layoutIfNeeded()
        #expect(store.result != nil && store.unreadFolders.count == 1)
    }

    @Test func theSettingsNeedOnlyWhatTheyAreGiven() {
        let store = makeStore()
        let window = draw(CleanupSettings(cleanup: store), size: NSSize(width: 560, height: 600))
        // Each tool has one.
        #expect(views(NSSwitch.self, in: window.contentView).count == store.access.catalog.tools.count)
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(CleanupWindow.id == "cleanup") }
}
