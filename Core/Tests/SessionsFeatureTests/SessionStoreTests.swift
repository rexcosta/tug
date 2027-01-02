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

    // MARK: When `claude` isn't there

    private static let nvm = "/Users/me/.nvm/versions/node/v22.12.0/bin/claude"

    /// The login shell can take seconds to start, so it is asked once, and when the person wants to know.
    @Test func withoutClaudeItAsksTheShellOnce() async throws {
        let setup = SessionSetup(.success([try made(1)]), claude: FakeClaude(nil))
        let store = await setup.openStore()
        for _ in 1...3 { await setup.readAgain() }
        await store.look()
        #expect(setup.mac.asked.isEmpty && setup.claude.shells == 1 && setup.claude.isMissing && !store.hasRead && store.problem == nil)
        setup.claude.inShell = Self.nvm
        await setup.readAgain()
        #expect(setup.claude.isMissing)
        store.refresh()
        await until { store.hasRead }
        #expect(setup.claude.shells == 2 && setup.mac.asked == [Self.nvm])
    }

    /// The person may have installed it while the window was closed.
    @Test func aWindowThatOpensAgainAsksTheShell() async throws {
        let setup = SessionSetup(.success([try made(1)]), claude: FakeClaude(nil))
        let store = await setup.openStore()
        #expect(setup.claude.isMissing)
        store.closed()
        await until { setup.pauses.lengths.isEmpty }
        setup.claude.inShell = Self.nvm
        store.opened()
        await until { store.hasRead }
        #expect(store.sessions.count == 1 && setup.claude.shells == 2)
    }

    /// Nobody has to click anything after it.
    @Test func anInstallIsSeenByItself() async throws {
        let setup = SessionSetup(.success([try made(1)]), claude: FakeClaude(nil))
        let store = await setup.openStore()
        setup.claude.inFolders = "/opt/homebrew/bin/claude"
        await setup.readAgain()
        #expect(store.sessions.count == 1 && setup.mac.asked == ["/opt/homebrew/bin/claude"] && setup.claude.shells == 1)
    }

    /// As after an update, or another way to install it.
    @Test(arguments: [true, false])
    func whenClaudeMovedItLooksAgain(isInFolders: Bool) async throws {
        let setup = SessionSetup(.failure(.noCommand), .success([try made(1)]), claude: FakeClaude("/old/claude"))
        let store = setup.makeStore()
        await setup.claude.check()
        (setup.claude.inFolders, setup.claude.inShell) = isInFolders ? ("/new/claude", nil) : (nil, "/new/claude")
        await store.look()
        #expect(setup.mac.asked == ["/old/claude", "/new/claude"] && store.sessions.count == 1 && store.problem == nil)
        #expect(setup.claude.shells == (isInFolders ? 0 : 1))
    }

    /// npm and Homebrew take the old one away before the new one is there.
    @Test func duringAnUpdateTheListStays() async throws {
        let setup = SessionSetup(.success([try made(1)]), .failure(.noCommand))
        let store = await setup.openStore()
        setup.claude.inFolders = nil
        for _ in 1...9 {
            setup.clock.now += 3
            await setup.readAgain()
        }
        #expect(store.sessions.count == 1 && store.problem == nil && !setup.claude.isMissing && setup.claude.shells == 0)
        setup.claude.inFolders = "/Users/me/.local/bin/claude"
        setup.mac.answers = [.success([try made(1), try made(2)])]
        await setup.readAgain()
        #expect(store.sessions.count == 2)
    }

    /// Half a minute after the last answer, it is no update anymore. A slow one can still bring it back.
    @Test func whenClaudeIsGoneItSaysSo() async throws {
        let setup = SessionSetup(.success([try made(1)]), .failure(.noCommand))
        let store = await setup.openStore()
        setup.claude.inFolders = nil
        setup.clock.now += 30
        await setup.readAgain()
        #expect(setup.claude.isMissing && store.problem == nil)
        for _ in 1...3 { await setup.readAgain() }
        #expect(setup.claude.shells == 1 && setup.mac.asked.count == 2)
        setup.claude.inFolders = "/Users/me/.local/bin/claude"
        setup.mac.answers = [.success([try made(1), try made(2)])]
        await setup.readAgain()
        #expect(!setup.claude.isMissing && store.sessions.count == 2)
    }

    /// Another window found it hours ago.
    @Test func withoutAListItSaysAtOnceThatClaudeIsGone() async {
        let setup = SessionSetup(.failure(.noCommand)), store = setup.makeStore()
        await setup.claude.check()
        setup.claude.inFolders = nil
        await store.look()
        #expect(setup.claude.isMissing && setup.claude.shells == 1)
    }

    // MARK: The steps

    /// What a row says with the steps turned on, and with these notes.
    private func words(_ fields: String, _ notes: Steps?) async throws -> String {
        let session = try session(#""pid":1,"sessionId":"made-up-1",\#(fields)"#), setup = SessionSetup(.success([session])), store = setup.makeStore()
        (setup.steps.state.isOn, setup.steps.state.notes) = (true, notes.map { ["made-up-1": $0] } ?? [:])
        await store.look()
        #expect(store.steps.state == .on)
        return store.words(of: session)
    }

    @Test func theWordsOfARow() async throws {
        let (edit, test) = (#""event":"PreToolUse","tool":"Edit","file":"theme.css""#, #""event":"PermissionRequest","tool":"Bash","text":"Run the tests""#)
        #expect(try await words(#""status":"busy""#, noted(edit)) == "Editing theme.css")
        #expect(try await words(#""status":"busy""#, nil) == "Working")
        #expect(try await words(#""status":"waiting","waitingFor":"permission prompt""#, noted(edit, test)) == "Needs your OK: Run the tests")
        #expect(try await words(#""status":"waiting","waitingFor":"permission prompt""#, noted(edit)) == "Needs your OK")
        // The question of Claude isn't about that step, and an old step isn't what an idle session does.
        #expect(try await words(#""status":"waiting","waitingFor":"input needed""#, noted(edit, test)) == "Has a question for you")
        #expect(try await words(#""status":"idle""#, noted(edit)) == "Idle")
    }

    /// Each question about the plugin is one more command, also one that gets no answer.
    @Test(arguments: [nil, SessionError.failed("")])
    func itAsksAboutThePluginOnceAMinute(error: SessionError?) async throws {
        let setup = SessionSetup(.success([try made(1)]))
        setup.steps.state.checkError = error
        let store = await setup.openStore()
        for _ in 1...5 {
            setup.clock.now += 11
            await setup.readAgain()
        }
        #expect(setup.steps.state.checks == 1 && setup.steps.state.tidied.count == 6)
        // The person can turn it off in `/plugin`, and then the last step would stay on the dashboard.
        setup.clock.now += 5
        await setup.readAgain()
        #expect(setup.steps.state.checks == 2)
        store.cameToFront()
        await until { setup.steps.state.checks == 3 }
        await setup.readAgain()
        #expect(setup.steps.state.checks == 3)
        store.closed()
    }

    @Test func aYesTurnsTheStepsOnAndOff() async throws {
        let setup = SessionSetup(.success([try made(1)])), store = setup.makeStore()
        await store.look()
        await store.accept(.on)
        #expect(store.steps.state == .on && setup.steps.state.changes == ["on"])
        await store.accept(.off)
        #expect(store.steps.state == .off && setup.steps.state.changes == ["on", "off"])
    }

    /// Otherwise Tug would delete the notes of all sessions.
    @Test func afterAFailureItReadsNoNotes() async throws {
        let setup = SessionSetup(.success([try made(1)]), .failure(.failed(""))), store = setup.makeStore()
        await store.look()
        setup.clock.now += 5
        await store.look()
        #expect(store.problem != nil && setup.steps.state.tidied.count == 1)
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
