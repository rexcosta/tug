import Foundation
import Testing
import TestSupport
@testable import ComputerFeature

private let udid = "4A1B2C3D-5E6F-4A7B-8C9D-0E1F2A3B4C5D"
private let xcodeRow = Row.Kind.app("/Applications/Xcode.app"), simulatorRow = Row.Kind.simulator(udid)

/// A Mac with 32 GB at this second. `busy` is how much its 10 cores have worked until then, in hundredths of a second of one core. All else was
/// idle. Xcode has 3 GB, and the simulator 2 GB.
private func mac(at second: Double, busy: UInt64, xcode: UInt64 = 3 * GB, others: [Program] = []) -> Reading {
    reading(at: second, [
        program(1, "/sbin/launchd", parent: 0, own: false), program(50, "/x/launchd_sim", memory: 2 * GB),
        program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode", memory: xcode), program(700, "/usr/libexec/trustd", memory: 5 * MB),
    ] + others, dock: [400], machine: Machine(
        memory: 32 * GB, appMemory: 16 * GB, wired: 4 * GB, compressed: 2 * GB, swapUsed: 0, pressure: .normal, busyTicks: busy,
        idleTicks: UInt64(second * 1000) - busy, cores: 10
    ), launches: [50: Launch(arguments: ["launchd_sim"], environment: ["SIMULATOR_UDID": udid, "SIMULATOR_DEVICE_NAME": "iPhone 18 Pro"])])
}

/// What the card on the dashboard reads.
@MainActor @Suite(.timeLimit(.minutes(1))) struct GlanceTests {
    /// Lets a look that takes two readings go on after the first.
    private func look(_ store: ComputerStore, _ setup: ComputerSetup) async {
        let looking = Task { await store.look() }
        await until { setup.pauses.lengths == [ComputerStore.firstPause] }
        setup.pauses.end(ComputerStore.firstPause)
        await looking.value
    }

    // MARK: The processor

    /// A share needs two readings. Until the second, the card has nothing, and not a dash.
    @Test func theFirstLookTakesTwoReadings() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125)])
        let store = setup.makeStore()
        let looking = Task { await store.look() }
        await until { setup.pauses.lengths == [ComputerStore.firstPause] }
        #expect(store.glance == nil && setup.computer.calls == ["reading"])
        setup.pauses.end(ComputerStore.firstPause)
        await looking.value
        #expect(store.glance?.numbers.processor == 25 && store.glance?.at == setup.clock.now && store.problem == nil)
        #expect(setup.computer.calls == ["reading", "reading"])
    }

    @Test func theNextLookCountsSinceTheLastOne() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), mac(at: 110.5, busy: 26_125)])
        let store = setup.makeStore()
        await look(store, setup)
        setup.clock.now += 10
        await store.look()
        #expect(store.glance?.numbers.processor == 60 && store.glance?.at == setup.clock.now && setup.computer.count("reading") == 3)
    }

    /// The dashboard was covered meanwhile. What the Mac did in that time isn't what it does now.
    @Test func afterALongerTimeItTakesTwoAgain() async {
        let setup = ComputerSetup([
            mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), mac(at: 115.6, busy: 20_125), mac(at: 116.1, busy: 20_525),
        ])
        let store = setup.makeStore()
        await look(store, setup)
        let looking = Task { await store.look() }
        await until { setup.pauses.lengths == [ComputerStore.firstPause] }
        // What it had stays until then.
        #expect(store.glance?.numbers.processor == 25)
        setup.pauses.end(ComputerStore.firstPause)
        await looking.value
        #expect(store.glance?.numbers.processor == 80)
    }

    /// The Mac counts in hundredths of a second, so a share over a moment says nothing.
    @Test func aLookRightAfterAnotherChangesNothing() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), mac(at: 100.8, busy: 20_425)])
        let store = setup.makeStore()
        await look(store, setup)
        let glance = store.glance
        setup.clock.now += 1
        await store.look()
        #expect(store.glance == glance && setup.computer.count("reading") == 3)
    }

    // MARK: The rows

    /// Nobody can quit System, and Other programs are many small ones. The order is always the memory, whatever the window shows.
    @Test func theHeaviestComeFirst() async {
        // The small one is the busiest.
        func others(_ time: Double) -> [Program] {
            dockerPrograms() + [
                program(900, "/bin/zsh"), program(901, "/usr/local/bin/node", parent: 900, memory: 4 * GB),
                program(902, "/usr/bin/yes", parent: 900, memory: 2 * MB, time: time),
            ]
        }
        let setup = ComputerSetup([mac(at: 100, busy: 20_000, others: others(1)), mac(at: 100.5, busy: 20_125, others: others(1.5))])
        let store = setup.makeStore()
        store.order = .processor
        await look(store, setup)
        #expect(store.glance?.rows.map(\.id) == [.program("node"), xcodeRow, simulatorRow, .docker, .program("yes")])
        #expect(store.glance?.rows.map(\.memory) == [4 * GB, 3 * GB, 2 * GB, 80 * MB, 2 * MB] && near(store.glance?.rows.last?.processor, 10))
    }

    @Test func anEmulatorGetsItsNameOnce() async {
        let emulator = program(60, "/x/qemu-system-aarch64", memory: 3 * GB)
        let launch = Launch(arguments: ["qemu", "-avd", "Medium_Phone"], environment: [:])
        func mac(at second: Double) -> Reading {
            reading(at: second, [emulator], machine: machine(busy: UInt64(second * 1400)), launches: [60: launch])
        }
        let setup = ComputerSetup([mac(at: 100), mac(at: 101), mac(at: 111)])
        setup.computer.emulators = ["Medium_Phone": EmulatorName(name: "Medium Phone", apiLevel: 36)]
        let store = setup.makeStore()
        await look(store, setup)
        await until { store.title(of: .emulator("Medium_Phone")) == "Medium Phone" }
        await store.look()
        #expect(store.title(of: .emulator("Medium_Phone")) == "Medium Phone" && setup.computer.count("emulator Medium_Phone") == 1)
    }

    // MARK: With the window

    /// It asks neither Docker nor the disk, and the window stays as it is.
    @Test func itNeedsNoWindow() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125)])
        let store = setup.makeStore()
        await look(store, setup)
        #expect(setup.computer.calls == ["reading", "reading"] && store.numbers == nil && store.rows.isEmpty && store.readAt == nil)
    }

    /// Side by side, they never differ. The window reads more often, so the card needs no reading of its own then.
    @Test func whileTheWindowShowsTheCardHasItsNumbers() async {
        let setup = ComputerSetup([
            mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), mac(at: 102.5, busy: 20_925, xcode: 5 * GB), mac(at: 104.5, busy: 21_925),
        ])
        let store = await setup.openStore(readings: 1)
        // The first reading of the window has no share yet.
        #expect(store.numbers != nil && store.glance == nil)
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor == 25 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(store.glance?.numbers == store.numbers && store.glance?.at == store.readAt)
        setup.pauses.end(ComputerStore.pause)
        await until { store.numbers?.processor == 40 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(store.glance?.numbers == store.numbers && store.glance?.rows.first?.memory == 5 * GB)
        await store.look()
        #expect(store.numbers?.processor == 50 && store.glance?.numbers == store.numbers && setup.computer.count("reading") == 4)
        store.closed()
    }

    @Test func whenTheWindowClosesTheCardStays() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), mac(at: 110.5, busy: 26_125)])
        let store = await setup.openStore(readings: 2)
        store.closed()
        #expect(store.numbers == nil && store.glance?.numbers.processor == 25 && store.title(of: simulatorRow) == "iPhone 18 Pro")
        // It goes on from the last reading of the window.
        await store.look()
        #expect(store.glance?.numbers.processor == 60 && setup.computer.count("reading") == 3)
    }

    /// For a click on the card. The window opens after that.
    @Test func aRowThatIsChosenBeforeTheWindowOpensIsSelected() async {
        let setup = ComputerSetup([mac(at: 100, busy: 20_000)])
        let store = setup.makeStore()
        store.selection = .row(simulatorRow)
        store.opened()
        await until { store.numbers != nil }
        #expect(store.selection == .row(simulatorRow) && store.selectedRow?.memory == 2 * GB)
        store.closed()
        #expect(store.selection == .mac)
        // It has quit since the card saw it.
        store.selection = .row(.program("node"))
        store.opened()
        await until { store.numbers != nil }
        #expect(store.selection == .mac)
        store.closed()
    }

    // MARK: When macOS gives no numbers

    /// No share can start from a reading without numbers.
    @Test func theNextLookStartsAgain() async {
        let setup = ComputerSetup([reading(at: 90, [], machine: nil), mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125)])
        setup.pauses.skipped = [ComputerStore.firstPause]
        let store = setup.makeStore()
        await store.look()
        #expect(store.glance == nil && store.problem == ComputerStore.noNumbers && setup.computer.count("reading") == 1)
        await store.look()
        #expect(store.glance?.numbers.processor == 25 && store.problem == nil && setup.computer.count("reading") == 3)
    }

    @Test func whatItHadStays() async {
        let setup = ComputerSetup([
            mac(at: 100, busy: 20_000), mac(at: 100.5, busy: 20_125), reading(at: 110.5, [], machine: nil), mac(at: 112, busy: 25_875),
        ])
        let store = setup.makeStore()
        await look(store, setup)
        let glance = store.glance
        setup.clock.now += 10
        await store.look()
        #expect(store.problem == ComputerStore.noNumbers && store.glance == glance)
        await store.look()
        #expect(store.problem == nil && store.glance?.numbers.processor == 50 && setup.computer.count("reading") == 4)
    }
}
