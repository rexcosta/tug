import Foundation
import SwiftUI
import Testing
import TestSupport
@testable import SessionsFeature

private let claude = "/Users/me/.local/bin/claude"

/// The box with the steps on the right side.
@MainActor @Suite(.timeLimit(.minutes(1))) struct StepsBoxTests {
    private let setup = SessionSetup()

    /// The box of one session, after Tug asked Claude Code about the plugin.
    private func open(isOn: Bool, _ notes: Steps? = nil) async throws -> (store: SessionStore, box: NSWindow) {
        let session = try session(#""pid":1,"sessionId":"made-up-1","status":"busy""#), store = setup.makeStore()
        (setup.steps.state.isOn, setup.steps.state.notes) = (isOn, notes.map { ["made-up-1": $0] } ?? [:])
        await store.steps.check(claude: claude)
        await store.steps.read([session])
        return (store, draw(StepsBox(session: session, now: Date(timeIntervalSince1970: 1_798_897_581)).environment(store)))
    }

    private func shows(_ texts: String..., in window: NSWindow) async {
        for text in texts {
            await until { spoken(in: window).contains { $0.contains(text) } }
            #expect(spoken(in: window).contains { $0.contains(text) }, "\(text)")
        }
    }

    @Test func offItOffersThem() async throws {
        let (store, box) = try await open(isOn: false)
        await shows("Steps", "See what Claude does, step by step. That needs a small plugin in Claude Code.", in: box)
        #expect(press("Turn On…", in: box))
        // It asks first.
        #expect(store.steps.question == .on && setup.steps.state.changes.isEmpty)
    }

    @Test func onItShowsTheSteps() async throws {
        let (store, box) = try await open(isOn: true, noted(
            #""event":"UserPromptSubmit""#, #""event":"PreToolUse","tool":"Edit","file":"theme.css""#, #""event":"PreToolUse","tool":"Grep","agent":"Explore""#
        ))
        await shows("Explore · Searching the code", "Editing theme.css", "Thinking", clock(1_798_897_581), in: box)
        #expect(press("Turn Off…", in: box))
        #expect(store.steps.question == .off && setup.steps.state.changes.isEmpty)
    }

    /// A session can stay open for days.
    @Test func anOldStepHasItsDay() async throws {
        let (_, box) = try await open(isOn: true, Steps(#"{"at":\#(1_798_897_581 - 24 * 3_600),"event":"UserPromptSubmit"}"#, isCut: false))
        await shows("Thinking", "yesterday at ", in: box)
    }

    @Test func onWithoutAStepItSaysWhatToDo() async throws {
        let (_, box) = try await open(isOn: true)
        await shows("No steps yet. They start with your next prompt in this session. If they don’t, type this in it:", "/reload-plugins", "Turn Off…", in: box)
    }

    @Test func withoutJQItSaysHowToInstallIt() async throws {
        let (store, box) = try await open(isOn: false)
        setup.steps.state.hasJQ = false
        await store.steps.turnOn(claude: claude)
        await shows("The steps need “jq”, which isn’t on this Mac. Run this in Terminal:", "brew install jq", "Turn On…", in: box)
    }

    @Test func aRefusalSaysWhy() async throws {
        let (store, box) = try await open(isOn: false)
        setup.steps.state.changeError = .failed("✘ Not allowed here")
        await store.steps.turnOn(claude: claude)
        await shows("Claude Code didn’t change the plugin.", "✘ Not allowed here", "Turn On…", in: box)
    }

    @Test func whileItChangesThereIsNothingToPress() async throws {
        let (store, box) = try await open(isOn: false), gate = Gate()
        setup.steps.state.gate = gate
        let change = Task { await store.steps.turnOn(claude: claude) }
        await gate.waitForArrival()
        await until { !spoken(in: box).contains("Turn On…") }
        #expect(!press("Turn On…", in: box) && !press("Turn Off…", in: box))
        await gate.open()
        await change.value
        await shows("Turn Off…", in: box)
    }

    /// Until Claude Code has answered, each text could be wrong.
    @Test func beforeTheAnswerThereIsNoBox() throws {
        let box = draw(StepsBox(session: try session(#""pid":1"#), now: .now).environment(setup.makeStore()))
        #expect(!spoken(in: box).contains("Steps"))
    }

    private func clock(_ seconds: TimeInterval) -> String { Date(timeIntervalSince1970: seconds).formatted(date: .omitted, time: .shortened) }
}
