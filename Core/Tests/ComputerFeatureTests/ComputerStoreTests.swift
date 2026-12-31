import Foundation
import Testing
import TestSupport
@testable import ComputerFeature

private let safari = "/Applications/Safari.app/Contents/MacOS/Safari"
private let xcode = "/Applications/Xcode.app/Contents/MacOS/Xcode"
private let safariRow = Row.Kind.app("/Applications/Safari.app"), xcodeRow = Row.Kind.app("/Applications/Xcode.app")

/// Xcode has more memory, and Safari uses more of the processor: 0.84 s against 0.28 s in each 2 s.
private func look(_ number: Int, safariMemory: UInt64 = 300 * MB, others: [Program] = []) -> Reading {
    let time = Double(number)
    return reading(at: time * 2, [
        program(1, "/sbin/launchd", parent: 0, own: false), program(2, "/usr/libexec/logd", own: false),
        program(200, safari, memory: safariMemory, time: time * 0.84), program(400, xcode, memory: 2 * GB, time: time * 0.28),
    ] + others, dock: [200, 400], machine: machine(busy: UInt64(10_000 + number * 1_400), idle: UInt64(50_000 + number * 1_400)))
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct ComputerStoreTests {
    @Test func itReadsOnlyWhileTheWindowCanBeSeen() async {
        let setup = ComputerSetup([look(0), look(1), look(2)])
        let store = setup.makeStore()
        #expect(setup.computer.calls.isEmpty && store.numbers == nil && store.rows.isEmpty)
        store.opened()
        await until { store.numbers != nil && setup.pauses.lengths.contains(ComputerStore.firstPause) }
        #expect(store.numbers?.processor == nil && store.rows.allSatisfy { $0.processor == nil })
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor == 50 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(setup.computer.count("reading") == 2 && setup.computer.count("mac") == 1 && store.mac?.model == "MacBook Pro")
        #expect(store.readAt == setup.clock.now && store.problem == nil)
        store.isVisible = false
        await until { setup.pauses.lengths.isEmpty }
        #expect(setup.pauses.lengths.isEmpty && setup.computer.count("reading") == 2)
        store.closed()
        #expect(store.numbers == nil && store.rows.isEmpty)
    }

    /// Review Focus 1.
    @Test func afterTheWindowWasHiddenTheFirstReadingHasNoShares() async {
        let setup = ComputerSetup([look(0), look(1), look(300), look(301)])
        let store = await setup.openStore(readings: 2)
        #expect(store.numbers?.processor == 50)
        store.isVisible = false
        await until { setup.pauses.lengths.isEmpty }
        store.isVisible = true
        await until { setup.computer.count("reading") == 3 && setup.pauses.lengths.contains(ComputerStore.firstPause) }
        #expect(store.numbers?.processor == nil && store.rows.allSatisfy { $0.processor == nil })
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor == 50 }
        #expect(store.numbers?.processor == 50)
    }

    /// One click makes a window both seen and the front one, so two readings follow each other within milliseconds. Over such a time the
    /// counters of the Mac say nothing.
    @Test func aReadingRightAfterAnotherIsLeftOut() async {
        let close = reading(at: 0.012, look(0).programs, dock: [200, 400], machine: machine(busy: 10_017, idle: 50_151))
        let setup = ComputerSetup([look(0), close, look(1)])
        let gate = Gate()
        setup.computer.beforeAnswer = { if $0 == "reading" { await gate.pass() } }
        let store = setup.makeStore()
        store.opened()
        await gate.waitForArrival()
        // The first reading is on its way, and the window asks for another one.
        store.cameToFront()
        for _ in 0..<10 { await Task.yield() }
        await gate.open()
        await until { setup.computer.count("reading") == 2 && setup.pauses.lengths.contains(ComputerStore.firstPause) }
        #expect(setup.computer.count("reading") == 2 && store.numbers != nil && store.numbers?.processor == nil)
        #expect(store.rows.allSatisfy { $0.processor == nil })
        // The next one counts from the first.
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor != nil }
        #expect(store.numbers?.processor == 50)
        store.closed()
    }

    /// The right side goes back to This Mac when the program of the selected row quits, and not when it only gets small.
    @Test func theSelectedRowStaysWhileItsProgramRuns() async {
        let large = [program(900, "/usr/local/bin/node", memory: 200 * MB)], small = [program(900, "/usr/local/bin/node", memory: 90 * MB)]
        let setup = ComputerSetup([look(0, others: large), look(1, others: small), look(2, others: small), look(3)])
        let store = await setup.openStore(readings: 1)
        store.selection = .row(.program("node"))
        setup.clock.now += 61
        setup.pauses.end(ComputerStore.firstPause)
        await until { setup.computer.count("reading") == 2 && setup.pauses.lengths.contains(ComputerStore.pause) }
        setup.clock.now += 61
        setup.pauses.end(ComputerStore.pause)
        await until { setup.computer.count("reading") == 3 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(setup.computer.count("reading") == 3 && store.selection == .row(.program("node")) && store.selectedRow?.memory == 90 * MB)
        // It quit.
        setup.pauses.end(ComputerStore.pause)
        await until { setup.computer.count("reading") == 4 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(setup.computer.count("reading") == 4 && store.selection == .mac)
    }

    /// After the window was hidden, the answer of `ps` from before is old too.
    @Test func afterTheWindowWasHiddenTheInsideOfSystemHasNoShares() async {
        let setup = ComputerSetup([look(0), look(1), look(2), look(3)])
        setup.computer.ps = .success([2: PSLine(processorTime: 1, memory: 10 * MB)])
        let store = await setup.openStore(readings: 2)
        store.selection = .row(.system)
        await until { store.systemParts != nil && setup.pauses.lengths.contains(ComputerStore.systemPause) }
        store.isVisible = false
        await until { setup.pauses.lengths.isEmpty }
        // Ten minutes later, `logd` has used 0.84 s more.
        setup.clock.now += 600
        setup.computer.ps = .success([2: PSLine(processorTime: 1.84, memory: 10 * MB)])
        store.isVisible = true
        await until { setup.computer.count("ps") == 2 && setup.pauses.lengths.contains(ComputerStore.systemPause) }
        #expect(setup.computer.count("ps") == 2 && store.systemParts?.map(\.name) == ["logd"] && store.systemParts?.first?.processor == nil)
        // Six seconds later it has a share again.
        setup.computer.ps = .success([2: PSLine(processorTime: 2.68, memory: 10 * MB)])
        setup.clock.now += 6
        setup.pauses.end(ComputerStore.systemPause)
        await until { store.systemParts?.first?.processor != nil }
        #expect(near(store.systemParts?.first?.processor, 1))
    }

    /// The times of `ps` have hundredths of a second, so two answers within a moment give no share.
    @Test func anAnswerOfPSRightAfterAnotherIsLeftOut() async {
        let setup = ComputerSetup([look(0), look(1), look(2)])
        setup.computer.ps = .success([2: PSLine(processorTime: 1, memory: 10 * MB)])
        let store = await setup.openStore(readings: 2)
        store.selection = .row(.system)
        await until { store.systemParts != nil && setup.pauses.lengths.contains(ComputerStore.systemPause) }
        setup.computer.ps = .success([2: PSLine(processorTime: 1.01, memory: 10 * MB)])
        store.refresh()
        await until { setup.computer.count("ps") == 2 && !store.isReading }
        #expect(setup.computer.count("ps") == 2 && store.systemParts?.map(\.name) == ["logd"] && store.systemParts?.first?.processor == nil)
    }

    @Test func theRowsAreInTheChosenOrderAndTheOrderStays() async {
        let setup = ComputerSetup([look(0), look(1)])
        let store = await setup.openStore(readings: 2)
        #expect(store.order == .memory && store.rows.map(\.id).prefix(2) == [.system, xcodeRow])
        store.order = .processor
        #expect(store.rows.map(\.id) == [.system, safariRow, xcodeRow, .others])
        #expect(setup.defaults.string(forKey: "computerOrder") == "processor" && setup.makeStore().order == .processor)
        setup.defaults.set("by weight", forKey: "computerOrder")
        #expect(setup.makeStore().order == .memory)
    }

    @Test func aSmallRowGoesAfterAMinute() async {
        let small = [program(700, "/usr/libexec/trustd", memory: 200 * MB)], smaller = [program(700, "/usr/libexec/trustd", memory: MB)]
        let setup = ComputerSetup([look(0, others: small), look(1, others: smaller), look(2, others: smaller)])
        let store = await setup.openStore(readings: 1)
        setup.clock.now += 59
        setup.pauses.end(ComputerStore.firstPause)
        await until { setup.computer.count("reading") == 2 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(store.rows.contains { $0.id == .program("trustd") })
        setup.clock.now += 2
        setup.pauses.end(ComputerStore.pause)
        await until { setup.computer.count("reading") == 3 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(!store.rows.contains { $0.id == .program("trustd") })
    }

    @Test func itOpensOnThisMacAndGoesBackWhenTheRowIsGone() async {
        let setup = ComputerSetup([look(0), reading(at: 2, [program(400, xcode, memory: 2 * GB)], dock: [400])])
        let store = await setup.openStore(readings: 1)
        #expect(store.selection == .mac && store.selectedRow == nil)
        store.selection = .row(safariRow)
        #expect(store.selectedRow?.id == safariRow)
        setup.pauses.end(ComputerStore.firstPause)
        await until { setup.computer.count("reading") == 2 && setup.pauses.lengths.contains(ComputerStore.pause) }
        #expect(store.selection == .mac)
        store.selection = .row(xcodeRow)
        store.closed()
        store.opened()
        #expect(store.selection == .mac)
        store.closed()
    }

    @Test func psRunsOnlyWhileSystemIsSelected() async throws {
        let setup = ComputerSetup([look(0), look(1)])
        setup.computer.ps = .success([2: PSLine(processorTime: 1, memory: 10 * MB)])
        let store = await setup.openStore(readings: 2)
        #expect(setup.computer.count("ps") == 0 && store.systemParts == nil)
        store.selection = .row(.system)
        await until { store.systemParts != nil && setup.pauses.lengths.contains(ComputerStore.systemPause) }
        #expect(store.systemParts?.map(\.name) == ["logd"] && store.systemParts?.first?.processor == nil && store.systemProblem == nil)
        setup.computer.ps = .success([2: PSLine(processorTime: 1.84, memory: 10 * MB)])
        setup.clock.now += 6
        setup.pauses.end(ComputerStore.systemPause)
        await until { store.systemParts?.first?.processor != nil }
        // 0.84 s in the 6 s of the clock, on 14 cores.
        #expect(near(store.systemParts?.first?.processor, 1))
        store.selection = .mac
        await until { !setup.pauses.lengths.contains(ComputerStore.systemPause) }
        #expect(store.systemParts == nil && setup.computer.count("ps") == 2)
    }

    @Test func theInsideOfARowIsInTheOrderOfTheList() async throws {
        let setup = ComputerSetup([look(0), look(1)])
        // `launchd` has more memory, and `logd` uses more of the processor.
        setup.computer.ps = .success([1: PSLine(processorTime: 5, memory: 50 * MB), 2: PSLine(processorTime: 1, memory: 10 * MB)])
        let store = await setup.openStore(readings: 2)
        store.selection = .row(.system)
        await until { store.systemParts != nil && setup.pauses.lengths.contains(ComputerStore.systemPause) }
        setup.computer.ps = .success([1: PSLine(processorTime: 5, memory: 50 * MB), 2: PSLine(processorTime: 1.84, memory: 10 * MB)])
        setup.clock.now += 6
        setup.pauses.end(ComputerStore.systemPause)
        await until { store.systemParts?.contains { ($0.processor ?? 0) > 0 } == true }
        let system = try #require(store.selectedRow)
        #expect(store.order == .memory && store.inside(system).map(\.name) == ["launchd", "logd"])
        store.order = .processor
        #expect(store.inside(system).map(\.name) == ["logd", "launchd"])
        // A row of the person's own programs has its parts with it.
        let safari = try #require(store.rows.first { $0.id == safariRow })
        #expect(store.inside(safari).map(\.name) == ["Safari"])
    }

    @Test func whenPSFailsTheInsideSaysSo() async {
        let setup = ComputerSetup([look(0)])
        setup.computer.ps = .failure(.failed("ps: illegal option"))
        let store = await setup.openStore()
        store.selection = .row(.system)
        await until { store.systemProblem != nil }
        #expect(store.systemProblem == "Tug can’t look inside macOS’s own programs on this Mac." && store.systemParts == nil)
        #expect(store.problem == nil && !store.rows.isEmpty)
    }

    @Test func theDiskIsReadWhenTheWindowShowsAndOnceAMinute() async {
        let setup = ComputerSetup([look(0)])
        let store = await setup.openStore()
        await until { store.disk != nil && setup.pauses.lengths.contains(ComputerStore.diskPause) }
        #expect(store.disk?.free == 123_400_000_000 && setup.computer.count("disk") == 1)
        setup.computer.disk = nil
        setup.pauses.end(ComputerStore.diskPause)
        await until { setup.computer.count("disk") == 2 && setup.pauses.lengths.contains(ComputerStore.diskPause) }
        #expect(setup.computer.count("disk") == 2)
        // macOS gave nothing this time: the number from before stays.
        #expect(store.disk?.free == 123_400_000_000)
    }

    @Test func aSlowDiskDoesNotHoldTheNumbers() async {
        let setup = ComputerSetup([look(0), look(1)])
        let gate = Gate()
        setup.computer.beforeAnswer = { if $0 == "disk" { await gate.pass() } }
        let store = setup.makeStore()
        store.opened()
        await gate.waitForArrival()
        await until { store.numbers != nil }
        #expect(store.disk == nil && store.numbers != nil)
        await gate.open()
        await until { store.disk != nil }
        store.closed()
    }

    @Test func whenTheMacGivesNothingTheOldRowsStay() async {
        let setup = ComputerSetup([look(0), reading(at: 2, [], machine: nil)])
        let store = await setup.openStore(readings: 1)
        let (rows, readAt) = (store.rows, store.readAt)
        setup.clock.now += 2
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.problem != nil }
        #expect(store.problem == "macOS gave no numbers for this Mac." && store.rows == rows && store.readAt == readAt)
    }

    @Test func aDeviceHasItsNameAndAnEmulatorIsAskedOnce() async {
        let udid = "4A1B2C3D-5E6F-4A7B-8C9D-0E1F2A3B4C5D"
        let launches: [Int32: Launch] = [
            50: Launch(arguments: ["launchd_sim"], environment: ["SIMULATOR_UDID": udid, "SIMULATOR_DEVICE_NAME": "iPhone 18 Pro", "SIMULATOR_ROOT": "/R/iOS 27.0.simruntime/Contents/Resources/RuntimeRoot"]),
            61: Launch(arguments: ["qemu-system-aarch64", "-avd", "Medium_Phone"], environment: [:]),
        ]
        let devices = [program(50, "/x/launchd_sim", memory: 300 * MB), program(61, "/sdk/qemu-system-aarch64", memory: 400 * MB)]
        let setup = ComputerSetup([reading(at: 0, devices, launches: launches), reading(at: 2, devices, launches: launches)])
        setup.computer.emulators = ["Medium_Phone": EmulatorName(name: "Medium Phone", apiLevel: 36)]
        let store = await setup.openStore(readings: 2)
        await until { store.title(of: .emulator("Medium_Phone")) == "Medium Phone" }
        #expect(store.devices.map(\.id) == [.emulator("Medium_Phone"), .simulator(udid)])
        #expect(store.title(of: .simulator(udid)) == "iPhone 18 Pro" && store.detail(of: store.devices[1]) == "iOS simulator · iOS 27.0")
        #expect(store.detail(of: store.devices[0]) == "Android emulator · API 36" && setup.computer.count("emulator Medium_Phone") == 1)
        #expect(store.title(of: .emulator("Other_Phone")) == "Other_Phone" && store.title(of: .simulator("50")) == "Simulator")
    }

    @Test func theOtherTitlesAndDetails() async throws {
        let setup = ComputerSetup([look(0, others: [program(201, "/Applications/Safari.app/Contents/Helpers/x", parent: 200)])])
        let store = await setup.openStore()
        #expect(store.title(of: .app("/Applications/Visual Studio Code.app")) == "Visual Studio Code" && store.title(of: .program("claude")) == "claude")
        #expect(store.title(of: .system) == "System" && store.title(of: .others) == "Other programs")
        let details = [safariRow, xcodeRow, .system, .others].map { kind in store.rows.first { $0.id == kind }.map(store.detail(of:)) }
        #expect(details == ["2 processes", "", "macOS itself", "0 processes"])
    }

    @Test func comingToTheFrontReadsTheMacAtOnce() async {
        let setup = ComputerSetup([look(0), look(1), look(2)])
        let store = await setup.openStore(readings: 2)
        await until { store.disk != nil }
        store.cameToFront()
        await until { setup.computer.count("reading") == 3 }
        #expect(setup.computer.count("reading") == 3 && setup.computer.count("disk") == 1)
    }

    @Test func refreshReadsEverythingAtOnce() async {
        let setup = ComputerSetup([look(0), look(1), look(2)])
        let store = await setup.openStore(readings: 2)
        await until { store.disk != nil }
        let (readings, disks) = (setup.computer.count("reading"), setup.computer.count("disk"))
        store.refresh()
        #expect(store.isReading)
        await until { !store.isReading }
        #expect(setup.computer.count("reading") == readings + 1 && setup.computer.count("disk") == disks + 1)
    }

    /// Docker gives `answer` from now on, and the store has asked it again.
    private func docker(_ answer: DockerAnswer, in setup: ComputerSetup, _ store: ComputerStore) async {
        setup.computer.docker = answer
        setup.clock.now += 10
        store.refresh()
        await until { store.docker == answer && !store.isReading }
    }

    @Test func dockerIsAskedEveryTenSecondsWhileTheWindowCanBeSeen() async {
        let setup = ComputerSetup([look(0), look(1)])
        setup.computer.docker = .running([redisContainer, apiContainer])
        let store = setup.makeStore()
        #expect(store.docker == nil && setup.computer.count("docker") == 0)
        store.opened()
        await until { store.docker != nil && setup.pauses.lengths.contains(ComputerStore.dockerPause) }
        #expect(setup.computer.count("docker") == 1 && store.docker == .running([redisContainer, apiContainer]))
        setup.computer.docker = .running([])
        setup.clock.now += 10
        setup.pauses.end(ComputerStore.dockerPause)
        await until { store.docker == .running([]) }
        #expect(setup.computer.count("docker") == 2)
        store.isVisible = false
        await until { setup.pauses.lengths.isEmpty }
        // No pause goes on, so nothing asks again.
        #expect(setup.pauses.lengths.isEmpty)
        // What it knew stays while the window is hidden, and goes when the window closes.
        #expect(setup.computer.count("docker") == 2 && store.docker == .running([]))
        store.closed()
        #expect(store.docker == nil)
    }

    /// Review Focus 1.
    @Test func aSlowDockerDoesNotHoldTheNumbers() async {
        let setup = ComputerSetup([look(0), look(1)])
        let gate = Gate()
        setup.computer.beforeAnswer = { if $0 == "docker" { await gate.pass() } }
        let store = setup.makeStore()
        store.opened()
        await gate.waitForArrival()
        await until { store.numbers != nil && setup.pauses.lengths.contains(ComputerStore.firstPause) }
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor != nil }
        #expect(store.docker == nil && store.numbers?.processor == 50)
        // A click on Refresh reads the Mac at once, and waits for Docker.
        store.refresh()
        await until { setup.computer.count("reading") == 3 }
        #expect(store.docker == nil && store.isReading)
        await gate.open()
        await until { store.docker != nil && !store.isReading }
        #expect(store.docker == .missing)
        store.closed()
    }

    /// Review Focus 4. See this test fail once without the guard.
    @Test func anAnswerOfDockerAfterTheWindowClosedIsLeftOut() async {
        let setup = ComputerSetup([look(0)])
        setup.computer.docker = .running([apiContainer])
        let gate = Gate()
        setup.computer.beforeAnswer = { if $0 == "docker" { await gate.pass() } }
        let store = setup.makeStore()
        store.opened()
        await gate.waitForArrival()
        store.closed()
        await gate.open()
        await until { setup.computer.answered.contains("docker") }
        for _ in 0..<20 { await Task.yield() }
        #expect(store.docker == nil && store.containers.isEmpty)
    }

    /// See the first half of this test fail once without the guard of one second.
    @Test func comingToTheFrontAndRefreshAskDockerAtOnce() async {
        let setup = ComputerSetup([look(0), look(1)])
        let store = await setup.openStore(readings: 2)
        await until { store.docker != nil }
        #expect(setup.computer.count("docker") == 1)
        // One click can make the window both seen and the front one. An answer of the last second is new enough.
        store.cameToFront()
        await until { setup.computer.count("reading") == 3 }
        for _ in 0..<20 { await Task.yield() }
        #expect(setup.computer.count("docker") == 1)
        // The clock moves only when the answer is there: the second that an answer is new enough counts from its arrival.
        setup.clock.now += 3
        setup.computer.docker = .running([apiContainer])
        store.cameToFront()
        await until { store.docker == .running([apiContainer]) }
        #expect(setup.computer.count("docker") == 2)
        setup.clock.now += 3
        setup.computer.docker = .running([])
        store.refresh()
        #expect(store.isReading)
        await until { !store.isReading }
        #expect(setup.computer.count("docker") == 3 && store.docker == .running([]))
        store.closed()
    }

    @Test func theContainersAreInTheOrderOfTheListWithSharesOfTheWholeMac() async {
        let setup = ComputerSetup([look(0)])
        setup.computer.docker = .running([redisContainer, postgresContainer, apiContainer])
        let store = setup.makeStore()
        // Until the Mac's cores are known, a share is not known either.
        #expect(store.share(of: postgresContainer) == nil && store.containers.isEmpty && store.containerMemory == nil)
        store.opened()
        await until { store.docker != nil && store.numbers != nil }
        #expect(store.containers.map(\.name) == ["api", "postgres-dev", "redis"])
        // Docker counts one core as 100. The made-up Mac has 14 cores.
        #expect(near(store.share(of: postgresContainer), 5) && near(store.share(of: apiContainer), 0.4) && store.share(of: redisContainer) == nil)
        #expect(store.containerMemory == 870 * MB)
        store.order = .processor
        // The one without a share is last.
        #expect(store.containers.map(\.name) == ["postgres-dev", "api", "redis"])
        store.closed()
    }

    @Test func whatTheWindowSaysInPlaceOfTheContainers() async {
        let words = "Cannot connect to the Docker daemon at unix:///Users/me/.docker/run/docker.sock. Is the docker daemon running?"
        let setup = ComputerSetup([look(0)])
        let store = setup.makeStore()
        // Before Docker has answered, there is nothing to say.
        #expect(store.dockerNote == nil && store.dockerHelp == nil && store.dockerSummary.isEmpty)
        store.opened()
        await until { store.docker != nil }
        #expect(store.dockerNote == "Docker isn’t on this Mac." && store.dockerSummary.isEmpty)
        await docker(.elsewhere, in: setup, store)
        #expect(store.dockerNote == "Docker works with another machine.")
        await docker(.stopped(words), in: setup, store)
        #expect(store.dockerNote == "Docker isn’t running." && store.dockerHelp == words)
        await docker(.running([]), in: setup, store)
        #expect(store.dockerNote == "No container runs." && store.dockerHelp == nil && store.dockerSummary.isEmpty)
        await docker(.running([apiContainer]), in: setup, store)
        #expect(store.dockerNote == nil && store.dockerSummary == "1 container")
        store.closed()
    }

    @Test func theRowOfDockerSaysHowManyContainersRun() async throws {
        let setup = ComputerSetup([reading(at: 0, dockerPrograms(), dock: [810])])
        setup.computer.docker = .stopped("docker gave no answer")
        let store = await setup.openStore()
        await until { store.docker != nil }
        let row = try #require(store.rows.first { $0.id == .docker })
        let holds = "holds \(memoryText(80 * MB))"
        #expect(store.title(of: .docker) == "Docker")
        // When Docker gives no list, the line counts its processes, as for an app.
        #expect(store.detail(of: row) == "6 processes" && store.dockerSummary == holds)
        await docker(.running([]), in: setup, store)
        #expect(store.detail(of: row) == "No containers" && store.dockerSummary == holds)
        await docker(.running([apiContainer]), in: setup, store)
        #expect(store.detail(of: row) == "1 container" && store.dockerSummary == "1 container · \(holds)")
        await docker(.running([apiContainer, postgresContainer, redisContainer]), in: setup, store)
        #expect(store.detail(of: row) == "3 containers" && store.dockerSummary == "3 containers · \(holds)")
        #expect(store.dockerSentence(row) == "Docker itself holds \(memoryText(80 * MB)) on this Mac. Its containers use \(memoryText(870 * MB)) of that.")
        // Without a memory from Docker, the sentence says only what Tug knows.
        await docker(.running([Container(id: "3c4d5e6f7a8b", name: "redis", image: "redis:8", memory: nil, processor: nil)]), in: setup, store)
        #expect(store.dockerSentence(row) == "Docker itself holds \(memoryText(80 * MB)) on this Mac.")
        store.closed()
    }

    /// Two sizes that the command could write, and that are more together than a count of bytes can hold.
    @Test func theMemoryOfHugeContainersDoesNotEndTug() async throws {
        let huge = try #require(bytes(ofDockerSize: "15000000TiB"))
        let setup = ComputerSetup([look(0)])
        setup.computer.docker = .running([
            Container(id: "1a2b3c4d5e6f", name: "api", image: nil, memory: huge, processor: nil),
            Container(id: "2b3c4d5e6f7a", name: "web", image: nil, memory: huge, processor: nil),
        ])
        let store = await setup.openStore()
        await until { store.docker != nil }
        #expect(store.containerMemory == .max)
        store.closed()
    }

    /// Review Focus 5: colima and OrbStack have the command, and no Docker Desktop.
    @Test func withoutDockerDesktopTheContainersShowWithoutWhatDockerHolds() async {
        let setup = ComputerSetup([look(0)])
        setup.computer.docker = .running([apiContainer, postgresContainer, redisContainer])
        let store = await setup.openStore()
        await until { store.docker != nil }
        #expect(store.dockerSummary == "3 containers" && store.dockerNote == nil && !store.rows.contains { $0.id == .docker })
        store.closed()
    }

    /// Review Focus 5: Docker Desktop runs, and its command is in none of the places.
    @Test func dockerDesktopWithoutItsCommandIsNotCalledMissing() async {
        let setup = ComputerSetup([reading(at: 0, dockerPrograms(), dock: [810])])
        let store = await setup.openStore()
        await until { store.docker != nil }
        #expect(store.docker == .missing && store.dockerNote == "Tug can’t find the docker command on this Mac.")
        store.closed()
    }
}
