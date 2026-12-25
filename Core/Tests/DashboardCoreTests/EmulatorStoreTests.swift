import Foundation
import Testing
@testable import DashboardCore

/// A store with stand-ins for both platforms, a clock and pauses that only the test moves, and settings that last as long as the test.
@MainActor final class EmulatorSetup {
    final class Clock { var now = at("2026-12-25T21:41:07Z") }

    let android = FakeTools([.mediumPhone, .oldPhone], png: "the screen of an emulator")
    let apple = FakeTools([.iPhone18Pro, .iPhone17, .iPhoneDuo, .iPadMini], png: "the screen of a simulator")
    let clock = Clock()
    let defaults = MemoryDefaults()
    let pauses = Pauses()
    /// The UDIDs of the simulators whose windows Tug opened.
    private(set) var shown: [String] = []

    func makeStore() -> EmulatorStore {
        EmulatorStore(
            tools: [.android: android, .iOS: apple], defaults: defaults, showSimulator: { [weak self] in self?.shown.append($0) },
            now: { [clock] in clock.now }, wait: { [pauses] in await pauses.wait($0) }
        )
    }

    /// One that has read its devices.
    func openStore() async -> EmulatorStore {
        let store = makeStore()
        await store.read()
        return store
    }
}

/// Keeps every pause until the test ends it, or its task is cancelled.
@MainActor final class Pauses {
    private var open: [(id: Int, length: Duration, end: CheckedContinuation<Void, Never>)] = []
    private var count = 0
    /// Those that go on now.
    var lengths: [Duration] { open.map(\.length) }

    func wait(_ length: Duration) async {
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
        await until { pauses.lengths.count == 2 }
        #expect(pauses.lengths == [.seconds(5), .seconds(5)] && android.count("devices") == 1 && apple.count("devices") == 1)
        pauses.end(.seconds(5))
        await until { android.count("devices") == 2 && apple.count("devices") == 2 && pauses.lengths.count == 2 }
        #expect(pauses.lengths.count == 2 && !store.isReading)

        store.isVisible = false
        await until { pauses.lengths.isEmpty }
        #expect(pauses.lengths.isEmpty && android.count("devices") == 2)
        store.isVisible = true
        await until { pauses.lengths.count == 2 }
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
