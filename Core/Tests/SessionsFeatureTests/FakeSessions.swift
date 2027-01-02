import Foundation
import Observation
import Shared
import TestSupport
@testable import SessionsFeature

/// A made-up Mac. It gives its answers one after the other, and the last one again and again.
final class FakeSessions: SessionTools, @unchecked Sendable {
    private let lock = NSLock()
    private var left: [Result<[ClaudeSession], SessionError>]
    private var commands: [String] = []
    private var places: [SessionPlace] = []
    private var chosen = ShowAnswer.shown
    private var hold: Gate?

    init(_ answers: [Result<[ClaudeSession], SessionError>]) { left = answers }

    var answers: [Result<[ClaudeSession], SessionError>] {
        get { lock.withLock { left } }
        set { lock.withLock { left = newValue } }
    }
    var showAnswer: ShowAnswer {
        get { lock.withLock { chosen } }
        set { lock.withLock { chosen = newValue } }
    }
    /// Holds each `show` until the test opens it.
    var gate: Gate? {
        get { lock.withLock { hold } }
        set { lock.withLock { hold = newValue } }
    }
    /// Where `claude` was, for each reading.
    var asked: [String] { lock.withLock { commands } }
    var shown: [SessionPlace] { lock.withLock { places } }

    func sessions(claude: String) async throws(SessionError) -> [ClaudeSession] {
        try lock.withLock {
            commands.append(claude)
            return left.count > 1 ? left.removeFirst() : left.first ?? .success([])
        }.get()
    }

    func show(_ place: SessionPlace) async -> ShowAnswer {
        let (answer, gate) = lock.withLock {
            places.append(place)
            return (chosen, hold)
        }
        await gate?.pass()
        return answer
    }
}

/// A `claude` that a test installs, moves and removes. It is found in these places, one check after the other, and then in the last one.
@MainActor @Observable final class FakeClaude: ClaudeFinding {
    @ObservationIgnored var finds: [String?]
    private(set) var checks = 0
    private(set) var path: String?
    private(set) var hasChecked = false
    let isChecking = false

    init(_ finds: [String?] = ["/Users/me/.local/bin/claude"]) { self.finds = finds }

    func check() async {
        checks += 1
        path = finds.count > 1 ? finds.removeFirst() : finds.first ?? nil
        hasChecked = true
    }
}

/// A store with a made-up Mac, and a clock and pauses that only the test moves.
@MainActor final class SessionSetup {
    final class Clock { var now = at("2027-01-02T12:00:00Z") }

    let mac: FakeSessions
    let claude: FakeClaude
    let clock = Clock()
    let pauses = Pauses()

    init(_ answers: Result<[ClaudeSession], SessionError>..., claude: FakeClaude = FakeClaude()) {
        mac = FakeSessions(answers)
        self.claude = claude
    }

    func makeStore() -> SessionStore {
        SessionStore(claude: claude, tools: mac, now: { [clock] in clock.now }, wait: { [pauses] in await pauses.wait($0) })
    }

    /// One whose window shows, and that has read once.
    func openStore() async -> SessionStore {
        let store = makeStore()
        store.opened()
        await pause()
        return store
    }

    /// Waits for the pause after a reading.
    func pause() async { await until { self.pauses.lengths.contains(SessionStore.pause) } }

    /// Lets the pause end, and the next reading come.
    func readAgain() async {
        pauses.end(SessionStore.pause)
        await pause()
    }
}
