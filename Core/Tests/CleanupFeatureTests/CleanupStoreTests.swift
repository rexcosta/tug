import DevSweepKit
import Foundation
import Testing
import TestSupport
@testable import CleanupFeature

@MainActor @Suite struct CleanupStoreTests {
    private let sweeper = FakeSweeper()
    private let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))
    private let derived = "/Users/me/Library/Developer/Xcode/DerivedData"

    private func store(app: String = "/Applications/Tug.app") -> CleanupStore {
        CleanupStore(access: access, sweeper: sweeper, app: URL(filePath: app), readSpace: { nil })
    }

    private func allow(_ folders: [String] = ["/Users/me/Projects"], _ tools: [String] = []) {
        access.add(folders.map { URL(filePath: $0) })
        for tool in tools { access.set(true, tool) }
    }

    private func names(_ store: CleanupStore) -> [CleanupGroup.Kind: [String]] {
        store.groups.reduce(into: [:]) { $0[$1.kind] = $1.rows.map(\.id) }
    }
    private func row(_ id: String, _ store: CleanupStore) throws -> CleanupRow {
        try #require(store.groups.flatMap(\.rows).first { $0.id == id })
    }
    private func ticked(_ store: CleanupStore) -> [String] { store.ticked.flatMap(\.things).map(\.name).sorted() }

    @Test func withoutAnythingAllowedNothingIsRead() async {
        let store = store()
        await store.scan()
        #expect(sweeper.scans.isEmpty && store.groups.isEmpty && store.scannedAt == nil && !store.isScanning)
    }

    @Test func theGroupsHaveTheLargestFirst() async throws {
        allow(["/Users/me/Projects"], ["xcode", "android", "docker"])
        sweeper.findings = [
            finding("swift-build", "/Users/me/Projects/a/.build", bytes: 10),
            finding("swift-build", "/Users/me/Projects/b/.build", bytes: 30),
            finding("xcode-derived-data", derived, items: ["A": 100, "B": 200]),
            finding("gradle-caches", "/Users/me/.gradle/caches", items: ["8.10": 50]), finding("docker-images", nil, bytes: 70),
            finding("node-modules", "/Users/me/Projects/a/node_modules", bytes: 50),
            finding("xcode-archives", "/Users/me/Library/Developer/Xcode/Archives", items: ["2026-01-01": 5]),
            finding("simulator-devices", "/Users/me/Library/Developer/CoreSimulator/Devices", bytes: 900),
        ]
        let store = store()
        await store.scan()
        #expect(names(store) == [
            .safe: ["xcode-derived-data", "swift-build"], .costly: ["docker-images", "gradle-caches", "node-modules"],
            .onlyShown: ["simulator-devices", "xcode-archives"],
        ])
        #expect(store.groups.map(\.bytes) == [340, 170, 905])
        #expect(try row("swift-build", store).things.map(\.name) == ["/Users/me/Projects/b/.build", "/Users/me/Projects/a/.build"])
        #expect(try row("xcode-derived-data", store).things.map(\.bytes) == [200, 100])
        let images = try row("docker-images", store)
        #expect(images.command == "docker image prune --all --force" && images.things.count == 1 && images.things[0].url == nil)
        #expect(store.scannedAt != nil)
    }

    @Test func eachRowChangesAsSoonAsItsRuleIsDone() async throws {
        allow(["/Users/me/Projects"])
        sweeper.findings = [
            finding("node-modules", "/Users/me/Projects/a/node_modules"), finding("swift-build", "/Users/me/Projects/a/.build"),
        ]
        let gate = Gate()
        sweeper.beforeRule = { if $0 == "swift-build" { await gate.pass() } }
        let store = store()
        let scan = Task { await store.scan() }
        await gate.waitForArrival()
        await until { store.groups.count == 1 }
        #expect(names(store) == [.costly: ["node-modules"]] && store.isScanning && store.scannedAt == nil)
        await gate.open()
        await scan.value
        #expect(store.groups.count == 2 && !store.isScanning)
    }

    @Test func onlySafeThingsAreTickedAtFirst() async throws {
        allow(["/Users/me/Projects"], ["xcode"])
        sweeper.findings = [
            finding("swift-build", "/Users/me/Projects/a/.build", bytes: 10), finding("node-modules", "/Users/me/Projects/a/node_modules"),
            finding("xcode-archives", "/Users/me/Library/Developer/Xcode/Archives", items: ["2026": 5]),
        ]
        let store = store()
        await store.scan()
        #expect(ticked(store) == ["/Users/me/Projects/a/.build"] && store.tickedBytes == 10)
        let archives = try row("xcode-archives", store)
        store.tick(true, archives)
        store.tick(true, archives.things[0])
        #expect(!store.canTick(archives.things[0]) && ticked(store) == ["/Users/me/Projects/a/.build"])
    }

    @Test func whatThePersonTicksStaysOverNewScans() async throws {
        allow()
        let (a, b, c) = ("/Users/me/Projects/a", "/Users/me/Projects/b", "/Users/me/Projects/c")
        sweeper.findings = [
            finding("swift-build", a + "/.build"), finding("swift-build", b + "/.build"), finding("node-modules", a + "/node_modules"),
        ]
        let store = store()
        await store.scan()
        store.tick(false, try row("swift-build", store).things.first { $0.name.hasPrefix(a) }!)
        store.tick(true, try row("node-modules", store))
        sweeper.findings += [finding("swift-build", c + "/.build"), finding("node-modules", c + "/node_modules")]
        await store.scan()
        #expect(ticked(store) == [a + "/node_modules", b + "/.build", c + "/.build", c + "/node_modules"])

        store.tick(false, try row("swift-build", store))
        #expect(ticked(store) == [a + "/node_modules", c + "/node_modules"])
    }

    /// An unticked thing is away, on a disk that isn't there, while the person ticks its row.
    @Test func aRowNeverTicksWhatThePersonUntickedBefore() async throws {
        allow()
        let all = [finding("swift-build", "/Users/me/Projects/a/.build"), finding("swift-build", "/Users/me/Projects/b/.build")]
        sweeper.findings = all
        let store = store()
        await store.scan()
        store.tick(false, try row("swift-build", store).things.first { $0.name.contains("/a/") }!)
        sweeper.findings = [all[1]]
        await store.scan()
        store.tick(true, try row("swift-build", store))
        sweeper.findings = all
        await store.scan()
        #expect(ticked(store) == ["/Users/me/Projects/b/.build"])
        store.tick(true, try row("swift-build", store))
        #expect(ticked(store).count == 2)
    }

    @Test(arguments: ["Tug-abc/Build/Products/Debug/Tug.app", "Tug-abc"])
    func theFolderThatTugRunsFromCantBeTicked(_ app: String) async throws {
        allow([], ["xcode"])
        sweeper.findings = [finding("xcode-derived-data", derived, items: ["Tug-abc": 9, "Tug-ab": 5])]
        let store = store(app: "\(derived)/\(app)")
        await store.scan()
        let row = try row("xcode-derived-data", store)
        #expect(row.things.map(\.holdsTug) == [true, false])
        store.tick(true, row)
        store.tick(true, row.things[0])
        #expect(ticked(store) == [derived + "/Tug-ab"])
    }

    /// As when ~/Library/Developer is a link to another disk.
    @Test func theFolderThatTugRunsFromIsKnownBehindALink() async throws {
        let folder = try temporaryFolder()
        try write("", to: folder.appending(path: "disk/DerivedData/Tug-abc/Tug.app/Contents/Info.plist"))
        let link = folder.appending(path: "Developer")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "disk"))
        allow([], ["xcode"])
        sweeper.findings = [finding("xcode-derived-data", link.appending(path: "DerivedData").path, items: ["Tug-abc": 1])]
        let store = store(app: folder.appending(path: "disk/DerivedData/Tug-abc/Tug.app").path)
        await store.scan()
        #expect(try row("xcode-derived-data", store).things.map(\.holdsTug) == [true])
    }

    @Test func aChangeDuringAScanStartsItAgain() async throws {
        allow(["/Users/me/Projects"], ["xcode"])
        sweeper.findings = [
            finding("node-modules", "/Users/me/Projects/a/node_modules"), finding("xcode-derived-data", derived, items: ["A": 1]),
        ]
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let store = store()
        let before = store.scanTrigger
        let first = Task { await store.scan() }
        await gate.waitForArrival()
        access.set(false, "xcode")
        #expect(store.scanTrigger != before)
        // Like the window: it cancels the old task, and starts the new one before the old one has ended.
        first.cancel()
        let second = Task { await store.scan() }
        await first.value
        await until { sweeper.scans.count == 2 }
        #expect(store.isScanning)
        await gate.open()
        await second.value
        #expect(names(store) == [.costly: ["node-modules"]] && !store.isScanning && store.scannedAt != nil)
    }

    /// The open window then starts a new one. While it is closed, nobody does, and Tug must not go on in what the person took away.
    @Test func aChangeEndsTheScanAtOnce() async {
        allow(["/Users/me/Projects"], ["xcode"])
        sweeper.findings = [finding("xcode-derived-data", derived, items: ["A": 1])]
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let store = store()
        let scan = Task { await store.scan() }
        await gate.waitForArrival()
        access.set(false, "xcode")
        await scan.value
        #expect(!store.isScanning && store.scannedAt == nil && store.scanState == .due)
        await gate.open()
    }

    @Test func whatIsNoLongerAllowedLeavesAtOnce() async throws {
        allow(["/Users/me/Projects", "/Users/me/Projects-old"], ["xcode"])
        sweeper.findings = [
            finding("node-modules", "/Users/me/Projects/a/node_modules"), finding("node-modules", "/Users/me/Projects-old/a/node_modules"),
            finding("xcode-derived-data", derived, items: ["A": 1]),
        ]
        let store = store()
        await store.scan()
        access.remove("/Users/me/Projects-old")
        #expect(try row("node-modules", store).things.map(\.name) == ["/Users/me/Projects/a/node_modules"])
        access.set(false, "xcode")
        #expect(names(store) == [.costly: ["node-modules"]])
        access.remove("/Users/me/Projects")
        #expect(store.groups.isEmpty)
        await store.scan()
        #expect(sweeper.scans.count == 1 && store.scannedAt == nil)
    }

    @Test func foldersThatCantBeReadAreNamed() async throws {
        allow(["/Users/me/Projects", "/Users/me/Old"])
        sweeper.unread = [
            UnreadFolder(url: URL(filePath: "/Users/me/Old"), reason: .notFound),
            UnreadFolder(url: URL(filePath: "/Users/me/Projects/a/secret"), reason: .noPermission),
        ]
        let store = store()
        let trigger = store.scanTrigger
        await store.scan()
        #expect(access.folders.map(\.problem) == [nil, .notFound])
        // What a scan says of the folders is no change of what is allowed. Otherwise the window would scan for ever.
        #expect(store.scanTrigger == trigger)
        #expect(store.unreadFolders.map(\.path) == ["/Users/me/Old", "/Users/me/Projects/a/secret"])
        #expect(store.unreadFolders.map { $0.problem?.text } == ["Not found", "No permission"])
        access.replace("/Users/me/Old", with: URL(filePath: "/Users/me/New"))
        #expect(store.unreadFolders.map(\.path) == ["/Users/me/Projects/a/secret"])
        sweeper.unread = []
        await store.scan()
        #expect(store.unreadFolders.isEmpty)
    }

    @Test func aToolWithoutAnAnswerIsNamedOnce() async throws {
        allow([], ["docker", "node"])
        sweeper.findings = [finding("docker-images", nil, bytes: 5)]
        let store = store()
        await store.scan()
        sweeper.findings = []
        sweeper.issues = ["docker-build-cache", "docker-images"].map {
            ScanIssue(rule: finding($0, nil).rule, reason: "Docker didn't answer: no daemon")
        }
        await store.scan()
        #expect(store.groups.isEmpty)
        #expect(store.silentTools.map(\.tool) == ["Docker"] && store.silentTools.first?.reason == "Docker didn't answer: no daemon")
        access.set(false, "docker")
        #expect(store.silentTools.isEmpty)
    }

    // MARK: Where the scan stands

    /// Only when Tug looked everywhere does an empty list mean that there is nothing to clean.
    @Test func aScanThatDidNotSeeEverythingSaysSo() async {
        let store = store()
        #expect(store.scanState == .notAllowed)
        allow(["/Users/me/Projects"], ["docker"])
        #expect(store.scanState == .due)
        sweeper.scanFailure = SweepError.unsupported("No disk")
        await store.scan()
        #expect(store.scanState == .failed("No disk"))
        sweeper.scanFailure = nil
        sweeper.issues = [ScanIssue(rule: finding("docker-images", nil).rule, reason: "no daemon")]
        await store.scan()
        #expect(store.scanState == .partial)
        sweeper.issues = []
        sweeper.unread = [UnreadFolder(url: URL(filePath: "/Users/me/Projects/a"), reason: .noPermission)]
        await store.scan()
        #expect(store.scanState == .partial)
        sweeper.unread = []
        await store.scan()
        #expect(store.scanState == .complete)
    }

    @Test func aScanIsDueUntilOneGotToItsEnd() async {
        allow()
        sweeper.findings = [finding("node-modules", "/Users/me/Projects/a/node_modules")]
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let store = store()
        let scan = Task { await store.scan() }
        await gate.waitForArrival()
        #expect(store.scanState == .running)
        scan.cancel()
        await scan.value
        #expect(store.scanState == .due)
        await gate.open()
        await store.scan()
        #expect(store.scanState == .complete)
    }

    /// The window scans again when something changes. While it is closed, nobody does, and the last scan says nothing about now.
    @Test func afterAChangeAScanIsDueAgain() async throws {
        allow()
        let projects = URL(filePath: "/Users/me/Projects")
        sweeper.unread = [UnreadFolder(url: projects, reason: .noPermission)]
        let store = store()
        await store.scan()
        // This takes the problem of the folder away, before anyone has looked in it.
        access.replace(projects.path, with: projects)
        #expect(!store.couldntLookEverywhere && store.scanState == .due)

        sweeper.unread = []
        sweeper.findings = [finding("swift-build", "/Users/me/Projects/a/.build")]
        await store.scan()
        #expect(store.scanState == .complete)
        access.set(true, "docker")
        #expect(store.scanState == .due)

        await store.scan()
        store.ask()
        await store.delete(try #require(store.question))
        #expect(store.groups.isEmpty && store.scanState == .due)
    }

    @Test func closingTheWindowEndsTheScan() async throws {
        allow()
        sweeper.findings = [finding("node-modules", "/Users/me/Projects/a/node_modules")]
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let store = store()
        let scan = Task { await store.scan() }
        await gate.waitForArrival()
        scan.cancel()
        await scan.value
        #expect(!store.isScanning && store.scannedAt == nil && store.groups.isEmpty)
        await gate.open()
    }

    /// A cancelled stream still hands out what it holds.
    @Test func answersThatWaitWhenTheScanEndsDontCount() async throws {
        allow()
        sweeper.findings = [finding("node-modules", "/Users/me/Projects/a/node_modules")]
        let store = store()
        let scan = Task { await store.scan() }
        scan.cancel()
        await scan.value
        #expect(sweeper.scans.count == 1 && store.groups.isEmpty && store.scannedAt == nil && !store.isScanning)
    }

    @Test func scanAgainAsksTheWindow() {
        let store = store()
        let before = store.scanTrigger
        store.scanAgain()
        #expect(store.scanTrigger != before && sweeper.scans.isEmpty)
    }
}
