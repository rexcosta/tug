import Shared
import SwiftUI
import Testing
import TestSupport
@testable import SessionsFeature

private let terminal = SessionPlace(app: "Terminal", url: URL(filePath: "/System/Applications/Utilities/Terminal.app"), tab: "/dev/ttys004")
private let editor = SessionPlace(app: "Made-up Editor", url: URL(filePath: "/Applications/Made-up Editor.app"), tab: nil)

/// One that waits, in `place`.
private func login(_ place: SessionPlace? = terminal) throws -> ClaudeSession {
    var login = try session(#""pid":1,"name":"Fix the login screen","status":"waiting","waitingFor":"permission prompt""#)
    login.place = place
    return login
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct SessionsWindowTests {
    private func draw(_ store: SessionStore) -> NSWindow {
        TestSupport.draw(SessionsWindow(sessions: store), size: NSSize(width: 1040, height: 720), isSeen: true)
    }

    /// Whether the window shows this text, once SwiftUI has drawn again.
    private func shows(_ text: String, in window: NSWindow) async -> Bool {
        await until { spoken(in: window).contains { $0.contains(text) } }
        return spoken(in: window).contains { $0.contains(text) }
    }

    /// Opens a window in which one session is selected.
    private func open(_ sessions: ClaudeSession...) async -> (setup: SessionSetup, store: SessionStore, window: NSWindow) {
        let setup = SessionSetup(.success(sessions)), store = setup.makeStore(), window = draw(store)
        await until { store.selected != nil }
        window.layoutIfNeeded()
        return (setup, store, window)
    }

    // MARK: The list

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        let (_, store, window) = await open(
            try login(), try session(#""pid":2,"name":"Add dark mode","status":"busy""#, folder: "/Users/me/Projects/website"),
            try session(#""pid":3,"name":"Try the new parser","status":"idle""#, folder: "/Users/me/Projects/parser")
        )
        for text in [
            "Needs You", "Working", "Idle", "Fix the login screen", "app-ios · Needs your OK", "Add dark mode", "website · Working", "Try the new parser",
            "parser · Idle",
        ] { #expect(await shows(text, in: window), "\(text)") }
        // A group without a session.
        #expect(!spoken(in: window).contains { $0.contains("Failed") })
        store.closed()
    }

    /// The window of a test says that someone can see it, until the test says something else.
    @Test func itTellsTheStoreWhetherSomeoneCanSeeIt() throws {
        let store = SessionSetup().makeStore(), window = try #require(draw(store) as? SeenWindow)
        for isSeen in [true, false, true] {
            window.isSeen = isSeen
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
            #expect(store.isVisible == isSeen)
        }
        store.closed()
    }

    /// A worktree can have a long name. What the session is doing matters more, and two that do something else must not look the same.
    @Test func aLongProjectDoesNotHideTheWords() throws {
        func drawn(_ need: String) throws -> Data? {
            let folder = "/Users/me/Projects/\(String(repeating: "long-", count: 20))name"
            let session = try session(#""pid":1,"name":"Fix","status":"waiting","waitingFor":"\#(need)""#, folder: folder)
            return picture(of: TestSupport.draw(SessionLabel(session: session, words: session.words), size: NSSize(width: 240, height: 40)))
        }
        #expect(try drawn("permission prompt") == drawn("permission prompt"))
        #expect(try drawn("permission prompt") != drawn("input needed"))
    }

    @Test func theRightClickMenu() async throws {
        let (setup, store, window) = await open(try login(), try session(#""pid":2,"status":"busy""#))
        let menus = rowMenus(in: window)
        for menu in menus { menu.delegate?.menuNeedsUpdate?(menu) }
        #expect(menus.map { $0.items.map(\.title) } == [["Show in Terminal", "Show Folder in Finder"], ["Show Folder in Finder"]])
        #expect(menus.first?.choose("Show in Terminal") == true)
        await until { !setup.mac.shown.isEmpty }
        #expect(setup.mac.shown == [terminal])
        store.closed()
    }

    // MARK: The right side

    @Test func theButtonLeadsToTheTab() async throws {
        let (setup, store, window) = await open(try login())
        #expect(await shows("~/Projects/app-ios", in: window))
        #expect(press("Show in Terminal", in: window))
        await until { !setup.mac.shown.isEmpty }
        #expect(setup.mac.shown == [terminal])
        store.closed()
    }

    @Test func theButtonHasTheNameOfTheApp() async throws {
        let (setup, store, window) = await open(try login(editor))
        #expect(press("Show in Made-up Editor", in: window))
        await until { !setup.mac.shown.isEmpty }
        #expect(setup.mac.shown == [editor])
        store.closed()
    }

    @Test func withoutAnAppThereIsNoButton() async throws {
        let (_, store, window) = await open(try login(nil))
        #expect(await shows("~/Projects/app-ios", in: window))
        let texts = spoken(in: window)
        #expect(texts.contains("Show in Finder") && !texts.contains { $0.hasPrefix("Show in ") && $0 != "Show in Finder" })
        store.closed()
    }

    @Test func aBackgroundSessionSaysHowToSeeIt() async throws {
        let (_, store, window) = await open(try session(#""id":"7c5dcf5d","state":"blocked","name":"Update the packages""#))
        for text in ["This is a background session. To see it, run this in Terminal:", "claude attach 7c5dcf5d", "Waits for you"] {
            #expect(await shows(text, in: window), "\(text)")
        }
        store.closed()
    }

    @Test func whenMacOSRefusesItSaysWhereToAllowIt() async throws {
        let (setup, store, window) = await open(try login())
        setup.mac.showAnswer = .notAllowed
        #expect(press("Show in Terminal", in: window))
        for text in ["macOS doesn’t let Tug control Terminal", "Open System Settings"] { #expect(await shows(text, in: window), "\(text)") }
        store.closed()
    }

    /// The list says the last one, and the right side all of them.
    @Test func withTheStepsItSaysWhatClaudeDoes() async throws {
        let setup = SessionSetup(.success([try session(#""pid":1,"sessionId":"made-up-1","status":"busy""#, folder: "/Users/me/Projects/website")]))
        setup.steps.state.isOn = true
        setup.steps.state.notes = ["made-up-1": noted(#""event":"UserPromptSubmit""#, #""event":"PreToolUse","tool":"Edit","file":"theme.css""#)]
        let store = setup.makeStore(), window = draw(store)
        for text in ["website · Editing theme.css", "Steps", "Thinking"] { #expect(await shows(text, in: window), "\(text)") }
        // Next to the dot, and in the steps.
        #expect(spoken(in: window).count { $0 == "Editing theme.css" } == 2)
        store.closed()
    }

    /// Each change of Claude Code is the person's own decision.
    @Test func itAsksBeforeItTurnsTheStepsOnOrOff() async throws {
        let (setup, store, window) = await open(try session(#""pid":1,"status":"busy""#))
        moveAway(window)
        /// Clicks the button in the window, and then one in the question.
        func click(_ button: String, then answer: String, of question: String) async throws {
            #expect(await shows(button, in: window) && press(button, in: window))
            await until { window.attachedSheet != nil }
            let sheet = try #require(window.attachedSheet), changes = setup.steps.state.changes
            #expect(spoken(in: sheet).contains(question) && setup.steps.state.changes == changes)
            // The button of a question does its work, and says that it didn't.
            _ = press(answer, in: sheet)
            await until { window.attachedSheet == nil && store.steps.question == nil }
        }
        try await click("Turn On…", then: "Cancel", of: "Turn on the steps?")
        #expect(store.steps.state == .off && setup.steps.state.changes.isEmpty)
        try await click("Turn On…", then: "Turn On", of: "Turn on the steps?")
        await until { store.steps.state == .on }
        try await click("Turn Off…", then: "Turn Off", of: "Turn off the steps?")
        await until { store.steps.state == .off }
        #expect(setup.steps.state.changes == ["on", "off"])
        store.closed()
    }

    // MARK: In place of the list

    @Test func withoutClaudeItSaysHowToInstallIt() async throws {
        let setup = SessionSetup(.success([try login()]), claude: FakeClaude(nil)), store = setup.makeStore(), window = draw(store)
        #expect(await shows("This window shows the sessions of Claude Code, which isn’t on this Mac yet.", in: window))
        setup.claude.inFolders = "/Users/me/.local/bin/claude"
        // Not Copy: that would change the clipboard of whoever runs the tests.
        #expect(press("Check Again", in: window))
        await until { setup.pauses.lengths.contains(SessionStore.pause) && setup.claude.path != nil }
        setup.pauses.end(SessionStore.pause)
        #expect(await shows("Fix the login screen", in: window))
        // The change of the screen is no new window.
        await until { store.selected != nil }
        #expect(store.selected != nil && store.isVisible)
        store.closed()
    }

    @Test func withoutASessionItSaysSo() async {
        let setup = SessionSetup(.success([])), store = setup.makeStore(), window = draw(store)
        #expect(await shows("No Claude Code session is open", in: window))
        store.closed()
    }

    @Test func aFailureHasTryAgain() async throws {
        let setup = SessionSetup(.failure(.failed("error: x")), .success([try login()])), store = setup.makeStore(), window = draw(store)
        #expect(await shows("Claude Code couldn’t list its sessions.", in: window))
        #expect(press("Try Again", in: window))
        #expect(await shows("Fix the login screen", in: window))
        #expect(store.selected != nil && store.isVisible)
        store.closed()
    }

    @Test func aFailureAfterAGoodReadingKeepsTheList() async throws {
        let setup = SessionSetup(.success([try login()]), .failure(.failed("error: x"))), store = setup.makeStore(), window = draw(store)
        await setup.pause()
        await setup.readAgain()
        for text in ["Refresh failed", "Fix the login screen"] { #expect(await shows(text, in: window), "\(text)") }
        #expect(helps(in: window).contains("\(SessionStore.failure)\n\nerror: x"))
        store.closed()
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(SessionsWindow.id == "sessions") }
}
