import Foundation
import Testing
import TestSupport
@testable import SessionsFeature

private let claude = "/Users/me/.local/bin/claude"
private let reading = #""event":"PreToolUse","tool":"Read","file":"a.md""#

/// When Tug asks Claude Code about the plugin, when it reads the notes, and what a click does.
@MainActor @Suite(.timeLimit(.minutes(1))) struct StepsStoreTests {
    private let tools = FakeSteps()

    private func made(_ pid: Int = 1, id: String? = "made-up-1") throws -> ClaudeSession {
        try session(#""pid":\#(pid),"status":"busy""# + (id.map { #","sessionId":"\#($0)""# } ?? ""))
    }

    /// One that has asked Claude Code once.
    private func makeStore(isOn: Bool = true) async -> StepsStore {
        tools.state.isOn = isOn
        let store = StepsStore(tools: tools)
        await store.check(claude: claude)
        return store
    }

    // MARK: On and off

    @Test func itAsksClaudeCode() async {
        let store = StepsStore(tools: tools)
        #expect(store.state == .unknown)
        tools.state.isOn = true
        await store.check(claude: claude)
        #expect(store.state == .on && tools.state.renewals == 1)
        // The person turned it off in `/plugin`.
        tools.state.isOn = false
        await store.check(claude: claude)
        #expect(store.state == .off && tools.state.renewals == 1)
    }

    @Test func withoutAnAnswerNothingChanges() async {
        let store = await makeStore()
        tools.state.checkError = .failed("")
        await store.check(claude: claude)
        #expect(store.state == .on)
    }

    @Test func turningOnAndOff() async throws {
        let store = await makeStore(isOn: false), session = try made()
        await store.turnOn(claude: claude)
        #expect(store.state == .on && store.problem == nil)
        tools.state.notes = ["made-up-1": noted(reading)]
        await store.read([session])
        #expect(store[session]?.current == "Reading a.md")
        await store.turnOff(claude: claude)
        #expect(store.state == .off && tools.state.changes == ["on", "off"])
        // The last step would look like what Claude does now, also when the person turns the steps on again.
        #expect(store[session] == nil)
        await store.turnOn(claude: claude)
        #expect(store[session] == nil)
    }

    @Test func aRefusalSaysWhy() async {
        let store = await makeStore(isOn: false)
        tools.state.changeError = .failed("✘ Not allowed here")
        await store.turnOn(claude: claude)
        #expect(store.state == .off && store.problem == "✘ Not allowed here")
        tools.state.changeError = nil
        await store.turnOn(claude: claude)
        #expect(store.state == .on && store.problem == nil)
        tools.state.changeError = .noCommand
        await store.turnOff(claude: claude)
        #expect(store.state == .on && store.problem == "")
    }

    @Test func aRefusalGoesWhenThePersonDidIt() async {
        let store = await makeStore()
        tools.state.changeError = .failed("Not allowed here")
        await store.turnOff(claude: claude)
        await store.check(claude: claude)
        #expect(store.state == .on && store.problem == "Not allowed here")
        // In `/plugin`.
        tools.state.isOn = false
        await store.check(claude: claude)
        #expect(store.state == .off && store.problem == nil)
    }

    @Test func withoutJQItTurnsNothingOn() async {
        let store = await makeStore(isOn: false)
        tools.state.hasJQ = false
        await store.turnOn(claude: claude)
        #expect(store.state == .noJQ && tools.state.changes.isEmpty)
        tools.state.hasJQ = true
        await store.turnOn(claude: claude)
        #expect(store.state == .on)
    }

    /// The person comes back from Terminal while it is being installed, and once more afterwards.
    @Test func theHintAboutJQStaysUntilItIsThere() async {
        let store = await makeStore(isOn: false)
        tools.state.hasJQ = false
        await store.turnOn(claude: claude)
        await store.check(claude: claude)
        #expect(store.state == .noJQ)
        tools.state.hasJQ = true
        await store.check(claude: claude)
        #expect(store.state == .off)
    }

    @Test func aSecondClickWhileItChangesDoesNothing() async {
        let store = await makeStore(isOn: false), gate = Gate()
        tools.state.gate = gate
        let first = Task { await store.turnOn(claude: claude) }
        await gate.waitForArrival()
        #expect(store.state == .changing)
        await store.turnOn(claude: claude)
        await store.turnOff(claude: claude)
        // Claude Code would say how it was before.
        await store.check(claude: claude)
        #expect(store.state == .changing && tools.state.changes == ["on"] && tools.state.checks == 1)
        await gate.open()
        await first.value
        #expect(store.state == .on)
    }

    /// Claude Code says how it was before the click.
    @Test func aLateAnswerDoesNotEndAChange() async {
        let store = await makeStore(isOn: false), asked = Gate(), changed = Gate()
        (tools.state.checkGate, tools.state.gate) = (asked, changed)
        let check = Task { await store.check(claude: claude) }
        await asked.waitForArrival()
        let change = Task { await store.turnOn(claude: claude) }
        await changed.waitForArrival()
        await asked.open()
        await check.value
        #expect(store.state == .changing)
        await changed.open()
        await change.value
        #expect(store.state == .on)
    }

    /// It says how it was before the click, and comes when the change is over.
    @Test func anAnswerFromBeforeAChangeDoesNotCount() async {
        let store = await makeStore(), asked = Gate()
        tools.state.checkGate = asked
        let check = Task { await store.check(claude: claude) }
        await asked.waitForArrival()
        await store.turnOff(claude: claude)
        await asked.open()
        await check.value
        #expect(store.state == .off)
    }

    // MARK: The notes

    @Test(arguments: [false, true]) func whileItIsOffNothingIsRead(hasAsked: Bool) async throws {
        let store = hasAsked ? await makeStore(isOn: false) : StepsStore(tools: tools), session = try made()
        tools.state.notes = ["made-up-1": noted(reading)]
        await store.read([session])
        #expect(tools.state.reads.isEmpty && store[session] == nil)
    }

    @Test func itReadsTheNotesOfTheOpenSessions() async throws {
        let store = await makeStore()
        // Claude Code lists the second one without an ID.
        let sessions = [try made(), try made(2, id: nil)]
        await store.read(sessions)
        #expect(tools.state.reads == [["made-up-1"]] && tools.state.tidied == [sessions])
        #expect(store[sessions[1]] == nil)
    }

    /// The person turns it off while Tug reads the notes.
    @Test func lateNotesDoNotComeBack() async throws {
        let store = await makeStore(), session = try made(), gate = Gate()
        (tools.state.notes, tools.state.readGate) = (["made-up-1": noted(reading)], gate)
        let read = Task { await store.read([session]) }
        await gate.waitForArrival()
        await store.turnOff(claude: claude)
        await gate.open()
        await read.value
        #expect(store.state == .off && store[session] == nil)
    }

    /// The person can turn it off in `/plugin`, and then no session deletes its own notes.
    @Test func theNotesGoAlsoWhileItIsOff() async throws {
        let store = await makeStore(isOn: false), session = try made()
        await store.read([session])
        #expect(tools.state.tidied == [[session]])
    }
}
