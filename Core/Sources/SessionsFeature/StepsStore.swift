import Foundation
import Observation

/// What the sessions do, step by step, if the person wants that. It needs a plugin in Claude Code, which notes the steps.
@MainActor @Observable
final class StepsStore {
    enum State: Equatable, Sendable {
        /// Claude Code hasn't said yet.
        case unknown
        case off
        case on
        /// Claude Code adds the plugin, or takes it out.
        case changing
        /// The person wanted to turn it on, and this Mac has no `jq`.
        case noJQ
    }

    /// What Tug asks the person before it changes something.
    enum Question: Sendable { case on, off }

    /// The window asks it.
    var question: Question?
    private(set) var state = State.unknown
    /// What Claude Code said when it refused the last change. It can be nothing.
    private(set) var problem: String?
    /// By the `sessionID`.
    private var notes: [String: Steps] = [:]

    @ObservationIgnored private let tools: any StepsTools

    init(tools: any StepsTools) { self.tools = tools }

    /// The steps of a session. Nil while Tug has none.
    subscript(session: ClaudeSession) -> Steps? { session.sessionID.flatMap { notes[$0] } }

    /// Asks Claude Code whether the plugin is on. The person can also change that in `/plugin`.
    func check(claude: String) async {
        let before = state
        guard before != .changing, let isOn = try? await tools.isOn(claude: claude) else { return }
        // After a click, the answer says how it was.
        guard state == before else { return }
        // What to do about a missing `jq` stays until it is there.
        let found: State = isOn ? .on : state == .noJQ && !tools.hasJQ ? .noJQ : .off
        // The person did it in `/plugin`, such as after a refusal.
        if found != state { problem = nil }
        set(found)
        // This Tug can have a newer plugin.
        if isOn { await tools.renew() }
    }

    /// Reads the notes of the open sessions, and deletes those of all others.
    func read(_ sessions: [ClaudeSession]) async {
        if state == .on {
            let found = await tools.steps(of: Set(sessions.compactMap(\.sessionID)))
            // The person can turn it off meanwhile.
            if state == .on { notes = found }
        }
        await tools.tidyUp(open: sessions)
    }

    func turnOn(claude: String) async {
        guard state == .off || state == .noJQ else { return }
        guard tools.hasJQ else { return set(.noJQ) }
        await change(to: .on) { [tools] () async throws(SessionError) in try await tools.turnOn(claude: claude) }
    }

    func turnOff(claude: String) async {
        guard state == .on else { return }
        await change(to: .off) { [tools] () async throws(SessionError) in try await tools.turnOff(claude: claude) }
    }

    private func change(to wanted: State, _ act: () async throws(SessionError) -> Void) async {
        problem = nil
        set(.changing)
        do throws(SessionError) {
            try await act()
            set(wanted)
        } catch {
            set(wanted == .on ? .off : .on)
            problem = if case .failed(let words) = error { words } else { "" }
        }
    }

    /// Without the plugin, the last step would still look like what Claude does now.
    private func set(_ state: State) {
        self.state = state
        if state != .on { notes = [:] }
    }
}
