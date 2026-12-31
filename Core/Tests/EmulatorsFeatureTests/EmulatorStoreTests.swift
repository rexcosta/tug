import Foundation
import Testing
import TestSupport
@testable import EmulatorsFeature

/// A store with stand-ins for both platforms, a clock and pauses that only the test moves, and settings and a folder that last as long as
/// the test.
@MainActor final class EmulatorSetup {
    final class Clock { var now = at("2026-12-25T21:41:07Z") }

    /// How long a row has to be selected before its picture is taken.
    static let selection: Duration = .milliseconds(300)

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
            plays: { (try? Data(contentsOf: $0)) == FakeRecording.wholeVideo }, now: { [clock] in clock.now }, wait: { [pauses] in await pauses.wait($0) }
        )
    }

    /// One that has read its devices, and has a window. Nobody can see that, so the store reads only when a test asks.
    func openStore() async -> EmulatorStore {
        let store = makeStore()
        store.opened()
        store.isVisible = false
        await store.read()
        return store
    }

    /// With one device that runs, and is selected. The 0.3 seconds of a selection are over at once.
    func openStore(with id: Device.ID) async -> EmulatorStore {
        (id.platform == .android ? android : apple).set(.on, id)
        pauses.skipped = [Self.selection]
        return await openStore()
    }

    /// Holds the first call that starts like this.
    func hold(_ call: String, of tools: FakeTools) -> Gate {
        let gate = Gate()
        let before = tools.count(call)
        tools.beforeAnswer = { [unowned tools] in if $0.hasPrefix(call), tools.count(call) == before + 1 { await gate.pass() } }
        return gate
    }

    /// 0o500 as when macOS refuses, and 0o700 as when it allows.
    func allow(_ rights: Int, _ url: URL) { try! FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: url.path) }

    deinit {
        for url in [documents, documents.appending(path: "Tug")] {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        try? FileManager.default.removeItem(at: documents)
        // A video that isn't saved is still in its temporary folder.
        for file in android.videoFiles + apple.videoFiles { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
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

    /// They are under Running too, but only these have the green dot.
    @Test func onlyThoseThatRunAreCounted() async {
        let store = await setup.openStore()
        await store.start(mediumPhone)
        apple.set(.starting, iPhone17)
        apple.set(.stopping, iPadMini)
        await store.read()
        #expect(store.running.map(\.name) == ["Medium Phone", "iPhone 17", "iPad mini (A17 Pro)"] && store.runningCount == 1)

        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        async let stop: Void = store.stop(mediumPhone)
        await until { store.state(of: mediumPhone) == .stopping }
        #expect(store.runningCount == 0)
        await gate.open()
        await stop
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

    /// The dashboard reads while the window is closed. If Tug chose then, nobody would know any more which device the person selected last.
    @Test func itChoosesOnlyForTheWindow() async {
        setup.defaults.set("\(iPadMini)", forKey: "lastDevice")
        apple.set(.on, iPhone17)
        let store = setup.makeStore()
        await store.read()
        #expect(store.selection == nil && setup.defaults.string(forKey: "lastDevice") == "\(iPadMini)")

        // A window that closes before both have answered.
        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        store.opened()
        await until { android.count("devices") == 2 }
        store.closed()
        await gate.open()
        await store.read()
        #expect(store.selection == nil && setup.defaults.string(forKey: "lastDevice") == "\(iPadMini)")
    }

    @Test func thePersonsOwnChoiceStays() async {
        apple.set(.on, iPhone17)
        let gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let store = setup.makeStore()
        store.opened()
        await until { store.hasRead }
        store.selection = .device(Device.iPhone18Pro.id)
        await gate.open()
        await store.read()
        #expect(store.selectedDevice?.name == "iPhone 18 Pro")
        store.closed()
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
    private let setup = EmulatorSetup()
    private var android: FakeTools { setup.android }
    private var apple: FakeTools { setup.apple }
    private var pauses: Pauses { setup.pauses }
    private let mediumPhone = Device.mediumPhone.id
    private let iPhone17 = Device.iPhone17.id
    private let duo = Device.iPhoneDuo.id

    private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: setup.folder.path).sorted() }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    // MARK: The picture

    @Test func aSelectionTakesOnePicture() async {
        apple.set(.on, iPhone17)
        let store = await setup.openStore()
        #expect(store.selectedDevice?.id == iPhone17 && !store.isTakingPicture)
        let taking = Task { await store.takePicture() }
        await until { pauses.lengths == [EmulatorSetup.selection] }
        #expect(apple.count("screenshot") == 0 && store.isTakingPicture && store.picture == nil)
        pauses.end(EmulatorSetup.selection)
        await taking.value
        for _ in 0..<3 { await store.read() }
        #expect(apple.calls(of: iPhone17) == ["screenshot outer"] && !store.isTakingPicture)
        #expect(store.picture == .init(png: apple.png, takenAt: setup.clock.now) && store.pictureProblem == nil)
    }

    @Test func passingARowTakesNone() async {
        apple.set(.on, iPhone17)
        let store = await setup.openStore()
        let passing = Task { await store.takePicture() }
        await until { pauses.lengths == [EmulatorSetup.selection] }
        passing.cancel()
        await passing.value
        #expect(apple.count("screenshot") == 0 && store.picture == nil && !store.isTakingPicture)
    }

    @Test func aDeviceThatIsOffHasNoPicture() async {
        pauses.skipped = [EmulatorSetup.selection]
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
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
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
        pauses.skipped = [EmulatorSetup.selection]
        let store = await setup.openStore()
        store.selection = .device(iPhone17)
        await store.start(iPhone17)
        let gate = setup.hold("home screen", of: apple)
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
        pauses.skipped = [EmulatorSetup.selection]
        let store = await setup.openStore()
        store.selection = .device(iPhone17)
        await store.start(iPhone17)
        let gate = setup.hold("home screen", of: apple)
        let taking = Task { await store.takePicture() }
        await until { apple.count("home screen") == 1 }
        taking.cancel()
        await gate.open()
        await taking.value
        await store.takePicture()
        #expect(apple.calls(of: iPhone17) == ["start", "home screen", "home screen", "screenshot outer"])
    }

    @Test func aSlowPictureHoldsUpNothing() async {
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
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
        let store = await setup.openStore(with: iPhone17)
        await store.takePicture()
        #expect(store.picture != nil)
        await store.stop(iPhone17)
        #expect(store.picture == nil)

        await store.start(iPhone17)
        let gate = setup.hold("screenshot", of: apple)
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
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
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

    /// Asked for before the device stopped and started again. It is a capture all the same.
    @Test func aScreenshotOfTheTimeBeforeIsNoPicture() async {
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
        let taking = Task { await store.takeScreenshot(iPhone17) }
        await until { apple.count("screenshot") == 1 }
        await store.stop(iPhone17)
        await store.start(iPhone17)
        await gate.open()
        await taking.value
        #expect(store.picture == nil && store.captures?.count == 1)
        await store.takeScreenshot(iPhone17)
        #expect(store.picture != nil)
    }

    @Test func aDuoHasAPictureOfEachScreen() async {
        let store = await setup.openStore(with: duo)
        await store.takePicture()
        store.show(.inner, of: duo)
        #expect(store.picture == nil && store.screen(of: duo) == .inner && store.screen(of: iPhone17) == .outer)
        await store.takePicture()
        #expect(apple.calls(of: duo) == ["screenshot outer", "screenshot inner"] && store.picture != nil)
        await store.takeScreenshot(duo)
        #expect(apple.calls(of: duo).last == "screenshot inner")
    }

    @Test func whyThereIsNoPictureShows() async {
        let store = await setup.openStore(with: iPhone17)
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
        let store = await setup.openStore(with: iPhone17)
        await store.takePicture()
        await store.read()
        #expect(!exists(setup.folder) && store.captures == nil && store.capturesProblem == nil)
    }

    // MARK: Screenshots

    @Test func aScreenshotGoesIntoTheFolder() async throws {
        let store = await setup.openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        let capture = try #require(store.captures?.first)
        #expect(store.captures?.count == 1 && capture.name == "iPhone 17 (iOS 27.2) 2026-12-25 at 21.41.07" && capture.kind == .screenshot)
        #expect(capture.madeAt == setup.clock.now && capture.isOf(.iPhone17) && store.folder.path == setup.folder.path)
        #expect(try Data(contentsOf: capture.url) == apple.png)
        #expect(store.picture == .init(png: apple.png, takenAt: setup.clock.now) && store.message(of: iPhone17) == nil)
    }

    @Test func withoutAccessNothingIsTaken() async {
        let store = await setup.openStore(with: iPhone17)
        setup.allow(0o500, setup.documents)
        await store.takeScreenshot(iPhone17)
        #expect(store.message(of: iPhone17) == .noAccess && apple.count("screenshot") == 0 && store.captures == nil && !store.isTakingScreenshot(iPhone17))
        setup.allow(0o700, setup.documents)
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
    }

    @Test func aScreenshotThatFailsSaysWhy() async throws {
        apple.failures = ["screenshot": .failed("simctl took too long")]
        let store = await setup.openStore(with: iPhone17)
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
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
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
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("screenshot", of: apple)
        let taking = Task { await store.takeScreenshot(iPhone17) }
        await until { apple.count("screenshot") == 1 }
        taking.cancel()
        store.closed()
        await gate.open()
        await taking.value
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
    }

    @Test func anotherPressAfterADeletedFolder() async throws {
        let store = await setup.openStore(with: iPhone17)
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
        let store = await setup.openStore(with: iPhone17)
        #expect(store.captures == nil)
        await store.takeScreenshot(iPhone17)
        #expect(store.captures?.count == 2)
        let second = await setup.openStore()
        #expect(second.captures?.count == 2)
    }

    /// What a Tug from before this module saved. If a key changes, the window opens on another device, and the captures don't show.
    @Test func whatWasSavedBeforeStillCounts() async throws {
        setup.defaults.set("iOS \(Device.iPadMini.id.name)", forKey: "lastDevice")
        setup.defaults.set(true, forKey: "hasCaptureFolder")
        try write("a picture", to: setup.folder.appending(path: "mine.png"))
        let store = await setup.openStore()
        #expect(store.selectedDevice?.name == "iPad mini (A17 Pro)" && store.captures?.map(\.name) == ["mine"])
    }

    @Test func theListFollowsTheFolder() async throws {
        let store = await setup.openStore(with: iPhone17)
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
        let store = await setup.openStore(with: iPhone17)
        await store.takeScreenshot(iPhone17)
        setup.allow(0o000, setup.folder)
        await store.read()
        #expect(store.capturesProblem == .noAccess)
        setup.allow(0o700, setup.folder)
        await store.read()
        #expect(store.capturesProblem == nil && store.captures?.count == 1)
    }

    @Test func aCaptureGoesToTheTrash() async throws {
        let store = await setup.openStore(with: iPhone17)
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
        let store = await setup.openStore(with: iPhone17)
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

@MainActor @Suite(.timeLimit(.minutes(1))) struct EmulatorVideoTests {
    private let setup = EmulatorSetup()
    private var android: FakeTools { setup.android }
    private var apple: FakeTools { setup.apple }
    private var pauses: Pauses { setup.pauses }
    private let mediumPhone = Device.mediumPhone.id
    private let oldPhone = Device.oldPhone.id
    private let iPhone17 = Device.iPhone17.id

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    /// Whether the folder that a video had to itself is gone.
    private func leftNothing(_ tools: FakeTools) -> Bool { !tools.videoFiles.isEmpty && !tools.videoFiles.contains { exists($0.deletingLastPathComponent()) } }
    private let startedAgain = EmulatorStore.Message.text(
        "The simulator started again, so the recording ended. The video is saved up to that point."
    )

    // MARK: From the start to the folder

    @Test func aVideoIsSavedWhenItEnds() async throws {
        let store = await setup.openStore(with: iPhone17)
        #expect(store.video(of: iPhone17) == nil && !store.isRecording)
        let start = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 1 }
        #expect(store.video(of: iPhone17) == .starting && store.isRecording && store.video(of: mediumPhone) == nil)
        setup.clock.now += 2
        let began = setup.clock.now
        await start.open()
        await starting.value
        #expect(store.video(of: iPhone17) == .running(since: began) && store.state(of: iPhone17) == .running)

        setup.clock.now += 42
        let end = setup.hold("end", of: apple)
        let stopping = Task { await store.stopRecording(iPhone17) }
        await until { apple.count("end") == 1 }
        await store.read()
        // One that isn't complete yet is nowhere in the list.
        #expect(store.video(of: iPhone17) == .saving && store.isRecording && store.captures == [])
        await end.open()
        await stopping.value
        #expect(store.video(of: iPhone17) == nil && !store.isRecording && store.message(of: iPhone17) == nil)
        let capture = try #require(store.captures?.first)
        #expect(capture.url.lastPathComponent == "iPhone 17 (iOS 27.2) 2026-12-25 at 21.41.07.mov" && capture.kind == .video && capture.madeAt == began)
        #expect(try Data(contentsOf: capture.url) == Data("start and end".utf8))
        #expect(store.captures?.count == 1 && leftNothing(apple))
    }

    @Test func androidMakesMP4() async {
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        #expect(store.captures?.map(\.url.lastPathComponent) == ["Medium Phone (API 36) 2026-12-25 at 21.41.07.mp4"])
    }

    @Test func aVideoIsOfTheScreenThatShows() async {
        let duo = Device.iPhoneDuo.id
        let store = await setup.openStore(with: duo)
        store.show(.inner, of: duo)
        await store.startRecording(duo)
        await store.stopRecording(duo)
        #expect(apple.calls(of: duo) == ["record inner", "end"])
    }

    @Test func withoutAccessNothingIsRecorded() async {
        let store = await setup.openStore(with: iPhone17)
        setup.allow(0o500, setup.documents)
        await store.startRecording(iPhone17)
        #expect(store.message(of: iPhone17) == .noAccess && apple.count("record") == 0 && !store.isRecording)
        setup.allow(0o700, setup.documents)
        await store.startRecording(iPhone17)
        #expect(store.message(of: iPhone17) == nil && store.isRecording)
        await store.stopRecording(iPhone17)
        #expect(store.captures?.count == 1)
    }

    @Test func aStartThatFailsSaysWhy() async {
        apple.failures = ["record": .failed("Recording isn’t supported")]
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        #expect(store.message(of: iPhone17) == .text("Recording isn’t supported") && !store.isRecording && leftNothing(apple))
        // Nothing is lost by that, so the device stops.
        let gate = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 2 }
        let stopping = Task { await store.stop(iPhone17) }
        await gate.open()
        await starting.value
        await stopping.value
        #expect(store.state(of: iPhone17) == .off && apple.count("end") == 0)
    }

    @Test func aDeviceThatIsOffRecordsNothing() async {
        let store = await setup.openStore()
        await store.startRecording(iPhone17)
        await store.stopRecording(iPhone17)
        #expect(!store.isRecording && apple.calls(of: iPhone17).isEmpty && !exists(setup.folder))
    }

    @Test func twoPressesRecordOnce() async {
        let store = await setup.openStore(with: iPhone17)
        async let first: Void = store.startRecording(iPhone17)
        async let second: Void = store.startRecording(iPhone17)
        _ = await (first, second)
        async let third: Void = store.stopRecording(iPhone17)
        async let fourth: Void = store.stopRecording(iPhone17)
        _ = await (third, fourth)
        #expect(apple.count("record") == 1 && apple.count("end") == 1 && store.captures?.count == 1)
    }

    @Test func twoDevicesRecordAtTheSameTime() async {
        android.set(.on, mediumPhone)
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        await store.startRecording(mediumPhone)
        // A screenshot does them no harm.
        await store.takeScreenshot(iPhone17)
        #expect(store.video(of: iPhone17) != nil && store.video(of: mediumPhone) != nil && store.captures?.map(\.kind) == [.screenshot])
        await store.stopRecording(iPhone17)
        #expect(store.isRecording)
        await store.stopRecording(mediumPhone)
        #expect(!store.isRecording && store.captures?.count == 3)
    }

    // MARK: What ends a video

    @Test func stopSavesFirst() async {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        async let first: Void = store.stop(iPhone17)
        async let second: Void = store.stop(iPhone17)
        _ = await (first, second)
        #expect(apple.calls(of: iPhone17) == ["record outer", "end", "stop"] && store.captures?.count == 1 && store.state(of: iPhone17) == .off)
    }

    @Test func stopWaitsForAStart() async {
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 1 }
        let stopping = Task { await store.stop(iPhone17) }
        await store.read()
        #expect(store.state(of: iPhone17) == .running && store.video(of: iPhone17) == .starting)
        await gate.open()
        await starting.value
        await stopping.value
        #expect(apple.calls(of: iPhone17) == ["record outer", "end", "stop"] && store.captures?.count == 1 && store.state(of: iPhone17) == .off)
    }

    /// A copy can fail. The whole video is still on the emulator then, as long as Tug holds its recording.
    @Test func aVideoStaysOnTheEmulatorUntilItIsCopied() async {
        android.failures = ["end": .failed("adb is stuck")]
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stop(mediumPhone)
        let message = EmulatorStore.Message.videoOnEmulator(reason: "adb is stuck")
        #expect(store.state(of: mediumPhone) == .running && android.count("stop") == 0 && !store.isRecording)
        #expect(store.message(of: mediumPhone) == message && android.heldRecordings == 1 && store.captures == [])
        // Until then, nothing takes the message away.
        await store.takeScreenshot(mediumPhone)
        store.selection = .device(oldPhone)
        store.selection = .device(mediumPhone)
        await store.saveAgain(mediumPhone)
        #expect(store.message(of: mediumPhone) == message && android.heldRecordings == 1 && android.count("end") == 2)

        android.failures = [:]
        let gate = setup.hold("end", of: android)
        let saving = Task { await store.saveAgain(mediumPhone) }
        await until { android.count("end") == 3 }
        #expect(store.video(of: mediumPhone) == .saving && store.message(of: mediumPhone) == nil)
        await gate.open()
        await saving.value
        #expect(store.message(of: mediumPhone) == nil && store.captures?.count { $0.kind == .video } == 1 && leftNothing(android))
        await until { android.heldRecordings == 0 }
        #expect(android.heldRecordings == 0)
    }

    @Test func aVideoOnAnEmulatorGoesWithIt() async {
        android.failures = ["end": .failed("adb is stuck")]
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        // The message has said so, and one press is enough.
        await store.stop(mediumPhone)
        #expect(store.state(of: mediumPhone) == .off && android.count("end") == 1)
        let message = EmulatorStore.Message.text("The video is lost: The emulator went off before Tug could copy it.")
        await until { store.message(of: mediumPhone) == message }
        #expect(store.message(of: mediumPhone) == message)
        await until { android.heldRecordings == 0 }
        #expect(android.heldRecordings == 0 && leftNothing(android))
        await store.start(mediumPhone)
        #expect(store.message(of: mediumPhone) == nil)
    }

    /// As when the server of `adb` starts again. That is also why a copy fails.
    @Test func anEmulatorThatIsGoneForAMomentKeepsItsVideo() async {
        android.failures = ["end": .failed("Not found")]
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        android.set(.off, mediumPhone)
        android.failures = [:]
        await store.read()
        await until { store.captures?.count == 1 }
        #expect(store.captures?.count == 1 && store.message(of: mediumPhone) == nil && !store.isRecording)
    }

    /// With one that can't be saved, another one can still be recorded.
    @Test func aSecondVideoLeavesTheFirstAlone() async {
        android.failures = ["end": .failed("adb is stuck")]
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        await store.startRecording(mediumPhone)
        await store.saveAgain(mediumPhone)
        #expect(store.video(of: mediumPhone) != .saving && android.count("end") == 1)
        android.failures = [:]
        await store.stopRecording(mediumPhone)
        #expect(store.captures?.count == 1 && store.message(of: mediumPhone) == .videoOnEmulator(reason: "adb is stuck"))
        await store.saveAgain(mediumPhone)
        #expect(store.captures?.count == 2 && store.message(of: mediumPhone) == nil)
    }

    @Test func aDeviceThatGoesAwayEndsItsVideo() async {
        android.set(.on, mediumPhone)
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        await store.startRecording(mediumPhone)
        // It is still there for a moment.
        apple.videoEnd = .early(.failed("The simulator is not booted"))
        apple.set(.stopping, iPhone17)
        await store.read()
        await until { store.video(of: iPhone17) == nil }
        await store.read()
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil && store.video(of: mediumPhone) != nil)
        // Who starts it in Tug has seen it off.
        apple.set(.off, iPhone17)
        await store.read()
        await store.start(iPhone17)
        await store.read()
        #expect(store.state(of: iPhone17) == .running && store.message(of: iPhone17) == nil)

        // The one on an emulator is only there.
        android.failures = ["end": .failed("Not found")]
        android.set(.off, mediumPhone)
        await store.read()
        await until { !store.isRecording }
        #expect(store.message(of: mediumPhone) == .text("The video is lost: The emulator went off before Tug could copy it."))
        #expect(!store.isRecording && store.captures?.count == 1)
    }

    /// It can be too fast for Tug to see the device off. The video ended there, but `simctl` says so only when it is told to stop, if at all.
    @Test(arguments: [FakeTools.VideoEnd.early(.failed("Invalid connection")), .whole]) func aRestartEndsTheVideo(end: FakeTools.VideoEnd) async {
        let store = await setup.openStore(with: iPhone17)
        apple.videoEnd = end
        apple.setStart(of: iPhone17, setup.clock.now - 60)
        await store.startRecording(iPhone17)
        setup.clock.now += 10
        await store.read()
        #expect(store.video(of: iPhone17) != nil)

        apple.setStart(of: iPhone17, setup.clock.now)
        await store.read()
        await until { store.message(of: iPhone17) == startedAgain }
        #expect(store.message(of: iPhone17) == startedAgain && store.state(of: iPhone17) == .running)
        #expect(store.captures?.count == 1 && leftNothing(apple))

        // The next video begins after that start.
        setup.clock.now += 1
        await store.startRecording(iPhone17)
        await store.read()
        #expect(store.video(of: iPhone17) != nil && store.message(of: iPhone17) == nil && apple.count("end") == 1)
        await store.stopRecording(iPhone17)
    }

    /// A restart takes some seconds, so Tug mostly sees the simulator off in between. Until it runs again, everyone else does too.
    @Test func aRestartThatTugSeesIsSaidWhenTheSimulatorRunsAgain() async {
        let store = await setup.openStore(with: iPhone17)
        apple.videoEnd = .early(.failed("The simulator is not booted"))
        await store.startRecording(iPhone17)
        for power in [Device.Power.stopping, .off, .starting] {
            apple.set(power, iPhone17)
            await store.read()
            await until { !store.isRecording && store.captures?.count == 1 }
            #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
        }
        apple.set(.on, iPhone17)
        await store.read()
        await until { store.message(of: iPhone17) == startedAgain }
        #expect(store.message(of: iPhone17) == startedAgain && store.captures?.count == 1 && leftNothing(apple))
    }

    /// There is no video then, so nothing says that one is saved.
    @Test func aRestartBeforeTheVideoBeginsSaysWhyThereIsNone() async {
        apple.failures = ["record": .failed("The simulator is not booted")]
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 1 }
        apple.set(.stopping, iPhone17)
        await store.read()
        await gate.open()
        await starting.value
        apple.set(.on, iPhone17)
        await store.read()
        #expect(store.message(of: iPhone17) == .text("The simulator is not booted") && !store.isRecording && store.captures?.isEmpty != false)
    }

    /// `adb` lost it, and found it again.
    @Test func anEmulatorThatIsGoneForAMomentDidNotStartAgain() async {
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        android.set(.off, mediumPhone)
        await store.read()
        await until { !store.isRecording }
        android.set(.on, mediumPhone)
        await store.read()
        #expect(store.captures?.count == 1 && store.message(of: mediumPhone) == nil && store.state(of: mediumPhone) == .running)
    }

    /// Tug's last look can be from before the start: 5 seconds ago, or when Tug itself has just started the device.
    @Test func aStartBeforeTheVideoIsNoRestart() async {
        apple.setStart(of: iPhone17, setup.clock.now - 86_400)
        let store = await setup.openStore(with: iPhone17)
        apple.setStart(of: iPhone17, setup.clock.now - 1)
        await store.startRecording(iPhone17)
        await store.read()
        #expect(store.video(of: iPhone17) != nil && apple.count("end") == 0)
        await store.stopRecording(iPhone17)
        #expect(store.message(of: iPhone17) == nil && store.captures?.count == 1)
    }

    @Test func aRestartHidesNoReasonWhyAVideoIsMissing() async {
        let store = await setup.openStore(with: iPhone17)
        apple.videoEnd = .init(content: Data(), error: .failed("Invalid connection"))
        await store.startRecording(iPhone17)
        setup.clock.now += 10
        apple.setStart(of: iPhone17, setup.clock.now)
        await store.read()
        await until { !store.isRecording }
        await store.read()
        #expect(store.message(of: iPhone17) == .text("The video is lost: Invalid connection"))
    }

    /// For who stops it before Tug has seen the restart.
    @Test func aRestartDuringAVideoKeepsWhatCameBefore() async {
        let store = await setup.openStore(with: iPhone17)
        apple.videoEnd = .early(.failed("Invalid connection"))
        await store.startRecording(iPhone17)
        await store.stopRecording(iPhone17)
        #expect(store.message(of: iPhone17) == .text("The recording ended early. The video is saved up to that point."))
        #expect(store.captures?.count == 1 && !store.isRecording && leftNothing(apple))
        // Nothing is lost, so one press stops the device.
        await store.startRecording(iPhone17)
        await store.stop(iPhone17)
        #expect(store.state(of: iPhone17) == .off && store.captures?.count == 2)
    }

    /// Another app may play it, or save a part of it. So Tug deletes nothing, and says what it knows.
    @Test func aVideoThatDoesntPlayIsKept() async {
        android.set(.on, mediumPhone)
        let store = await setup.openStore(with: iPhone17)
        android.videoEnd = .broken
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        #expect(store.message(of: mediumPhone) == .text("The video is in the folder, but macOS can’t play it."))
        #expect(store.captures?.count == 1 && leftNothing(android))

        apple.videoEnd = .init(content: Data("start".utf8), error: .failed("Invalid connection"))
        await store.startRecording(iPhone17)
        await store.stop(iPhone17)
        #expect(store.message(of: iPhone17) == .text("The video is in the folder, but macOS can’t play it. Invalid connection"))
        // The person couldn't read that any more if the device stopped now.
        #expect(store.captures?.count == 2 && leftNothing(apple) && store.state(of: iPhone17) == .running)
    }

    /// As when `simctl` was killed.
    @Test func aVideoWithNothingInItIsLost() async {
        let store = await setup.openStore(with: iPhone17)
        apple.videoEnd = .init(content: Data(), error: .failed("The recording ended early"))
        await store.startRecording(iPhone17)
        await store.stopRecording(iPhone17)
        #expect(store.message(of: iPhone17) == .text("The video is lost: The recording ended early") && store.captures == [] && leftNothing(apple))
    }

    @Test func aFailedReadingEndsNoVideo() async {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        apple.failures = ["devices": .failed("simctl took too long")]
        await store.read()
        #expect(store.problem == "simctl took too long" && store.video(of: iPhone17) != nil && apple.count("end") == 0)
        await store.stopRecording(iPhone17)
        #expect(store.captures?.count == 1)
    }

    /// In Xcode, while it records.
    @Test func aRenamedDeviceKeepsItsVideo() async {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        apple.list = [Device(
            id: iPhone17, name: "Test phone", system: "iOS 27.2", kind: .phone, hasTwoScreens: false, longestVideo: nil, power: .on
        )]
        await store.read()
        #expect(store.running.map(\.name) == ["Test phone"] && store.video(of: iPhone17) != nil)
        apple.list = []
        await store.read()
        await until { !store.isRecording }
        await store.read()
        #expect(store.captures?.map(\.name) == ["iPhone 17 (iOS 27.2) 2026-12-25 at 21.41.07"])
    }

    /// Its video is lost, and nothing else would say so.
    @Test func aDeletedDeviceStaysUntilItsMessageIsRead() async {
        let store = await setup.openStore(with: mediumPhone)
        store.selection = .captures
        await store.startRecording(mediumPhone)
        android.failures = ["end": .failed("Not found")]
        android.list = [.oldPhone]
        await store.read()
        await until { !store.isRecording }
        await store.read()
        #expect(store.message(of: mediumPhone) == .text("The video is lost: The emulator went off before Tug could copy it."))
        #expect(store.state(of: mediumPhone) == .off)
        #expect(store.groups.first?.devices.map(\.name) == ["Medium Phone", "Old Phone"])
        store.selection = .device(mediumPhone)
        #expect(store.selectedDevice?.name == "Medium Phone")
        store.selection = .device(oldPhone)
        await store.read()
        #expect(store.groups.first?.devices.map(\.name) == ["Old Phone"])
    }

    @Test func before14ItEndsAfter3Minutes() async {
        android.set(.on, mediumPhone)
        let store = await setup.openStore(with: oldPhone)
        let limit: Duration = .seconds(180)
        // One that ends before.
        await store.startRecording(oldPhone)
        await until { pauses.lengths.contains(limit) }
        await store.stopRecording(oldPhone)
        await until { !pauses.lengths.contains(limit) }
        #expect(!pauses.lengths.contains(limit) && store.captures?.count == 1 && store.message(of: oldPhone) == nil)

        await store.startRecording(oldPhone)
        await until { pauses.lengths.contains(limit) }
        pauses.end(limit)
        await until { store.message(of: oldPhone) != nil }
        #expect(store.message(of: oldPhone) == .text("Before Android 14, a recording ends after 3 minutes. The video is saved."))
        #expect(store.captures?.count == 2 && !store.isRecording && android.count("end") == 2)

        await store.startRecording(mediumPhone)
        #expect(!pauses.lengths.contains(limit))
        await store.stopRecording(mediumPhone)
    }

    // MARK: Into the folder

    /// The person takes the access away while it records.
    @Test func aVideoThatCantMoveStaysWhereItIs() async throws {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        setup.allow(0o500, setup.folder)
        await store.stop(iPhone17)
        let file = try #require(apple.videoFiles.first)
        let message = EmulatorStore.Message.videoElsewhere(file, reason: "macOS doesn’t let Tug save there.")
        #expect(store.message(of: iPhone17) == message && !store.isRecording && store.state(of: iPhone17) == .running)
        #expect(try Data(contentsOf: file) == Data("start and end".utf8) && file.lastPathComponent == "iPhone 17 (iOS 27.2) 2026-12-25 at 21.41.07.mov")

        // Nothing else says where it is. So the message stays, whatever the person does.
        await store.stop(iPhone17)
        #expect(store.state(of: iPhone17) == .off && store.message(of: iPhone17) == message)
        await store.start(iPhone17)
        await store.takeScreenshot(iPhone17)
        #expect(store.message(of: iPhone17) == .noAccess)
        store.selection = .device(iPhone17)
        store.selection = .captures
        #expect(store.message(of: iPhone17) == message)
        await store.saveAgain(iPhone17)
        #expect(store.message(of: iPhone17) == message && exists(file))

        setup.allow(0o700, setup.folder)
        await store.saveAgain(iPhone17)
        #expect(store.message(of: iPhone17) == nil && store.captures?.map(\.kind) == [.video] && leftNothing(apple))
    }

    /// With **Show in Finder**.
    @Test func aVideoThatThePersonMovedIsNoLongerMissing() async throws {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        setup.allow(0o500, setup.folder)
        await store.stopRecording(iPhone17)
        let file = try #require(apple.videoFiles.first)
        await store.read()
        #expect(store.message(of: iPhone17) != nil && exists(file))
        // Or gave another name, right there. So nothing is deleted.
        let renamed = file.deletingLastPathComponent().appending(path: "Login.mov")
        try FileManager.default.moveItem(at: file, to: renamed)
        await store.read()
        #expect(store.message(of: iPhone17) == nil && exists(renamed))
    }

    @Test func aFolderThatWasDeletedMeanwhileIsMadeAgain() async throws {
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        try FileManager.default.removeItem(at: setup.folder)
        await store.stopRecording(iPhone17)
        #expect(store.captures?.count == 1 && store.message(of: iPhone17) == nil)
    }

    // MARK: The window, and quitting

    @Test func itGoesOnWhenTheWindowCloses() async {
        let store = await setup.openStore(with: iPhone17)
        store.opened()
        await store.startRecording(iPhone17)
        await until { pauses.lengths.count == 3 }
        store.closed()
        #expect(store.isRecording && !store.isVisible && apple.count("devices") == 2)
        pauses.end(.seconds(5))
        await until { apple.count("devices") == 3 && pauses.lengths.count == 3 }
        #expect(store.isRecording && apple.count("devices") == 3)
        await store.stopRecording(iPhone17)
        await until { pauses.lengths.isEmpty }
        #expect(pauses.lengths.isEmpty && apple.count("devices") == 3 && store.captures?.count == 1)
    }

    /// Of a closed window, too.
    @Test func whoClosesTheWindowDuringAStartGetsTheVideo() async {
        let store = await setup.openStore(with: iPhone17)
        store.opened()
        let gate = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 1 }
        starting.cancel()
        store.closed()
        await gate.open()
        await starting.value
        #expect(store.isRecording && store.message(of: iPhone17) == nil)
        let stopping = Task { await store.stopRecording(iPhone17) }
        stopping.cancel()
        await stopping.value
        #expect(store.captures?.count == 1 && !store.isRecording)
    }

    /// One records, and one is still starting.
    @Test func quittingSavesEverything() async {
        android.set(.on, mediumPhone)
        let store = await setup.openStore(with: iPhone17)
        await store.startRecording(iPhone17)
        let gate = setup.hold("record", of: android)
        let starting = Task { await store.startRecording(mediumPhone) }
        await until { android.count("record") == 1 }
        let quitting = Task { await store.finishRecordings() }
        await until { store.video(of: iPhone17) == nil }
        #expect(store.video(of: mediumPhone) == .starting)
        await gate.open()
        #expect(await quitting.value)
        await starting.value
        #expect(!store.isRecording && store.captures?.count == 2 && apple.count("stop") + android.count("stop") == 0)
        await until { pauses.lengths.isEmpty }
        #expect(pauses.lengths.isEmpty)
    }

    /// After the quit, nobody could read why there is no video.
    @Test func aQuitThatCantSaveAVideoSaysSoFirst() async {
        android.set(.on, mediumPhone)
        android.failures = ["end": .failed("No space left")]
        let store = await setup.openStore(with: iPhone17)
        store.selection = .device(iPhone17)
        await store.startRecording(iPhone17)
        await store.startRecording(mediumPhone)
        #expect(await !store.finishRecordings())
        #expect(store.selectedDevice?.id == mediumPhone && store.message(of: mediumPhone) == .videoOnEmulator(reason: "No space left"))
        #expect(!store.isRecording && store.captures?.count == 1)
        // Its window opens, and stays on it although the emulator went off and another device runs.
        android.set(.off, mediumPhone)
        store.opened()
        await until { store.running.count == 1 && pauses.lengths.contains(.seconds(5)) }
        await store.read()
        #expect(store.selectedDevice?.id == mediumPhone && store.message(of: mediumPhone) != nil)
        // The next one quits.
        #expect(!store.holdsQuit)
        store.closed()
    }

    @Test func aQuitThatTakesTooLongIsCalledOff() async {
        let store = await setup.openStore(with: iPhone17)
        #expect(!store.holdsQuit && pauses.lengths.isEmpty)
        await store.startRecording(iPhone17)
        #expect(store.holdsQuit)
        let gate = setup.hold("end", of: apple)
        let quitting = Task { await store.finishRecordings() }
        await until { pauses.lengths.contains(.seconds(30)) && apple.count("end") == 1 }
        #expect(store.message(of: iPhone17) == nil)
        pauses.end(.seconds(30))
        #expect(await !quitting.value)
        #expect(store.video(of: iPhone17) == .saving && store.selectedDevice?.id == iPhone17)
        #expect(store.message(of: iPhone17) == .text("The video isn’t saved yet, so Tug didn’t quit. If you quit now, it’s lost."))
        // The next one goes, unless there is a new video.
        #expect(!store.holdsQuit)
        await gate.open()
        await until { store.captures?.count == 1 }
        #expect(store.message(of: iPhone17) == nil && store.captures?.count == 1 && !store.isRecording)
        await store.startRecording(iPhone17)
        #expect(store.holdsQuit)
        #expect(await store.finishRecordings())
        #expect(!store.holdsQuit && store.captures?.count == 2)
    }

    /// Each time in another order.
    @Test(arguments: [Device.iPhone17.id, Device.iPhone18Pro.id, Device.iPhoneDuo.id, Device.iPadMini.id])
    func aSlowVideoHidesNoLostOne(slow: Device.ID) async {
        android.set(.on, mediumPhone)
        android.failures = ["end": .failed("No space left")]
        let store = await setup.openStore(with: slow)
        await store.startRecording(slow)
        await store.startRecording(mediumPhone)
        let gate = setup.hold("end", of: apple)
        let quitting = Task { await store.finishRecordings() }
        await until { pauses.lengths.contains(.seconds(30)) && apple.count("end") == 1 && store.message(of: mediumPhone) != nil }
        pauses.end(.seconds(30))
        #expect(await !quitting.value)
        #expect(store.selectedDevice?.id == mediumPhone && store.message(of: slow) != nil)
        await gate.open()
        await until { !store.isRecording }
    }

    /// It has recorded nothing yet.
    @Test func aStartThatHangsDoesntHoldTheQuit() async {
        let store = await setup.openStore(with: iPhone17)
        let gate = setup.hold("record", of: apple)
        let starting = Task { await store.startRecording(iPhone17) }
        await until { apple.count("record") == 1 }
        let quitting = Task { await store.finishRecordings() }
        await until { pauses.lengths.contains(.seconds(30)) }
        pauses.end(.seconds(30))
        #expect(await quitting.value)
        await gate.open()
        await starting.value
        await until { !store.isRecording }
    }

    /// The person may have forgotten it, and with Tug it is gone.
    @Test func aQuitSaysOnceMoreThatAVideoIsntSaved() async {
        android.failures = ["end": .failed("adb is stuck")]
        let store = await setup.openStore(with: mediumPhone)
        await store.startRecording(mediumPhone)
        await store.stopRecording(mediumPhone)
        store.selection = .captures
        #expect(store.holdsQuit && !store.isRecording)
        #expect(await !store.finishRecordings())
        #expect(store.selectedDevice?.id == mediumPhone && !store.holdsQuit)
    }
}

/// Lists the emulators and simulators of this Mac, and starts, stops and captures nothing:
/// LIVE_EMULATORS=1 swift test --filter LiveEmulatorTests
/// It prints numbers and no names. When the server of `adb` isn't running, this starts it, and the server goes on.
@MainActor @Suite(.timeLimit(.minutes(5))) struct LiveEmulatorTests {
    nonisolated static let isOn = ProcessInfo.processInfo.environment["LIVE_EMULATORS"] != nil

    @Test(.enabled(if: isOn)) func thisMacFillsTheList() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = EmulatorStore(
            tools: .onThisMac, folder: CaptureFolder(url: folder), defaults: MemoryDefaults(), timeZone: .current, showSimulator: { _ in },
            plays: Capture.plays, now: Date.init, wait: { try? await Task.sleep(for: $0) }
        )
        let time = await ContinuousClock().measure { await store.read() }
        let (canRead, devices) = (store.problem == nil, store.running + store.groups.flatMap(\.devices))
        #expect(canRead)
        for platform in Device.Platform.allCases {
            let count = devices.count { $0.id.platform == platform }
            let isMissing = store.gaps.contains(.notInstalled(platform)), isEmpty = store.gaps.contains(.empty(platform))
            #expect((count == 0) == (isMissing || isEmpty))
            print("live \(platform):", isMissing ? "not installed" : "\(count) devices")
        }
        print("live:", store.runningCount, "running, read in", time)
    }
}
