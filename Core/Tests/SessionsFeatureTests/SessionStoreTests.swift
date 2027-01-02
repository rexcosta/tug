import Foundation
import Testing
import TestSupport
@testable import SessionsFeature

/// When Tug reads the sessions, which one is selected, and what a click does.
@MainActor @Suite(.timeLimit(.minutes(1))) struct SessionStoreTests {
    private static let tab = SessionPlace(app: "Terminal", url: URL(filePath: "/System/Applications/Utilities/Terminal.app"), tab: "/dev/ttys004")

    /// In a tab of Terminal, if not said otherwise.
    private func made(_ pid: Int32, _ status: String = "busy", id: String? = nil, startedAt: Int = 1_000, place: SessionPlace? = tab) throws -> ClaudeSession {
        var made = try session(#""pid":\#(pid),"status":"\#(status)","sessionId":"\#(id ?? "made-up-\(pid)")""#, startedAt: startedAt)
        made.place = place
        return made
    }

    // MARK: When it reads

    @Test func itReadsWhileSomeoneCanSeeTheWindow() async throws {
        let setup = SessionSetup(.success([try made(1)]))
        let store = await setup.openStore()
        #expect(setup.mac.asked == ["/Users/me/.local/bin/claude"] && store.sessions.count == 1 && store.hasRead)
        await setup.readAgain()
        #expect(setup.mac.asked.count == 2)
        store.cameToFront()
        await until { setup.mac.asked.count == 3 }
        store.refresh()
        #expect(store.isReading)
        await until { !store.isReading }
        #expect(setup.mac.asked.count == 4)
        store.closed()
        await until { setup.pauses.lengths.isEmpty }
        #expect(setup.mac.asked.count == 4)
    }

    /// Covered by another window, minimised, or on another Space.
    @Test func aWindowThatNobodySeesReadsNothing() async throws {
        let setup = SessionSetup(.success([try made(1)]))
        let store = await setup.openStore()
        store.isVisible = false
        await until { setup.pauses.lengths.isEmpty }
        #expect(setup.mac.asked.count == 1 && store.sessions.count == 1)
        store.isVisible = true
        await setup.pause()
        #expect(setup.mac.asked.count == 2)
    }

    @Test func theCardReadsWithoutTheWindow() async throws {
        let setup = SessionSetup(.success([try made(1)])), store = setup.makeStore()
        #expect(!store.hasRead)
        await store.look()
        #expect(store.sessions.map(\.pid) == [1] && store.hasRead && store.readAt == setup.clock.now)
        #expect(setup.pauses.lengths.isEmpty)
    }

    /// The window and the card show the same, and one reading is enough for both.
    @Test func aFreshReadingIsEnoughForTheCard() async throws {
        let setup = SessionSetup(.success([try made(1)])), store = setup.makeStore()
        await store.look()
        setup.clock.now += 1
        await store.look()
        #expect(setup.mac.asked.count == 1)
        setup.clock.now += 1
        await store.look()
        #expect(setup.mac.asked.count == 2)
        // Someone set the clock back.
        setup.clock.now -= 3600
        await store.look()
        #expect(setup.mac.asked.count == 3)
        // One that failed after it isn't enough.
        setup.mac.answers = [.failure(.failed(""))]
        setup.clock.now += 1
        store.refresh()
        await until { store.problem != nil }
        await store.look()
        #expect(setup.mac.asked.count == 5)
    }

    // MARK: Which one is selected

    @Test func theFirstOneIsSelectedAndStaysSo() async throws {
        let setup = SessionSetup(.success([try made(1, startedAt: 2_000), try made(2)]))
        let store = await setup.openStore()
        #expect(store.selected?.pid == 1)
        // Another one waits for the person, and is the first now.
        setup.mac.answers = [.success([try made(2, "waiting"), try made(1)])]
        await setup.readAgain()
        #expect(store.selected?.pid == 1)
        // `/clear`.
        setup.mac.answers = [.success([try made(2, "waiting"), try made(1, id: "made-up-9")])]
        await setup.readAgain()
        #expect(store.selected?.sessionID == "made-up-9")
        // It ended.
        setup.mac.answers = [.success([try made(2, "waiting"), try made(3)])]
        await setup.readAgain()
        #expect(store.selected?.pid == 2)
        setup.mac.answers = [.success([])]
        await setup.readAgain()
        #expect(store.selected == nil)
    }

    @Test func aWindowThatOpensAgainStartsAtTheTop() async throws {
        let setup = SessionSetup(.success([try made(1), try made(2)]))
        let store = await setup.openStore()
        store.selectedID = .process(2)
        store.closed()
        await until { setup.pauses.lengths.isEmpty }
        store.opened()
        await setup.pause()
        #expect(store.selected?.pid == 1)
    }

    @Test func theOneThatTheCardChoseIsSelected() async throws {
        let setup = SessionSetup(.success([try made(1), try made(2)])), store = setup.makeStore()
        store.selectedID = .process(2)
        store.opened()
        await setup.pause()
        #expect(store.selected?.pid == 2)
    }

    /// The card reads while the window is closed, and another one can be the first by the time that the window opens.
    @Test func theCardSelectsNothing() async throws {
        let setup = SessionSetup(.success([try made(1)]), .success([try made(2, "waiting"), try made(1)])), store = setup.makeStore()
        await store.look()
        #expect(store.selectedID == nil)
        store.opened()
        await setup.pause()
        #expect(store.selected?.pid == 2)
    }

    // MARK: When it can't read

    @Test func aFailureKeepsWhatWasThere() async throws {
        let setup = SessionSetup(.success([try made(1)]), .failure(.failed("error: x")), .success([try made(2)]))
        let store = await setup.openStore(), first = setup.clock.now
        setup.clock.now += 3
        await setup.readAgain()
        #expect(store.sessions.map(\.pid) == [1] && store.problem == SessionStore.failure && store.problemDetail == "error: x")
        #expect(store.readAt == first)
        await setup.readAgain()
        #expect(store.sessions.map(\.pid) == [2] && store.problem == nil && store.problemDetail == nil)
    }

    @Test func aFailureIsNoAnswer() async {
        let setup = SessionSetup(.failure(.failed(""))), store = setup.makeStore()
        await store.look()
        #expect(!store.hasRead && store.problem == SessionStore.failure && store.problemDetail == nil)
    }

    /// Each check can start the person's login shell, which takes seconds.
    @Test func withoutClaudeItAsksNobody() async throws {
        let setup = SessionSetup(.success([try made(1)]), claude: FakeClaude([nil]))
        let store = await setup.openStore()
        for _ in 1...3 { await setup.readAgain() }
        #expect(setup.mac.asked.isEmpty && setup.claude.checks == 1 && setup.claude.isMissing && !store.hasRead && store.problem == nil)
        setup.claude.finds = ["/opt/homebrew/bin/claude"]
        store.refresh()
        await until { store.hasRead }
        #expect(setup.claude.checks == 2 && setup.mac.asked == ["/opt/homebrew/bin/claude"])
    }

    /// The person may have installed it while the window was closed.
    @Test func aWindowThatOpensAgainLooksForClaude() async throws {
        let setup = SessionSetup(.success([try made(1)]), claude: FakeClaude([nil, "/opt/homebrew/bin/claude"]))
        let store = await setup.openStore()
        #expect(setup.claude.isMissing)
        store.closed()
        await until { setup.pauses.lengths.isEmpty }
        store.opened()
        await until { store.hasRead }
        #expect(store.sessions.count == 1 && setup.claude.checks == 2)
    }

    /// As after an update, or another way to install it.
    @Test func whenClaudeMovedItLooksAgain() async throws {
        let setup = SessionSetup(.failure(.noCommand), .success([try made(1)]), claude: FakeClaude(["/old/claude", "/new/claude"]))
        let store = setup.makeStore()
        await store.look()
        #expect(setup.mac.asked == ["/old/claude", "/new/claude"] && store.sessions.count == 1 && store.problem == nil)
    }

    @Test func whenClaudeIsGoneItSaysSo() async throws {
        let setup = SessionSetup(.success([try made(1)]), .failure(.noCommand), claude: FakeClaude(["/old/claude", nil]))
        let store = setup.makeStore()
        await store.look()
        setup.clock.now += 5
        await store.look()
        #expect(setup.claude.isMissing && setup.mac.asked.count == 2)
    }

    // MARK: Showing one

    @Test func aClickShowsItsTab() async throws {
        let setup = SessionSetup(.success([try made(1)])), store = setup.makeStore()
        #expect(await store.show(try made(1)))
        #expect(setup.mac.shown == [Self.tab] && setup.mac.asked.isEmpty)
        // The person closed that tab meanwhile, so the list is old.
        setup.mac.showAnswer = .gone
        #expect(await store.show(try made(1)))
        #expect(setup.mac.shown.count == 2 && setup.mac.asked.count == 1)
    }

    @Test func withoutAnAppItIsSelected() async throws {
        let setup = SessionSetup(), store = setup.makeStore()
        #expect(await !store.show(try made(1, place: nil)))
        #expect(store.selectedID == .process(1) && setup.mac.shown.isEmpty)
    }

    @Test func whenMacOSRefusesTheWindowSaysSo() async throws {
        let setup = SessionSetup(), store = setup.makeStore()
        setup.mac.showAnswer = .notAllowed
        #expect(await !store.show(try made(1)))
        #expect(store.isNotAllowed && store.selectedID == .process(1))
        // The person allowed it meanwhile.
        setup.mac.showAnswer = .shown
        #expect(await store.show(try made(1)))
        #expect(!store.isNotAllowed)
    }

    /// The first click can wait for two minutes, because macOS asks the person something.
    @Test func aSecondClickWhileItShowsDoesNothing() async throws {
        let setup = SessionSetup(), store = setup.makeStore(), gate = Gate(), clicked = try made(1)
        setup.mac.gate = gate
        let first = Task { await store.show(clicked) }
        await gate.waitForArrival()
        #expect(await store.show(clicked))
        #expect(setup.mac.shown.count == 1)
        await gate.open()
        #expect(await first.value)
        #expect(await store.show(clicked))
        #expect(setup.mac.shown.count == 2)
    }
}
