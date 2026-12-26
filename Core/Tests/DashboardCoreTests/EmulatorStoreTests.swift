import Foundation
import Testing
@testable import DashboardCore

/// A store with stand-ins for both platforms, a clock and pauses that only the test moves, and settings and a folder that last as long as
/// the test.
@MainActor final class EmulatorSetup {
    final class Clock { var now = at("2026-12-25T21:41:07Z") }

    let android = FakeTools([.mediumPhone, .oldPhone], png: Data("the screen of an emulator".utf8))
    let apple = FakeTools([.iPhone18Pro, .iPhone17, .iPhoneDuo, .iPadMini], png: Data("the screen of a simulator".utf8))
    let clock = Clock()
    let defaults = MemoryDefaults()
    let pauses = Pauses()
    let trash = Trash()
    /// The person's Documents.
    let documents = try! temporaryFolder()
    var folder: URL { documents.appending(path: "Tug") }
    /// The UDIDs of the simulators whose windows Tug opened.
    private(set) var shown: [String] = []

    func makeStore() -> EmulatorStore {
        EmulatorStore(
            tools: [.android: android, .iOS: apple], folder: CaptureFolder(url: folder) { [trash] in try trash.take($0) }, defaults: defaults,
            timeZone: TimeZone(identifier: "Europe/Lisbon")!, showSimulator: { [weak self] in self?.shown.append($0) },
            now: { [clock] in clock.now }, wait: { [pauses] in await pauses.wait($0) }
        )
    }

    /// One that has read its devices.
    func openStore() async -> EmulatorStore {
        let store = makeStore()
        await store.read()
        return store
    }

    /// 0o500 as when macOS refuses, and 0o700 as when it allows.
    func allow(_ rights: Int, _ url: URL) { try! FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: url.path) }

    deinit {
        for url in [documents, documents.appending(path: "Tug")] {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        try? FileManager.default.removeItem(at: documents)
    }
}

/// What is in it is gone. A test can hold it, and with it the queue of the folder, as macOS does while it asks the person.
final class Trash: @unchecked Sendable {
    private let lock = NSLock()
    private var before: @Sendable () throws -> Void = {}
    var beforeItTakes: @Sendable () throws -> Void {
        get { lock.withLock { before } }
        set { lock.withLock { before = newValue } }
    }

    func take(_ file: URL) throws {
        try beforeItTakes()
        try FileManager.default.removeItem(at: file)
    }
}

/// Keeps every pause until the test ends it, or its task is cancelled.
@MainActor final class Pauses {
    /// Those of these lengths are over at once.
    var skipped: Set<Duration> = []
    private var open: [(id: Int, length: Duration, end: CheckedContinuation<Void, Never>)] = []
    private var count = 0
    /// Those that go on now.
    var lengths: [Duration] { open.map(\.length) }

    func wait(_ length: Duration) async {
        guard !skipped.contains(length) else { return }
        count += 1
        let id = count
        await withTaskCancellationHandler {
            await withCheckedContinuation { if Task.isCancelled { $0.resume() } else { open.append((id, length, $0)) } }
        } onCancel: {
            Task { @MainActor in self.end { $0 == id } }
        }
    }

    /// Ends all pauses of this length.
    func end(_ length: Duration) { end { id in open.contains { $0.id == id && $0.length == length } } }

    private func end(where isOver: (Int) -> Bool) {
        let over = open.filter { isOver($0.id) }
        open.removeAll { pause in over.contains { $0.id == pause.id } }
        for pause in over { pause.end.resume() }
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct EmulatorStoreTests {
    private let setup = EmulatorSetup()
    private var android: FakeTools { setup.android }
    private var apple: FakeTools { setup.apple }
    private var pauses: Pauses { setup.pauses }
    private let mediumPhone = Device.mediumPhone.id
    private let iPhone17 = Device.iPhone17.id
    private let iPadMini = Device.iPadMini.id

    // MARK: The list

    @Test func bothPlatformsAreInOneList() async {
        let store = setup.makeStore()
        #expect(!store.hasRead && store.groups.isEmpty && store.readAt == nil && android.calls.isEmpty)
        await store.read()
        #expect(store.running.isEmpty && store.groups.map(\.title) == ["Android", "iOS 27.2", "iOS 26.2"] && store.runningCount == 0)
        #expect(store.hasRead && store.gaps.isEmpty && !store.needsSetup && store.problem == nil && store.readAt == setup.clock.now && !store.isReading)
    }

    @Test func runningDevicesStayInTheOrderInWhichTheyCameUp() async {
        let store = await setup.openStore()
        apple.set(.starting, iPadMini)
        await store.read()
        await store.start(mediumPhone)
        await store.start(iPhone17)
        apple.set(.on, iPadMini)
        await store.read()
        #expect(store.running.map(\.name) == ["iPad mini (A17 Pro)", "Medium Phone", "iPhone 17"] && store.runningCount == 3)
        #expect(store.groups.flatMap(\.devices).map(\.name) == ["Old Phone", "iPhone 18 Pro", "iPhone Duo"])

        apple.set(.off, iPadMini)
        await store.read()
        await store.start(iPadMini)
        #expect(store.running.map(\.name) == ["Medium Phone", "iPhone 17", "iPad mini (A17 Pro)"])
    }

    @Test func aSearchLeavesTheRightSideAlone() async {
        let store = await setup.openStore()
        await store.start(mediumPhone)
        store.selection = .device(iPhone17)
        store.search = "ipad"
        #expect(store.groups.map(\.title) == ["iOS 26.2"] && store.selectedDevice?.name == "iPhone 17")
        #expect(store.running.isEmpty && store.runningCount == 1)
    }

    @Test func oneThatFailsHidesNothing() async {
        let store = await setup.openStore()
        await store.start(mediumPhone)
        await store.read()
        let first = setup.clock.now
        setup.clock.now += 60
        android.failures = ["devices": .failed("adb is stuck")]
        await store.read()
        #expect(store.problem == "adb is stuck" && store.running.map(\.name) == ["Medium Phone"] && store.readAt == first)
        apple.failures = ["devices": .failed("simctl took too long")]
        await store.read()
        #expect(store.problem == "adb is stuck · simctl took too long" && store.groups.count == 3)

        (android.failures, apple.failures) = ([:], [:])
        await store.read()
        #expect(store.problem == nil && store.readAt == setup.clock.now)
    }

    /// `adb` can be stuck for half a minute.
    @Test func aSlowPlatformHoldsUpNoOther() async {
        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let store = setup.makeStore()
        let reading = Task { await store.read() }
        await until { store.hasRead }
        #expect(store.groups.map(\.title) == ["iOS 27.2", "iOS 26.2"] && store.isReading && store.gaps.isEmpty)
        await gate.open()
        await reading.value
        #expect(store.groups.count == 3 && !store.isReading)
    }

    @Test func whatIsMissingIsSaid() async {
        android.isInstalled = false
        let store = await setup.openStore()
        #expect(store.gaps == [.notInstalled(.android)] && !store.needsSetup && store.groups.count == 2 && store.problem == nil && store.readAt != nil)
        android.isInstalled = true
        android.list = []
        await store.read()
        #expect(store.gaps == [.empty(.android)])
        // The preferences of this one are new, and it has read nothing yet.
        android.isInstalled = false
        apple.isInstalled = false
        let other = setup.makeStore()
        #expect(other.needsSetup && other.hasRead)
        await other.read()
        #expect(other.needsSetup && other.gaps == [.notInstalled(.android), .notInstalled(.iOS)] && android.count("devices") == 1)
        // The person installs them, and comes back.
        android.isInstalled = true
        apple.isInstalled = true
        other.cameToFront()
        await until { other.groups.count == 2 }
        #expect(!other.needsSetup && other.gaps == [.empty(.android)])
    }

    // MARK: Start and stop

    /// `simctl` calls a simulator booted long before it has started.
    @Test func aStartLastsUntilTheToolIsDone() async {
        let store = await setup.openStore()
        let gate = Gate()
        apple.beforeAnswer = { if $0 == "start" { await gate.pass() } }
        let start = Task { await store.start(iPhone17) }
        await until { apple.count("start") == 1 }
        #expect(store.state(of: iPhone17) == .starting && store.running.map(\.id) == [iPhone17])
        apple.set(.on, iPhone17)
        await store.read()
        #expect(store.state(of: iPhone17) == .starting && setup.shown.isEmpty)

        await gate.open()
        await start.value
        #expect(store.state(of: iPhone17) == .running && setup.shown == [iPhone17.name])
    }

    @Test func anAndroidEmulatorHasAWindowOfItsOwn() async {
        let store = await setup.openStore()
        await store.start(mediumPhone)
        #expect(store.state(of: mediumPhone) == .running && setup.shown.isEmpty)
    }

    @Test func aStartThatFailsSaysWhy() async {
        android.failures = ["start": .failed("No space left")]
        let store = await setup.openStore()
        store.selection = .device(mediumPhone)
        await store.start(mediumPhone)
        #expect(store.state(of: mediumPhone) == .off && store.message(of: mediumPhone) == .text("No space left"))
        // The person has seen it.
        store.selection = .device(iPhone17)
        #expect(store.message(of: mediumPhone) == nil)

        // One that was never selected keeps it.
        await store.start(mediumPhone)
        store.selection = .captures
        #expect(store.message(of: mediumPhone) == .text("No space left"))
        android.failures = [:]
        await store.start(mediumPhone)
        #expect(store.message(of: mediumPhone) == nil && store.state(of: mediumPhone) == .running)
    }

    @Test func aToolThatIsGoneSaysSo() async {
        (android.failures, apple.failures) = (["start": .notInstalled], ["start": .notInstalled])
        let store = await setup.openStore()
        await store.start(mediumPhone)
        await store.start(iPhone17)
        #expect(store.message(of: mediumPhone) == .text("The Android Emulator isn’t on this Mac.") && store.message(of: iPhone17) == .text("Xcode isn’t on this Mac."))
        apple.failures = ["start": .cancelled]
        await store.start(iPhone17)
        #expect(store.message(of: iPhone17) == nil && store.state(of: iPhone17) == .off)
    }

    /// Without this, a device would jump back for a moment.
    @Test func aListFromBeforeTheEndDoesntCount() async {
        let store = await setup.openStore()
        for state in [EmulatorStore.State.running, .off] {
            await store.read()
            let gate = Gate()
            let before = android.count("devices")
            android.beforeAnswer = { if $0 == "devices" { await gate.pass() } }
            let reading = Task { await store.read() }
            await until { android.count("devices") == before + 1 }
            // Its answer is already on the way.
            if state == .running { await store.start(mediumPhone) } else { await store.stop(mediumPhone) }
            #expect(store.state(of: mediumPhone) == state)
            await gate.open()
            await reading.value
            #expect(store.state(of: mediumPhone) == state && android.count("devices") == before + 2)
        }
    }

    @Test func twoPressesStartOnce() async {
        let store = await setup.openStore()
        async let first: Void = store.start(mediumPhone)
        async let second: Void = store.start(mediumPhone)
        _ = await (first, second)
        #expect(android.count("start") == 1)
        async let third: Void = store.stop(mediumPhone)
        async let fourth: Void = store.stop(mediumPhone)
        async let fifth: Void = store.start(mediumPhone)
        _ = await (third, fourth, fifth)
        #expect(android.count("stop") == 1 && android.count("start") <= 2)
    }

    @Test func aDeviceThatStopsCantStart() async {
        let store = await setup.openStore()
        await store.start(mediumPhone)
        let gate = Gate()
        android.beforeAnswer = { if $0 == "stop" { await gate.pass() } }
        let stop = Task { await store.stop(mediumPhone) }
        await until { store.state(of: mediumPhone) == .stopping }
        await store.read()
        #expect(store.state(of: mediumPhone) == .stopping && store.running.count == 1)
        await store.start(mediumPhone)
        await gate.open()
        await stop.value
        #expect(store.state(of: mediumPhone) == .off && store.running.isEmpty && android.count("start") == 1)
    }

    @Test func aStartOutlivesTheWindow() async {
        let store = await setup.openStore()
        store.opened()
        let gate = Gate()
        apple.beforeAnswer = { if $0 == "start" { await gate.pass() } }
        let start = Task { await store.start(iPhone17) }
        await until { store.state(of: iPhone17) == .starting }
        store.closed()
        start.cancel()
        await gate.open()
        await start.value
        store.opened()
        #expect(store.state(of: iPhone17) == .running && store.message(of: iPhone17) == nil)
        store.closed()
    }

    // MARK: The selection

    @Test func itOpensOnTheDeviceOfLastTime() async {
        let store = await setup.openStore()
        #expect(store.selection == nil && store.selectedDevice == nil)
        store.selection = .device(iPadMini)
        store.selection = .captures
        #expect(store.selectedDevice == nil)

        var second = await setup.openStore()
        #expect(second.selectedDevice?.name == "iPad mini (A17 Pro)")
        // If that one is off and another one runs, that one.
        apple.set(.on, iPhone17)
        second = await setup.openStore()
        #expect(second.selectedDevice?.name == "iPhone 17")
        second.selection = .device(iPadMini)
        apple.set(.on, iPadMini)
        second = await setup.openStore()
        #expect(second.selectedDevice?.name == "iPad mini (A17 Pro)")
        apple.list.removeAll { [iPadMini, iPhone17].contains($0.id) }
        second = await setup.openStore()
        #expect(second.selection == nil && second.selectedDevice == nil)
    }

    /// It looks again each time that the window opens. An answer from before that doesn't count.
    @Test func itOpensOnADeviceThatCameUpMeanwhile() async {
        let store = await setup.openStore()
        store.selection = .device(iPadMini)
        let gate = Gate()
        apple.beforeAnswer = { _ in await gate.pass() }
        store.opened()
        await until { apple.count("devices") == 2 }
        store.closed()
        apple.set(.on, iPhone17)
        store.opened()
        await until { android.count("devices") == 3 }
        await gate.open()
        await until { store.state(of: iPhone17) == .running }
        #expect(store.selectedDevice?.name == "iPhone 17")
        store.closed()
    }

    @Test func thePersonsOwnChoiceStays() async {
        apple.set(.on, iPhone17)
        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let store = setup.makeStore()
        let reading = Task { await store.read() }
        await until { store.hasRead }
        store.selection = .device(Device.iPhone18Pro.id)
        await gate.open()
        await reading.value
        #expect(store.selectedDevice?.name == "iPhone 18 Pro")
    }

    // MARK: Again and again

    @Test func itReadsEvery5SecondsWhileSomeoneLooks() async {
        let store = setup.makeStore()
        store.opened()
        // Each platform has its own, and so has the folder.
        await until { pauses.lengths.count == 3 }
        #expect(Set(pauses.lengths) == [.seconds(5)] && android.count("devices") == 1 && apple.count("devices") == 1)
        pauses.end(.seconds(5))
        await until { android.count("devices") == 2 && apple.count("devices") == 2 && pauses.lengths.count == 3 }
        #expect(pauses.lengths.count == 3 && !store.isReading)

        store.isVisible = false
        await until { pauses.lengths.isEmpty }
        #expect(pauses.lengths.isEmpty && android.count("devices") == 2)
        store.isVisible = true
        await until { pauses.lengths.count == 3 }
        #expect(android.count("devices") == 3 && apple.count("devices") == 3)
        store.closed()
        await until { pauses.lengths.isEmpty }
        #expect(!store.isVisible && pauses.lengths.isEmpty)
    }

    @Test func theFrontAndRefreshReadAtOnce() async {
        let store = await setup.openStore()
        store.cameToFront()
        await until { android.count("devices") == 2 }
        store.refresh()
        #expect(store.isReading)
        await until { !store.isReading }
        #expect(android.count("devices") == 3 && apple.count("devices") == 3)
    }

    /// The answer that is on its way may be from before what they want to see.
    @Test func whoAsksDuringAReadingGetsTheNextOne() async {
        let store = setup.makeStore()
        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let first = Task { await store.read() }
        await until { android.count("devices") == 1 }
        android.set(.on, mediumPhone)
        let second = Task { await store.read() }
        await until { apple.count("devices") == 2 }
        await gate.open()
        await second.value
        await first.value
        #expect(store.state(of: mediumPhone) == .running && android.count("devices") == 2)
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct EmulatorCaptureTests {
    private static let selection: Duration = .milliseconds(300)
    private let setup = EmulatorSetup()
    private var android: FakeTools { setup.android }
    private var apple: FakeTools { setup.apple }
    private var pauses: Pauses { setup.pauses }
    private let mediumPhone = Device.mediumPhone.id
    private let iPhone17 = Device.iPhone17.id
    private let duo = Device.iPhoneDuo.id

    /// With one device that runs, and is selected. The 0.3 seconds of a selection are over at once.
    private func openStore(with id: Device.ID) async -> EmulatorStore {
        (id.platform == .android ? android : apple).set(.on, id)
        pauses.skipped = [Self.selection]
        return await setup.openStore()
    }

    /// Holds the first call that starts like this.
    private func hold(_ call: String, of tools: FakeTools) -> Gate {
        let gate = Gate()
        let before = tools.count(call)
        tools.beforeAnswer = { [unowned tools] in if $0.hasPrefix(call), tools.count(call) == before + 1 { await gate.pass() } }
        return gate
    }

    private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: setup.folder.path).sorted() }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    // MARK: The picture

    @Test func aSelectionTakesOnePicture() async {
        apple.set(.on, iPhone17)
        let store = await setup.openStore()
        #expect(store.selectedDevice?.id == iPhone17 && !store.isTakingPicture)
        let taking = Task { await store.takePicture() }
        await until { pauses.lengths == [Self.selection] }
        #expect(apple.count("screenshot") == 0 && store.isTakingPicture && store.picture == nil)
        pauses.end(Self.selection)
        await taking.value
        for _ in 0..<3 { await store.read() }
        #expect(apple.calls(of: iPhone17) == ["screenshot outer"] && !store.isTakingPicture)
        #expect(store.picture == .init(png: apple.png, takenAt: setup.clock.now) && store.pictureProblem == nil)
    }

    @Test func passingARowTakesNone() async {
        apple.set(.on, iPhone17)
        let store = await setup.openStore()
        let passing = Task { await store.takePicture() }
        await until { pauses.lengths == [Self.selection] }
        passing.cancel()
        await passing.value
        #expect(apple.count("screenshot") == 0 && store.picture == nil && !store.isTakingPicture)
    }

    @Test func aDeviceThatIsOffHasNoPicture() async {
        pauses.skipped = [Self.selection]
        let store = await setup.openStore()
        await store.takePicture()
        store.selection = .device(iPhone17)
        await store.takePicture()
        #expect(apple.count("screenshot") == 0 && !store.isTakingPicture)
    }

    @Test func thePictureComesWhenItCanBeSeen() async {
        let store = await setup.openStore()
        store.selection = .device(duo)
        var triggers = [store.pictureTrigger]
        await store.start(duo)
        triggers.append(store.pictureTrigger)
        store.cameToFront()
        triggers.append(store.pictureTrigger)
        store.refresh()
        triggers.append(store.pictureTrigger)
        store.show(.inner, of: duo)
        triggers.append(store.pictureTrigger)
        await store.read()
        triggers.append(store.pictureTrigger)
        #expect(zip(triggers, triggers.dropFirst()).map { $0 != $1 } == [true, true, true, true, false])
    }

    /// On a busy Mac, one of a simulator can take 30 seconds.
    @Test func comingBackDoesntStartAPictureOver() async {
        let store = await openStore(with: iPhone17)
        let gate = hold("screenshot", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("screenshot") == 1 }
        let trigger = store.pictureTrigger
        store.cameToFront()
        #expect(store.pictureTrigger == trigger && store.isTakingPicture)
        store.refresh()
        #expect(store.pictureTrigger != trigger)
        await gate.open()
        await taking.value
    }

    /// Until then, the Apple logo shows. A home screen that doesn't come is no reason to show nothing.
    @Test func afterAStartItWaitsForTheHomeScreen() async {
        pauses.skipped = [Self.selection]
        let store = await setup.openStore()
        store.selection = .device(iPhone17)
        await store.start(iPhone17)
        let gate = hold("home screen", of: apple)
        apple.failures = ["home screen": .failed("It took too long")]
        let taking = Task { await store.takePicture() }
        await until { apple.count("home screen") == 1 }
        #expect(apple.calls(of: iPhone17) == ["start", "home screen"] && store.isTakingPicture)
        await gate.open()
        await taking.value
        #expect(store.picture != nil && store.pictureProblem == nil)
        await store.takePicture()
        #expect(apple.calls(of: iPhone17) == ["start", "home screen", "screenshot outer", "screenshot outer"])
    }

    /// Another row for a moment, and back.
    @Test func whoLeavesDuringTheStartGetsNoLogoLater() async {
        pauses.skipped = [Self.selection]
        let store = await setup.openStore()
        store.selection = .device(iPhone17)
        await store.start(iPhone17)
        let gate = hold("home screen", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("home screen") == 1 }
        taking.cancel()
        await gate.open()
        await taking.value
        await store.takePicture()
        #expect(apple.calls(of: iPhone17) == ["start", "home screen", "home screen", "screenshot outer"])
    }

    @Test func aSlowPictureHoldsUpNothing() async {
        let store = await openStore(with: iPhone17)
        let gate = hold("screenshot", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("screenshot") == 1 }
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 1 && store.isTakingPicture)
        await store.stop(iPhone17)
        await store.read()
        #expect(store.state(of: iPhone17) == .off && !store.isTakingPicture)
        await gate.open()
        await taking.value
    }

    @Test func aDeviceThatWentOffHasNoPictureAnyMore() async {
        let store = await openStore(with: iPhone17)
        await store.takePicture()
        #expect(store.picture != nil)
        await store.stop(iPhone17)
        #expect(store.picture == nil)

        await store.start(iPhone17)
        let gate = hold("screenshot", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("screenshot") == 2 }
        #expect(store.picture == nil && store.isTakingPicture)
        await gate.open()
        await taking.value
        #expect(store.picture != nil)
        // The next time that the window opens, it is an old one.
        store.closed()
        #expect(store.picture == nil)
    }

    @Test(arguments: [true, false]) func aLateAnswerShowsNowhere(goesOff: Bool) async {
        let store = await openStore(with: iPhone17)
        let gate = hold("screenshot", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("screenshot") == 1 }
        if goesOff {
            apple.set(.off, iPhone17)
            await store.read()
        } else {
            store.selection = .device(Device.iPhone18Pro.id)
        }
        await gate.open()
        await taking.value
        #expect(store.picture == nil && !store.isTakingPicture)
        store.selection = .device(iPhone17)
        #expect(store.picture == nil)
    }

    @Test func aDuoHasAPictureOfEachScreen() async {
        let store = await openStore(with: duo)
        await store.takePicture()
        store.show(.inner, of: duo)
        #expect(store.picture == nil && store.screen(of: duo) == .inner && store.screen(of: iPhone17) == .outer)
        await store.takePicture()
        #expect(apple.calls(of: duo) == ["screenshot outer", "screenshot inner"] && store.picture != nil)
        await store.takeScreenshot(duo)
        #expect(apple.calls(of: duo).last == "screenshot inner")
    }

    @Test func whyThereIsNoPictureShows() async {
        let store = await openStore(with: iPhone17)
        await store.takePicture()
        apple.failures = ["screenshot": .failed("simctl took too long")]
        await store.takePicture()
        #expect(store.pictureProblem == "simctl took too long" && store.picture != nil && store.message(of: iPhone17) == nil)

        apple.failures = [:]
        let trigger = store.pictureTrigger
        store.takePictureAgain()
        #expect(store.pictureTrigger != trigger)
        await store.takePicture()
        #expect(store.pictureProblem == nil)
    }

    @Test func aPictureIsNoCapture() async {
        let store = await openStore(with: iPhone17)
        await store.takePicture()
        await store.read()
        #expect(!exists(setup.folder) && store.captures == nil && store.capturesProblem == nil)
    }

    // MARK: Screenshots

    @Test func aScreenshotGoesIntoTheFolder() async throws {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        let capture = try #require(store.captures?.first)
        #expect(store.captures?.count == 1 && capture.name == "iPhone 17 (iOS 27.2) 2026-12-25 at 21.41.07" && capture.kind == .screenshot)
        #expect(capture.madeAt == setup.clock.now && capture.isOf(.iPhone17) && store.folder.path == setup.folder.path)
        #expect(try Data(contentsOf: capture.url) == apple.png)
        #expect(store.picture == .init(png: apple.png, takenAt: setup.clock.now) && store.message(of: iPhone17) == nil)
    }

    @Test func withoutAccessNothingIsTaken() async {
        let store = await openStore(with: iPhone17)
        setup.allow(0o500, setup.documents)
        await store.takeScreenshot(iPhone17)
        #expect(store.message(of: iPhone17) == .noAccess && apple.count("screenshot") == 0 && store.captures == nil && !store.isTakingScreenshot(iPhone17))
        setup.allow(0o700, setup.documents)
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
    }

    @Test func aScreenshotThatFailsSaysWhy() async throws {
        apple.failures = ["screenshot": .failed("simctl took too long")]
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        #expect(store.message(of: iPhone17) == .text("simctl took too long") && store.captures == [] && store.picture == nil)
        // The device can't save there any more.
        apple.failures = [:]
        try FileManager.default.removeItem(at: setup.folder)
        try write("a file", to: setup.folder)
        await store.takeScreenshot(iPhone17)
        guard case .text = store.message(of: iPhone17) else { Issue.record("no reason"); return }
        #expect(apple.count("screenshot") == 1)
    }

    @Test func twoPressesTakeOneScreenshot() async {
        let store = await openStore(with: iPhone17)
        let gate = hold("screenshot", of: apple)
        let first = Task { await store.takeScreenshot(iPhone17) }
        await until { apple.count("screenshot") == 1 }
        #expect(store.isTakingScreenshot(iPhone17) && !store.isTakingScreenshot(duo))
        await store.takeScreenshot(iPhone17)
        await gate.open()
        await first.value
        #expect(store.captures?.count == 1 && apple.count("screenshot") == 1 && !store.isTakingScreenshot(iPhone17))
    }

    /// The person can close the window at once.
    @Test func aScreenshotOutlivesTheWindow() async {
        let store = await openStore(with: iPhone17)
        let gate = hold("screenshot", of: apple)
        let taking = Task { await store.takeScreenshot(iPhone17) }
        await until { apple.count("screenshot") == 1 }
        taking.cancel()
        store.closed()
        await gate.open()
        await taking.value
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
    }

    @Test func anotherPressAfterADeletedFolder() async throws {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        try FileManager.default.removeItem(at: setup.folder)
        await store.read()
        #expect(store.captures == nil && store.capturesProblem == nil)
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 1)
    }

    // MARK: The folder

    /// Before, Tug doesn't look into Documents.
    @Test func aFolderFromBeforeShowsOnlyAfterTheFirstCapture() async throws {
        try write("a picture", to: setup.folder.appending(path: "mine.png"))
        let store = await openStore(with: iPhone17)
        #expect(store.captures == nil)
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 2)
        let second = await setup.openStore()
        #expect(second.captures?.count == 2)
    }

    @Test func theListFollowsTheFolder() async throws {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        await store.takeScreenshot(iPhone17)
        let names = try files()
        #expect(names.count == 2)
        try FileManager.default.moveItem(at: setup.folder.appending(path: names[0]), to: setup.folder.appending(path: "login.png"))
        try FileManager.default.removeItem(at: setup.folder.appending(path: names[1]))
        await store.read()
        #expect(store.captures?.map(\.name) == ["login"])
    }

    @Test func aFolderThatCantBeReadDoesntLookEmpty() async {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        setup.allow(0o000, setup.folder)
        await store.read()
        #expect(store.capturesProblem == .noAccess)
        setup.allow(0o700, setup.folder)
        await store.read()
        #expect(store.capturesProblem == nil && store.captures?.count == 1)
    }

    @Test func aCaptureGoesToTheTrash() async throws {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        let capture = try #require(store.captures?.first)
        setup.trash.beforeItTakes = { throw CocoaError(.fileWriteNoPermission) }
        await store.moveToTrash(capture)
        #expect(store.captures == [capture] && store.trashProblem == "macOS doesn’t let Tug move “\(capture.url.lastPathComponent)” to the Trash.")
        store.trashProblem = nil
        setup.trash.beforeItTakes = {}
        await store.moveToTrash(capture)
        #expect(try store.captures == [] && files().isEmpty && store.trashProblem == nil)
    }

    /// macOS holds a look into Documents until the person has answered.
    @Test func theFolderHoldsUpNoDevice() async throws {
        let store = await openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        let capture = try #require(store.captures?.first)
        let answer = DispatchSemaphore(value: 0)
        setup.trash.beforeItTakes = { answer.wait() }
        let asking = Task { await store.moveToTrash(capture) }
        apple.set(.on, duo)
        store.cameToFront()
        await until { store.running.count == 2 }
        #expect(store.running.count == 2)
        answer.signal()
        await asking.value
    }
}
