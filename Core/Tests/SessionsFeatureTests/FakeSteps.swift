import Foundation
import TestSupport
@testable import SessionsFeature

/// What the plugin noted, from lines such as `"event":"PreToolUse","tool":"Read","file":"a.md"`.
func noted(_ fields: String...) -> Steps {
    Steps(fields.map { #"{"at":1798897581,\#($0)}"# + "\n" }.joined(), isCut: false)
}

/// A made-up plugin, which the test turns on and off as the person can in `/plugin`.
final class FakeSteps: StepsTools, @unchecked Sendable {
    struct State {
        var isOn = false
        var hasJQ = true
        var notes: [String: Steps] = [:]
        /// Instead of an answer whether it is on.
        var checkError: SessionError?
        /// Instead of turning it on or off.
        var changeError: SessionError?
        /// Each holds its kind until the test opens it.
        var gate: Gate?
        var checkGate: Gate?
        var readGate: Gate?
        var checks = 0
        var renewals = 0
        var changes: [String] = []
        var reads: [Set<String>] = []
        var tidied: [[ClaudeSession]] = []
    }

    private let lock = NSLock()
    private var inside = State()
    var state: State {
        get { lock.withLock { inside } }
        set { lock.withLock { inside = newValue } }
    }

    var hasJQ: Bool { state.hasJQ }

    func isOn(claude: String) async throws(SessionError) -> Bool {
        let (error, isOn, gate) = lock.withLock {
            inside.checks += 1
            return (inside.checkError, inside.isOn, inside.checkGate)
        }
        await gate?.pass()
        if let error { throw error }
        return isOn
    }

    func turnOn(claude: String) async throws(SessionError) { try await change("on", isOn: true) }
    func turnOff(claude: String) async throws(SessionError) { try await change("off", isOn: false) }

    private func change(_ name: String, isOn: Bool) async throws(SessionError) {
        let (error, gate) = lock.withLock {
            inside.changes.append(name)
            return (inside.changeError, inside.gate)
        }
        await gate?.pass()
        if let error { throw error }
        lock.withLock { inside.isOn = isOn }
    }

    func renew() async { lock.withLock { inside.renewals += 1 } }

    func steps(of sessions: Set<String>) async -> [String: Steps] {
        let (found, gate) = lock.withLock {
            inside.reads.append(sessions)
            return (inside.notes.filter { sessions.contains($0.key) }, inside.readGate)
        }
        await gate?.pass()
        return found
    }

    func tidyUp(open sessions: [ClaudeSession]) async { lock.withLock { inside.tidied.append(sessions) } }
}
