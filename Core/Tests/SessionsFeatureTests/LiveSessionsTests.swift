import Foundation
import GHWrapper
import Testing
import TestSupport
@testable import SessionsFeature

private let terminalApp = URL(filePath: "/System/Applications/Utilities/Terminal.app")
private let claude = "/Users/me/.local/bin/claude"

/// Which commands Tug runs, and what it makes of their answers.
@Suite struct LiveSessionsTests {
    /// What Tug brought to the front.
    private final class Front: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        var opened: [URL] { lock.withLock { urls } }
        func open(_ url: URL) { lock.withLock { urls.append(url) } }
    }

    private let runner = StubRunner(), front = Front()

    /// Every process of this Mac runs in the same tab of Terminal. `hasClaude`: whether `claude` is still there when someone looks.
    private func makeMac(hasClaude: Bool = true) -> LiveSessions {
        let facts = ProcessFacts(
            parent: { _ in 600 }, tty: { _ in "/dev/ttys004" },
            app: { $0 == 600 ? HostApp(id: "com.apple.Terminal", url: terminalApp) : nil }
        )
        let command = ClaudeCommand(runner: runner, path: "/usr/bin:/bin", isExecutable: { $0 == claude && hasClaude })
        return LiveSessions(command: command, home: home, facts: facts, open: { [front] in front.open($0) })
    }

    // MARK: The list

    /// A `claude` from npm looks for `node`, which is next to it or in the folder of another installer. An app from the Finder has neither in its PATH.
    @Test func itAsksClaudeCode() async throws {
        runner.answer = { CommandResult(exitCode: 0, stdout: answer(entry(#""pid":900,"name":"Fix the login screen","status":"busy""#))) }
        let found = try await makeMac().sessions(claude: claude)
        #expect(found.map(\.title) == ["Fix the login screen"])
        #expect(found.first?.place == SessionPlace(app: "Terminal", url: terminalApp, tab: "/dev/ttys004"))
        let call = try #require(runner.calls.first)
        #expect(runner.calls.count == 1 && call.executable == "/usr/bin/env" && call.timeout == 10)
        #expect(call.arguments == ["PATH=/Users/me/.local/bin:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", claude, "agents", "--json", "--all"])
    }

    /// Another program of Claude Code runs it, and not the tab.
    @Test func aBackgroundSessionHasNoPlace() async throws {
        runner.answer = { CommandResult(exitCode: 0, stdout: answer(entry(#""pid":900"#, kind: "background"))) }
        #expect(try await makeMac().sessions(claude: claude).map(\.place) == [nil])
    }

    @Test(arguments: [
        (1, "error: unknown option '--json'\nmore\n", "error: unknown option '--json'"),
        (1, "", ""),
        // It is there, and something that it needs isn't. `env` ends with the same number when `claude` itself is gone.
        (127, "env: node: No such file or directory\n", "env: node: No such file or directory"),
    ])
    func whenTheCommandFails(code: Int32, words: String, shown: String) async {
        runner.answer = { CommandResult(exitCode: code, stderr: words) }
        await #expect(throws: SessionError.failed(shown)) { try await makeMac().sessions(claude: claude) }
    }

    /// An update can take it away, also while it runs.
    @Test(arguments: [127, 1])
    func aClaudeThatIsGoneIsNoFailure(code: Int32) async {
        runner.answer = { CommandResult(exitCode: code, stderr: "env: /Users/me/.local/bin/claude: No such file or directory\n") }
        await #expect(throws: SessionError.noCommand) { try await makeMac(hasClaude: false).sessions(claude: claude) }
    }

    @Test func aCommandThatTakesTooLongIsAFailure() async {
        runner.answer = { throw CommandError.timedOut }
        await #expect(throws: SessionError.failed("")) { try await makeMac().sessions(claude: claude) }
    }

    // MARK: Showing one

    private func tab(_ device: String? = "/dev/ttys004") -> SessionPlace { SessionPlace(app: "Terminal", url: terminalApp, tab: device) }

    /// The device never gets into the script itself.
    @Test func itAsksTerminalForTheTab() async throws {
        runner.answer = { CommandResult(exitCode: 0, stdout: Data("shown\n".utf8)) }
        #expect(await makeMac().show(tab()) == .shown && front.opened.isEmpty)
        let call = try #require(runner.calls.first)
        // The question of macOS waits for the person.
        #expect(call.executable == "/usr/bin/osascript" && call.timeout == 120)
        #expect(call.arguments.count == 3 && call.arguments.first == "-e" && call.arguments.last == "/dev/ttys004")
        #expect(!call.arguments[1].contains("ttys"))
    }

    @Test(arguments: [
        (0, "missing\n", "", ShowAnswer.gone),
        (1, "", "6:56: execution error: Not authorized to send Apple events to Terminal. (-1743)\n", .notAllowed),
        // Nobody answered macOS.
        (1, "", "6:56: execution error: Terminal got an error: AppleEvent timed out. (-1712)\n", .gone),
    ])
    func withoutTheTabTerminalStillComesToTheFront(code: Int32, output: String, words: String, expected: ShowAnswer) async {
        runner.answer = { CommandResult(exitCode: code, stdout: Data(output.utf8), stderr: words) }
        #expect(await makeMac().show(tab()) == expected && front.opened == [terminalApp])
    }

    @Test func aScriptThatTakesTooLongIsOver() async {
        runner.answer = { throw CommandError.timedOut }
        #expect(await makeMac().show(tab()) == .gone && front.opened == [terminalApp])
    }

    @Test func withoutATabItOpensTheApp() async {
        #expect(await makeMac().show(tab(nil)) == .shown && front.opened == [terminalApp] && runner.calls.isEmpty)
    }
}
