import Foundation
import TestSupport
@testable import ComputerFeature

/// A made-up Mac. It gives its readings one after the other, and the last one again and again.
final class FakeComputer: ComputerTools, @unchecked Sendable {
    private let lock = NSLock()
    private var left: [Reading]
    private var recorded: [String] = []
    private var given: [String] = []
    private var chosenDisk: Disk? = Disk(name: "Macintosh HD", total: 500_100_000_000, free: 123_400_000_000)
    private var chosenMac = Mac(model: "MacBook Pro", chip: "M3 Max", cores: 14, memory: 36 * GB)
    private var chosenPS: Result<[Int32: PSLine], ComputerError> = .success([:])
    private var chosenEmulators: [String: EmulatorName] = [:]
    private var chosenDocker = DockerAnswer.missing
    private var hold: @Sendable (String) async -> Void = { _ in }

    init(_ readings: [Reading]) { left = readings }

    var readings: [Reading] {
        get { lock.withLock { left } }
        set { lock.withLock { left = newValue } }
    }
    var disk: Disk? {
        get { lock.withLock { chosenDisk } }
        set { lock.withLock { chosenDisk = newValue } }
    }
    var mac: Mac {
        get { lock.withLock { chosenMac } }
        set { lock.withLock { chosenMac = newValue } }
    }
    var ps: Result<[Int32: PSLine], ComputerError> {
        get { lock.withLock { chosenPS } }
        set { lock.withLock { chosenPS = newValue } }
    }
    var emulators: [String: EmulatorName] {
        get { lock.withLock { chosenEmulators } }
        set { lock.withLock { chosenEmulators = newValue } }
    }

    var docker: DockerAnswer {
        get { lock.withLock { chosenDocker } }
        set { lock.withLock { chosenDocker = newValue } }
    }

    /// "reading", "disk", "mac", "ps", "emulator Medium_Phone", "docker", in the order of the calls.
    var calls: [String] { lock.withLock { recorded } }
    /// The same calls, in the order in which their answers were given. A call that a test holds is not in it yet.
    var answered: [String] { lock.withLock { given } }
    func count(_ call: String) -> Int { calls.count { $0 == call } }

    /// Runs before each answer, so that a test can hold it.
    var beforeAnswer: @Sendable (String) async -> Void {
        get { lock.withLock { hold } }
        set { lock.withLock { hold = newValue } }
    }

    /// `value` is from the moment of the question, also when the answer comes much later.
    private func answer<Value: Sendable>(_ call: String, _ value: () -> Value) async -> Value {
        let (value, hold) = lock.withLock {
            recorded.append(call)
            return (value(), hold)
        }
        await hold(call)
        lock.withLock { given.append(call) }
        return value
    }

    func reading() async -> Reading {
        await answer("reading") {
            left.count > 1 ? left.removeFirst() : left.first ?? Reading(at: 0, machine: nil, programs: [], dockApps: [], devices: [:])
        }
    }

    func disk() async -> Disk? { await answer("disk") { chosenDisk } }
    func mac() async -> Mac { await answer("mac") { chosenMac } }
    func psLines() async throws(ComputerError) -> [Int32: PSLine] { try await answer("ps") { chosenPS }.get() }
    func emulator(avd: String) async -> EmulatorName? { await answer("emulator \(avd)") { chosenEmulators[avd] } }
    func docker() async -> DockerAnswer { await answer("docker") { chosenDocker } }
}

/// A store with a made-up Mac, a clock and pauses that only the test moves, and preferences that last as long as the test.
@MainActor final class ComputerSetup {
    final class Clock { var now = at("2026-12-31T15:00:00Z") }

    let computer: FakeComputer
    let clock = Clock()
    let defaults = MemoryDefaults()
    let pauses = Pauses()

    init(_ readings: [Reading]) { computer = FakeComputer(readings) }

    func makeStore() -> ComputerStore {
        ComputerStore(tools: computer, defaults: defaults, now: { [clock] in clock.now }, wait: { [pauses] in await pauses.wait($0) })
    }

    /// One whose window shows, and that has read `count` times.
    func openStore(readings count: Int = 1) async -> ComputerStore {
        let store = makeStore()
        store.opened()
        for number in 1...count {
            // The store pauses when it has taken a reading: half a second after the first, 2 seconds after each later one.
            let pause = number == 1 ? ComputerStore.firstPause : ComputerStore.pause
            await until { self.computer.count("reading") >= number && self.pauses.lengths.contains(pause) }
            if number < count { pauses.end(pause) }
        }
        return store
    }
}
