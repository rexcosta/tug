import Shared
import SwiftUI
import Testing
import TestSupport
@testable import ComputerFeature

private let udid = "4A1B2C3D-5E6F-4A7B-8C9D-0E1F2A3B4C5D"
private let xcodeRow = Row.Kind.app("/Applications/Xcode.app")

/// Xcode with a compiler, a simulator, and a program of the system.
private func look(_ number: Int) -> Reading {
    let time = Double(number)
    return reading(at: time * 2, [
        program(1, "/sbin/launchd", parent: 0, own: false), program(2, "/usr/libexec/logd", own: false),
        program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode", memory: 2 * GB, time: time * 0.28),
        program(401, "/Applications/Xcode.app/Contents/Developer/usr/bin/swift-frontend", parent: 400, memory: 300 * MB, time: time),
        program(50, "/x/launchd_sim", memory: 300 * MB), program(700, "/usr/libexec/trustd", memory: 150 * MB),
    ], dock: [400], machine: machine(busy: UInt64(10_000 + number * 1_400), idle: UInt64(50_000 + number * 1_400)), launches: [
        50: Launch(arguments: ["launchd_sim"], environment: ["SIMULATOR_UDID": udid, "SIMULATOR_DEVICE_NAME": "iPhone 18 Pro"]),
    ])
}

@MainActor @Suite struct ComputerWindowTests {
    private func draw(_ store: ComputerStore) -> NSWindow {
        TestSupport.draw(ComputerWindow(computer: store), size: NSSize(width: 1040, height: 720), isSeen: true)
    }

    /// Whether the window shows this text, once SwiftUI has drawn again. Numbers are left out of these texts: this Mac may write them with
    /// a comma.
    private func shows(_ text: String, in window: NSWindow) async -> Bool {
        await until { spoken(in: window).contains { $0.contains(text) } }
        return spoken(in: window).contains { $0.contains(text) }
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        let setup = ComputerSetup([look(0), look(1)])
        let store = setup.makeStore()
        let window = draw(store)
        // It reads by itself when it opens, and again half a second later.
        await until { store.numbers != nil && store.mac != nil && store.disk != nil && setup.pauses.lengths.contains(ComputerStore.firstPause) }
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.numbers?.processor != nil }
        window.layoutIfNeeded()
        #expect(window.title == "Computer" && window.subtitle == "MacBook Pro · M3 Max" && store.selection == .mac)
        #expect(store.numbers?.processor == 50)
        for text in ["MacBook Pro · M3 Max · 14 cores · 36 GB", "14 cores", "of 36 GB in use", "Pressure: normal", "Macintosh HD", "Simulators and emulators"] {
            #expect(await shows(text, in: window), "\(text)")
        }
        // One simulator runs.
        #expect(await shows("1 runs", in: window))
        store.order = .processor
        window.layoutIfNeeded()
        store.closed()
    }

    @Test func aClickOnADeviceShowsWhatIsInsideIt() async {
        let setup = ComputerSetup([look(0)])
        let store = await setup.openStore()
        let window = draw(store)
        window.layoutIfNeeded()
        #expect(press("iPhone 18 Pro", in: window) && store.selection == .row(.simulator(udid)))
        window.layoutIfNeeded()
        #expect(press("This Mac", in: window) && store.selection == .mac)
        store.closed()
    }

    @Test func eachKindOfRowNeedsOnlyWhatItIsGiven() async {
        let setup = ComputerSetup([look(0), look(1)])
        let store = await setup.openStore(readings: 2)
        let window = draw(store)
        let texts: [Row.Kind: String] = [
            xcodeRow: "What’s inside", .program("trustd"): "One program, with nothing else inside.",
            // The made-up simulator has one program.
            .simulator(udid): "One program, with nothing else inside.", .others: "All the programs that are too small for a row of their own.",
        ]
        for kind in [xcodeRow, .program("trustd"), .simulator(udid), .others] {
            store.selection = .row(kind)
            window.layoutIfNeeded()
            #expect(store.selectedRow?.id == kind)
            #expect(await shows(texts[kind] ?? "", in: window), "\(kind)")
        }
        // Other programs has no list of what is inside it.
        #expect(!spoken(in: window).contains { $0.contains("swift-frontend") })
        store.selection = .row(xcodeRow)
        for text in ["swift-frontend", "of the whole Mac", "of the Mac’s 36 GB"] { #expect(await shows(text, in: window), "\(text)") }
        store.closed()
    }

    @Test func systemShowsWhatPSSays() async {
        let setup = ComputerSetup([look(0), look(1)])
        setup.computer.ps = .success([2: PSLine(processorTime: 1, memory: 10 * MB)])
        let store = await setup.openStore(readings: 2)
        let window = draw(store)
        window.layoutIfNeeded()
        // The window opens on This Mac, so System is selected after it is drawn.
        store.selection = .row(.system)
        await until { store.systemParts != nil }
        window.layoutIfNeeded()
        for text in ["macOS itself", "Wired Memory in Activity Monitor", "Memory here is what each program has in memory right now. Activity Monitor counts it in another way.", "logd"] {
            #expect(await shows(text, in: window), "\(text)")
        }
        store.closed()
    }

    @Test func systemSaysWhenTugCannotLookInside() async {
        let setup = ComputerSetup([look(0), look(1)])
        setup.computer.ps = .failure(.failed("ps: illegal option"))
        let store = await setup.openStore(readings: 2)
        let window = draw(store)
        window.layoutIfNeeded()
        store.selection = .row(.system)
        await until { store.systemProblem != nil }
        window.layoutIfNeeded()
        #expect(await shows("Tug can’t look inside macOS’s own programs on this Mac.", in: window))
        store.closed()
    }

    @Test func whatIsMissingNeedsOnlyWhatItIsGiven() async {
        let short = reading(at: 0, [program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode")], dock: [400], machine: machine(swap: GB, pressure: .critical))
        let setup = ComputerSetup([short, reading(at: 2, [], machine: nil)])
        (setup.computer.disk, setup.computer.mac) = (Disk(name: "Macintosh HD", total: 1_000_000_000_000, free: 50_000_000_000), Mac(model: nil, chip: "M3 Max", cores: 14, memory: 36 * GB))
        // The second reading has no numbers, and what the first one found stays.
        let store = await setup.openStore(readings: 1)
        setup.pauses.end(ComputerStore.firstPause)
        await until { store.problem != nil && store.disk != nil && store.mac != nil }
        let window = draw(store)
        window.layoutIfNeeded()
        #expect(store.devices.isEmpty && window.subtitle == "M3 Max" && store.numbers != nil)
        // Red, as in the Disk Space widget of the dashboard, which has the same limit.
        #expect(store.diskLevel == .critical)
        for text in ["No simulator or emulator runs.", "Nearly out", "Almost full", "Swap: ", "macOS gave no numbers for this Mac."] {
            #expect(await shows(text, in: window), "\(text)")
        }
        store.closed()
    }

    /// The Disk Space widget of the dashboard shows the same disk. A number that is written in another way there looks like another number.
    @Test func theDiskIsWrittenAsTheDashboardWritesIt() async {
        let setup = ComputerSetup([look(0)])
        setup.computer.disk = Disk(name: "Macintosh HD", total: 500_100_000_000, free: 123_400_000_000)
        let store = await setup.openStore()
        let window = draw(store)
        window.layoutIfNeeded()
        #expect(store.diskLevel == .normal)
        // "123.4 GB", and "123,4 GB" on a Mac that writes a comma.
        for text in ["\(fileSize(123_400_000_000)) free", "of \(fileSize(500_100_000_000))"] { #expect(await shows(text, in: window), "\(text)") }
        store.closed()
    }

    /// Before anything was read, every number is a dash and nothing is missing yet.
    @Test func beforeTheFirstReadingItShowsDashes() async {
        let setup = ComputerSetup([look(0)])
        let gate = Gate()
        setup.computer.beforeAnswer = { _ in await gate.pass() }
        let store = setup.makeStore()
        let window = draw(store)
        await gate.waitForArrival()
        window.layoutIfNeeded()
        #expect(store.numbers == nil && window.subtitle == "")
        for text in ["–", "This Mac"] { #expect(await shows(text, in: window), "\(text)") }
        await gate.open()
        store.closed()
    }

    /// The window of a test says that someone can see it, until the test says something else.
    @Test func itTellsTheStoreWhetherSomeoneCanSeeIt() throws {
        let store = ComputerSetup([look(0)]).makeStore(), window = try #require(draw(store) as? SeenWindow)
        for isSeen in [true, false, true] {
            window.isSeen = isSeen
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
            #expect(store.isVisible == isSeen)
        }
        store.closed()
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(ComputerWindow.id == "computer") }

    @Test func thisMacShowsTheContainersOfDocker() async {
        let setup = ComputerSetup([reading(at: 0, dockerPrograms(), dock: [810])])
        setup.computer.docker = .running([apiContainer, postgresContainer, redisContainer])
        let store = await setup.openStore()
        await until { store.docker != nil }
        let window = draw(store)
        window.layoutIfNeeded()
        for text in ["3 containers · holds", "api", "node:22", "postgres-dev", "postgres:17", "redis:8"] { #expect(await shows(text, in: window), "\(text)") }
        store.closed()
    }

    @Test func dockerSaysWhatIsMissing() async {
        let lines: [(DockerAnswer, String)] = [
            (.missing, "Docker isn’t on this Mac."), (.elsewhere, "Docker works with another machine."),
            (.stopped("Cannot connect to the Docker daemon."), "Docker isn’t running."), (.running([]), "No container runs."),
        ]
        for (answer, text) in lines {
            let setup = ComputerSetup([look(0)])
            setup.computer.docker = answer
            let store = await setup.openStore()
            await until { store.docker != nil }
            let window = draw(store)
            window.layoutIfNeeded()
            #expect(await shows(text, in: window), "\(text)")
            store.closed()
        }
    }

    @Test func theRowOfDockerShowsItsContainers() async {
        let setup = ComputerSetup([reading(at: 0, dockerPrograms(), dock: [810])])
        setup.computer.docker = .running([apiContainer, postgresContainer, redisContainer])
        let store = await setup.openStore()
        await until { store.docker != nil }
        let window = draw(store)
        window.layoutIfNeeded()
        store.selection = .row(.docker)
        window.layoutIfNeeded()
        #expect(store.selectedRow?.id == .docker)
        for text in ["Docker Desktop · 3 containers", "Containers", "postgres:17", "Docker itself holds", "Its containers use"] {
            #expect(await shows(text, in: window), "\(text)")
        }
        // Its containers are inside it, and not its programs.
        #expect(!spoken(in: window).contains { $0.contains("com.docker.backend") })
        store.closed()
    }

    @Test func theRowOfDockerSaysWhenDockerGivesNoList() async {
        let setup = ComputerSetup([reading(at: 0, dockerPrograms(), dock: [810])])
        setup.computer.docker = .stopped("Cannot connect to the Docker daemon.")
        let store = await setup.openStore()
        await until { store.docker != nil }
        let window = draw(store)
        window.layoutIfNeeded()
        store.selection = .row(.docker)
        window.layoutIfNeeded()
        for text in ["Docker Desktop · 6 processes", "Containers", "Docker isn’t running."] { #expect(await shows(text, in: window), "\(text)") }
        store.closed()
    }
}
