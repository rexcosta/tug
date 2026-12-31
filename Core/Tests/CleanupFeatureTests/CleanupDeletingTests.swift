import DevSweepKit
import Foundation
import Testing
import TestSupport
@testable import CleanupFeature

@MainActor @Suite struct CleanupDeletingTests {
    private let sweeper = FakeSweeper(), disk = FakeDisk()
    private let access = CleanupAccess(defaults: MemoryDefaults(), home: URL(filePath: "/Users/me"))
    private let a = "/Users/me/Projects/a/.build", b = "/Users/me/Projects/b/.build", c = "/Users/me/Projects/c/.build"

    /// Three build folders that are ticked, and more that isn't.
    private func scannedStore() async -> CleanupStore {
        access.add([URL(filePath: "/Users/me/Projects")])
        for tool in ["xcode", "docker"] { access.set(true, tool) }
        sweeper.findings = [
            finding("swift-build", a, bytes: 30), finding("swift-build", b, bytes: 20), finding("swift-build", c, bytes: 10),
            finding("node-modules", "/Users/me/Projects/a/node_modules"), finding("docker-images", nil, bytes: 5),
            finding("xcode-archives", "/Users/me/Library/Developer/Xcode/Archives", items: ["2026": 5]),
            finding("docker-containers", nil, bytes: 4),
        ]
        let store = CleanupStore(
            access: access, sweeper: sweeper, app: URL(filePath: "/Applications/Tug.app"), readSpace: { [disk] in disk.read() }
        )
        await store.scan()
        return store
    }

    private func tick(_ id: String, _ store: CleanupStore) {
        for row in store.groups.flatMap(\.rows) where row.id == id { store.tick(true, row) }
    }

    @Test func exactlyWhatTheQuestionListsIsDeletedOneByOne() async throws {
        let store = await scannedStore()
        for id in ["docker-images", "docker-containers", "xcode-archives"] { tick(id, store) }
        store.ask()
        let plan = try #require(store.question)
        #expect(plan.rows.map(\.id) == ["swift-build", "docker-images"] && plan.bytes == 65)
        // What changes behind the question doesn't change what it lists.
        tick("node-modules", store)
        await store.delete(plan)
        #expect(sweeper.cleanings.map(\.paths) == [[a], [b], [c], ["docker-images"]])
        #expect(sweeper.cleanings.allSatisfy { $0.isForGood && $0.options == access.options })
        #expect(store.result == CleanupResult(deletedBytes: 65, deletedCount: 4) && store.question == nil && store.progress == nil)
        // It leaves the list before the next scan.
        #expect(store.groups.flatMap(\.rows).map(\.id) == ["node-modules", "xcode-archives", "docker-containers"])
    }

    @Test func aFailureIsNamedAndUntickedAndTheRestGoesOn() async throws {
        let store = await scannedStore()
        sweeper.failures = [b: "it's in use"]
        store.ask()
        await store.delete(try #require(store.question))
        #expect(store.result == CleanupResult(deletedBytes: 40, deletedCount: 2, failures: [.init(name: b, reason: "it's in use")]))
        #expect(store.groups.flatMap(\.rows).first { $0.id == "swift-build" }?.things.map(\.name) == [b])
        await store.scan()
        #expect(store.ticked.flatMap(\.things).map(\.name) == [a, c])
    }

    @Test func stopEndsAfterTheThingThatIsBeingDeleted() async throws {
        let store = await scannedStore()
        let gate = Gate()
        sweeper.beforeCleaning = { [b] in if $0 == b { await gate.pass() } }
        store.ask()
        let plan = try #require(store.question)
        let cleaning = Task { await store.delete(plan) }
        await gate.waitForArrival()
        #expect(store.progress == CleanupProgress(done: 1, total: 3, name: b))
        store.stop()
        #expect(store.progress?.isStopping == true)
        await gate.open()
        await cleaning.value
        #expect(sweeper.cleanings.map(\.paths) == [[a], [b]])
        #expect(store.result == CleanupResult(deletedBytes: 50, deletedCount: 2, leftCount: 1))
    }

    @Test func whileTugDeletesNothingElseStarts() async throws {
        let store = await scannedStore()
        let gate = Gate()
        sweeper.beforeCleaning = { _ in await gate.pass() }
        store.ask()
        let plan = try #require(store.question)
        let cleaning = Task { await store.delete(plan) }
        await gate.waitForArrival()
        let trigger = store.scanTrigger
        store.scanAgain()
        await store.scan()
        // Delete pressed twice.
        await store.delete(plan)
        store.ask()
        #expect(sweeper.scans.count == 1 && store.scanTrigger == trigger && store.question == nil)
        await gate.open()
        await cleaning.value
        #expect(sweeper.cleanings.count == 3 && store.scanTrigger != trigger)
        await store.scan()
        #expect(sweeper.scans.count == 2)
    }

    /// The second click of a double-click comes while the sheet closes, and a small folder is gone by then.
    @Test func aQuestionIsAnsweredOnlyOnce() async throws {
        let store = await scannedStore()
        store.ask()
        let plan = try #require(store.question)
        await store.delete(plan)
        await store.delete(plan)
        #expect(sweeper.cleanings.count == 3 && store.result == CleanupResult(deletedBytes: 60, deletedCount: 3))
    }

    @Test func deletingEndsAScanThatRuns() async throws {
        let store = await scannedStore()
        store.ask()
        let plan = try #require(store.question)
        let gate = Gate()
        sweeper.beforeRule = { _ in await gate.pass() }
        let scan = Task { await store.scan() }
        await gate.waitForArrival()
        #expect(store.isScanning)
        store.ask()
        #expect(store.question?.id == plan.id)
        await store.delete(plan)
        #expect(!store.isScanning && store.result?.deletedCount == 3)
        await gate.open()
        await scan.value
        // The late answer of that scan would bring the deleted things back.
        #expect(!store.groups.flatMap(\.rows).contains { $0.id == "swift-build" })
    }

    /// The dashboard shows it, also when the window is closed by then.
    @Test func afterADeletionTheFreeSpaceIsReadAgain() async throws {
        let store = await scannedStore()
        store.ask()
        #expect(disk.readings.isEmpty)
        await store.delete(try #require(store.question))
        #expect(disk.readings.count == 1 && store.space == disk.space)
    }

    @Test func eachDeletionGetsWhatIsAllowedAtThatMoment() async throws {
        let store = await scannedStore()
        store.ask()
        let plan = try #require(store.question)
        access.remove("/Users/me/Projects")
        for tool in ["xcode", "docker"] { access.set(false, tool) }
        await store.delete(plan)
        #expect(sweeper.cleanings.count == 3)
        #expect(sweeper.cleanings.allSatisfy { $0.options.projectRoots == [] && $0.options.ruleIDs == [] })
    }

    @Test func whatIsForbiddenWhileTugDeletesCountsForTheRest() async throws {
        let store = await scannedStore()
        let gate = Gate()
        sweeper.beforeCleaning = { [b] in if $0 == b { await gate.pass() } }
        store.ask()
        let plan = try #require(store.question)
        let cleaning = Task { await store.delete(plan) }
        await gate.waitForArrival()
        access.remove("/Users/me/Projects")
        await gate.open()
        await cleaning.value
        #expect(sweeper.cleanings.map { $0.options.projectRoots?.count } == [1, 1, 0])
    }
}

/// The real engine of dev-sweep, on a made-up home folder. Only tools whose places are all in the home folder may be on here: the
/// others would read, or empty, real files of this Mac.
@MainActor @Suite struct CleanupWithDevSweepTests {
    private let home = try! temporaryFolder().resolvingSymlinksInPath()
    private let access: CleanupAccess
    private let disk: SpyDisk
    private let store: CleanupStore

    init() throws {
        access = CleanupAccess(defaults: MemoryDefaults(), home: home)
        disk = SpyDisk(disk: LocalFileSystem(homeDirectory: home))
        let sweeper = SweepEngine(fileSystem: disk, commands: NoCommands())
        store = CleanupStore(access: access, sweeper: sweeper, app: home.appending(path: "Tug.app"), readSpace: { nil })
        for file in [
            "Projects/shop/package.json", "Projects/shop/node_modules/a.js", "Projects/shop/index.js",
            "Projects-old/shop/package.json", "Projects-old/shop/node_modules/a.js",
            ".npm/_cacache/a", ".npm/keep", ".gradle/caches/a", "Library/Developer/Xcode/DerivedData/A/a",
        ] { try write("text", to: home.appending(path: file)) }
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appending(path: path).path) }
    private func tickAll() { for row in store.groups.flatMap(\.rows) { store.tick(true, row) } }

    @Test func nothingOutsideWhatIsAllowedIsOpenedOrDeleted() async throws {
        access.add([home.appending(path: "Projects")])
        access.set(true, "node")
        await store.scan()
        tickAll()
        store.ask()
        await store.delete(try #require(store.question))
        await store.scan()

        #expect(store.result?.deletedCount == 2 && store.result?.failures == [] && store.groups.isEmpty)
        #expect(!exists("Projects/shop/node_modules") && !exists(".npm/_cacache"))
        for path in [
            "Projects/shop/index.js", "Projects-old/shop/node_modules/a.js", ".npm/keep", ".gradle/caches/a",
            "Library/Developer/Xcode/DerivedData/A/a",
        ] { #expect(exists(path), "\(path) is gone") }
        let allowed = ["Projects", ".npm/_cacache"].map { home.appending(path: $0).path }
        #expect(disk.opened.filter { path in !allowed.contains { path == $0 || path.hasPrefix($0 + "/") } } == [])
        #expect(!disk.opened.isEmpty)
    }

    /// People move a big folder to another disk, and leave a link in its place.
    @Test func whatIsBehindALinkStaysAndTugSaysSo() async throws {
        for (folder, moved) in [(".gradle", "disk/gradle"), ("Projects", "disk/Projects")] {
            if folder == "Projects" { access.add([home.appending(path: folder)]) } else { access.set(true, "android") }
            try FileManager.default.createDirectory(at: home.appending(path: "disk"), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: home.appending(path: folder), to: home.appending(path: moved))
            try FileManager.default.createSymbolicLink(at: home.appending(path: folder), withDestinationURL: home.appending(path: moved))
        }
        await store.scan()
        #expect(store.groups.isEmpty)
        #expect(store.unreadFolders.map(\.path) == ["Projects", ".gradle"].map { home.appending(path: $0).path })
        #expect(store.unreadFolders.allSatisfy { $0.problem == .link })
        // Tug takes the folder that the link leads to.
        access.replace(home.appending(path: "Projects").path, with: home.appending(path: "Projects"))
        await store.scan()
        #expect(store.groups.flatMap(\.rows).flatMap(\.things).map(\.name) == [home.appending(path: "disk/Projects/shop/node_modules").path])
    }

    @Test func whatIsNoLongerAllowedAtTheMomentOfDeletingStays() async throws {
        access.add([home.appending(path: "Projects"), home.appending(path: "Projects-old")])
        await store.scan()
        tickAll()
        store.ask()
        access.remove(home.appending(path: "Projects").path)
        await store.delete(try #require(store.question))

        #expect(exists("Projects/shop/node_modules/a.js") && !exists("Projects-old/shop/node_modules"))
        #expect(store.result?.failures.map(\.reason) == ["it isn't in one of the project folders"])
    }
}

/// The real disk, which records each folder that is opened and each thing that is measured.
private final class SpyDisk: FileSystemReading, @unchecked Sendable {
    private let disk: LocalFileSystem
    private let lock = NSLock()
    private var paths: [String] = []

    init(disk: LocalFileSystem) { self.disk = disk }

    var opened: [String] { lock.withLock { paths } }
    var homeDirectory: URL { disk.homeDirectory }
    func kind(of url: URL) -> ItemKind? { disk.kind(of: url) }
    func isBehindLockedFolder(_ url: URL) -> Bool { disk.isBehindLockedFolder(url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] {
        lock.withLock { paths.append(url.path) }
        return try disk.contentsOfDirectory(at: url)
    }
    func usage(of url: URL) async throws -> DiskUsage {
        lock.withLock { paths.append(url.path) }
        return try await disk.usage(of: url)
    }
}

private struct NoCommands: CommandRunning {
    func run(_ command: [String], timeout: Duration) async throws -> CommandOutput {
        Issue.record("ran \(command)")
        return CommandOutput(status: 127, output: "")
    }
}
