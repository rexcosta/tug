import DevSweepKit
import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CleanupFeature

/// Shows the card until the dashboard closes.
@MainActor @Observable private final class Dashboard {
    var isOpen = true
    @ObservationIgnored var hasClosed = false
}
private struct Host<Card: View>: View {
    let dashboard: Dashboard
    let card: Card

    var body: some View { if dashboard.isOpen { card.onDisappear { dashboard.hasClosed = true } } }
}

@MainActor @Suite struct DiskSpaceWidgetTests {
    private let sweeper = FakeSweeper(), disk = FakeDisk()
    private let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))

    private func makeStore() -> CleanupStore {
        CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"), readSpace: { [disk] in disk.read() })
    }
    private func allow() { access.add([URL(filePath: "/Users/me/Projects")]) }

    // MARK: The free space

    /// It shows also while Tug may look nowhere, because that needs no permission.
    @Test func itLoadsOnlyUntilTheFreeSpaceIsKnown() async {
        let widget = DiskSpaceWidget(cleanup: makeStore())
        #expect(widget.state == .loading && widget.problem == nil && widget.readAt == nil)
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil && widget.readAt == at("2026-12-31T10:00:00Z"))
    }

    @Test func aFailedReadingSaysSoAndLeavesTheNumberFromBefore() async {
        let store = makeStore(), widget = DiskSpaceWidget(cleanup: store), space = disk.space
        disk.space = nil
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "Tug can’t read how much space is free.")
        disk.space = space
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil)
        disk.space = nil
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == "Tug can’t read how much space is free.")
        #expect(store.space == space && widget.readAt == at("2026-12-31T10:00:00Z"))
    }

    /// Tug promises that it never looks by itself.
    @Test func aRefreshReadsTheFreeSpaceAndScansNothing() async {
        allow()
        let widget = DiskSpaceWidget(cleanup: makeStore())
        await widget.refresh()
        #expect(disk.readings.count == 1 && sweeper.scans.isEmpty && widget.refreshInterval == .seconds(300))
    }

    /// macOS can take a while to say it.
    @Test func theFreeSpaceIsReadOffTheMainThread() async {
        await DiskSpaceWidget(cleanup: makeStore()).refresh()
        #expect(disk.readings == [false])
    }

    /// A slow answer from before a deletion would bring the old number back.
    @Test func onlyTheNewestReadingCounts() async {
        let gate = Gate()
        let store = CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"), readSpace: { [disk] in
            let space = disk.read()
            if disk.readings.count == 1 { await gate.pass() }
            return space
        })
        let first = Task { await store.refreshSpace() }
        await gate.waitForArrival()
        disk.space = DiskSpace(free: 500_000_000_000, total: 994_000_000_000, readAt: at("2026-12-31T10:01:00Z"))
        await store.refreshSpace()
        await gate.open()
        await first.value
        #expect(store.space?.free == 500_000_000_000)
    }

    // MARK: The last scan

    private let scannedAt = at("2026-12-31T10:42:00Z")
    private let found = finding("swift-build", "/Users/me/Projects/a/.build", bytes: 30_000_000_000)

    /// The store after a scan at `scannedAt`, and what the card then says a minute later.
    private func scanned() async -> (store: CleanupStore, words: ScanSummary) {
        allow()
        sweeper.scannedAt = scannedAt
        let store = makeStore()
        await store.scan()
        return (store, words(store))
    }
    private func words(_ store: CleanupStore) -> ScanSummary { ScanSummary(of: store, now: scannedAt.addingTimeInterval(60)) }

    @Test func untilThereIsAScanItSaysWhatToDo() {
        let store = makeStore()
        #expect(words(store) == ScanSummary(note: "Choose where Tug may look to see what you can get back."))
        allow()
        #expect(words(store) == ScanSummary(line: "Scan to see what you can get back.", button: "Scan"))
    }

    @Test func whatTheScanFoundNeedsNoWords() async {
        sweeper.findings = [found]
        let (store, words) = await scanned()
        #expect(words == ScanSummary(groups: store.groups, line: "Scanned \(clockTime(scannedAt))", button: "Scan Again"))
        #expect(words.groups.map(\.bytes) == [30_000_000_000])
    }

    @Test func nothingFoundIsAnAnswerOnlyWhenTugLookedEverywhere() async {
        #expect(await scanned().words.note == "Tug found nothing in what you allowed.")
        sweeper.unread = [UnreadFolder(url: URL(filePath: "/Users/me/Projects/a"), reason: .noPermission)]
        let nothing = await scanned().words
        #expect(nothing.note == "Tug found nothing, but it couldn’t look everywhere." && nothing.isProblem && nothing.button == "Scan Again")
        sweeper.findings = [found]
        let some = await scanned().words
        #expect(some.note == "Tug couldn’t look everywhere." && some.isProblem && some.groups.count == 1)
    }

    /// What an earlier scan found stays, with its time.
    @Test func aScanThatFailedSaysWhy() async {
        sweeper.findings = [found]
        let (store, words) = await scanned()
        sweeper.scanFailure = SweepError.unsupported("No disk")
        await store.scan()
        let after = self.words(store)
        #expect(after.note == "Tug can’t scan: No disk" && after.isProblem)
        #expect((after.groups, after.line, after.button) == (words.groups, words.line, words.button))
    }

    /// Only a part of what is there, which nobody could tell.
    @Test func aFirstScanThatDidNotGetToItsEndShowsNothing() async {
        allow()
        sweeper.findings = [finding("node-modules", "/Users/me/Projects/a/node_modules"), found]
        let gate = Gate()
        sweeper.beforeRule = { if $0 == "swift-build" { await gate.pass() } }
        let store = makeStore(), scan = Task { await store.scan() }
        await gate.waitForArrival()
        await until { store.groups.count == 1 }
        // As in the window, each group changes as soon as Tug knows more.
        #expect(words(store) == ScanSummary(groups: store.groups, line: "Looking for what you can clean…"))
        scan.cancel()
        await scan.value
        #expect(store.groups.count == 1 && words(store) == ScanSummary(line: "Scan to see what you can get back.", button: "Scan"))
        await gate.open()
        sweeper.scanFailure = SweepError.unsupported("No disk")
        await store.scan()
        #expect(words(store) == ScanSummary(note: "Tug can’t scan: No disk", isProblem: true, button: "Scan Again"))
    }

    /// Nobody looked in the new folder yet, so "Tug found nothing" would be wrong. With the window open, a new scan starts by itself.
    @Test func afterAChangeItAsksForANewScan() async {
        let (store, _) = await scanned()
        access.add([URL(filePath: "/Users/me/Old")])
        #expect(words(store) == ScanSummary(line: "Scan to see what you can get back.", button: "Scan"))
        sweeper.findings = [found]
        await store.scan()
        access.set(true, "docker")
        #expect(words(store) == ScanSummary(groups: store.groups, line: "Scanned \(clockTime(scannedAt))", button: "Scan Again"))
    }

    /// Such as after a deletion with the window closed. What is left is still only what Tug could see.
    @Test func whatIsLeftOfAnOldScanKeepsItsWarning() async {
        sweeper.findings = [found]
        sweeper.unread = [UnreadFolder(url: URL(filePath: "/Users/me/Projects/a"), reason: .noPermission)]
        let (store, _) = await scanned()
        access.set(true, "docker")
        let after = words(store)
        #expect(store.scanState == .due && after.groups.count == 1 && after.button == "Scan Again")
        #expect(after.note == "Tug couldn’t look everywhere." && after.isProblem)
    }

    /// Nothing scans by itself, and Tug can stay open for days.
    @Test func aScanOfAnotherDayHasNoClockTime() async {
        let (store, _) = await scanned()
        #expect(ScanSummary(of: store, now: scannedAt.addingTimeInterval(3 * 24 * 3600)).line == "Scanned 3 days ago")
    }

    // MARK: The card

    private func draw(_ card: some View) -> NSWindow { TestSupport.draw(card, size: NSSize(width: 292, height: 226)) }

    @Test func aClickOnAGroupOpensTheWindow() async {
        access.set(true, "xcode")
        sweeper.findings = [
            found, finding("node-modules", "/Users/me/Projects/a/node_modules", bytes: 20_000_000_000),
            finding("xcode-archives", "/Users/me/Library/Developer/Xcode/Archives", items: ["2026": 10_000_000_000]),
        ]
        let (store, _) = await scanned()
        var opened: [String] = []
        let window = WidgetWindow(id: CleanupWindow.id) { opened.append($0) }
        let card = draw(DiskSpaceWidget(cleanup: store).content.environment(\.widgetWindow, window))
        #expect(press("Safe to clean, \(fileSize(30_000_000_000))", in: card))
        #expect(press("Costs a download or a slow build, \(fileSize(20_000_000_000))", in: card))
        #expect(press("Only shown, you remove it yourself, \(fileSize(10_000_000_000))", in: card))
        #expect(opened == ["cleanup", "cleanup", "cleanup"] && sweeper.scans.count == 1)
    }

    @Test func whileTugMayLookNowhereItLeadsToTheSettings() async {
        let store = makeStore(), card = draw(DiskSpaceWidget(cleanup: store).content)
        #expect(press("Choose What Tug May Clean…", in: card) && !press("Scan", in: card))
    }

    /// Also when the card is drawn again, such as without the button, because Tug scans.
    @Test func theScanOfTheButtonGoesOnWhenTheDashboardCloses() async throws {
        allow()
        sweeper.findings = [found]
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let store = makeStore(), dashboard = Dashboard()
        let card = draw(Host(dashboard: dashboard, card: DiskSpaceWidget(cleanup: store).content))
        try #require(press("Scan", in: card))
        await gate.waitForArrival()
        card.layoutIfNeeded()
        #expect(store.isScanning && !press("Scan", in: card))
        dashboard.isOpen = false
        await until { dashboard.hasClosed }
        await gate.open()
        await until { !store.isScanning }
        #expect(dashboard.hasClosed && store.scanState == .complete && store.groups.count == 1)
    }

    @Test func whileTugDeletesTheButtonIsOff() async throws {
        sweeper.findings = [found, finding("node-modules", "/Users/me/Projects/a/node_modules")]
        let (store, _) = await scanned(), gate = Gate()
        sweeper.beforeCleaning = { _ in await gate.pass() }
        store.ask()
        let plan = try #require(store.question)
        let deletion = Task { await store.delete(plan) }
        await gate.waitForArrival()
        let card = draw(DiskSpaceWidget(cleanup: store).content)
        #expect(!press("Scan Again", in: card))
        await gate.open()
        await deletion.value
        card.layoutIfNeeded()
        #expect(press("Scan Again", in: card))
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(DiskSpaceWidget(cleanup: makeStore()).id == "cleanup.space") }
}
