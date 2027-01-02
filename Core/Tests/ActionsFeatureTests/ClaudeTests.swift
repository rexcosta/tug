import Foundation
import GHWrapper
import Testing
import Shared
import TestSupport
@testable import ActionsFeature

private func output(_ text: String) -> @Sendable () throws -> CommandResult {
    { CommandResult(exitCode: 0, stdout: Data(text.utf8)) }
}

@Suite struct ClaudeLocatorTests {
    private func locator(
        path: String = "/usr/bin:/bin", installed: Set<String> = [], shell: String? = "/bin/zsh", runner: StubRunner = StubRunner()
    ) -> ClaudeLocator {
        ClaudeLocator(runner: runner, path: path, home: "/Users/alice", shell: shell, isExecutable: { installed.contains($0) })
    }

    @Test func thePathWinsOverTheUsualFolders() async {
        let installed: Set = ["/custom/bin/claude", "/Users/alice/.local/bin/claude"]
        #expect(await locator(path: "/usr/bin:/custom/bin", installed: installed).find() == "/custom/bin/claude")
    }

    @Test(arguments: [
        "/Users/alice/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "/Users/alice/.claude/local/claude",
        "/Users/alice/.npm-global/bin/claude", "/Users/alice/.volta/bin/claude", "/Users/alice/bin/claude",
    ])
    func anAppWithoutTheShellPathStillFindsClaude(installed: String) async {
        let runner = StubRunner()
        #expect(await locator(installed: [installed], runner: runner).find() == installed)
        #expect(runner.calls.isEmpty)
    }

    @Test func theShellFindsWhatOnlyItsSetupKnows() async throws {
        let nvm = "/Users/alice/.nvm/versions/node/v22.12.0/bin/claude"
        let runner = StubRunner()
        runner.answer = output("Last login: Tue Dec  8 09:00:00\n\u{1B}[1mWelcome\u{1B}[0m\n\nTUG_CLAUDE=\(nvm)\n")
        #expect(await locator(installed: [nvm], runner: runner).find() == nvm)
        let call = try #require(runner.calls.first)
        #expect(call.executable == "/bin/zsh")
        #expect(Array(call.arguments.prefix(3)) == ["-l", "-i", "-c"])
        #expect(call.timeout == 5)
    }

    @Test(arguments: [
        "TUG_CLAUDE=\n", "TUG_CLAUDE=claude: aliased to ~/.claude/local/claude\n", "nothing\n",
        "TUG_CLAUDE=/Users/alice/old/claude\n",
    ])
    func anAnswerThatIsNotAPathThatRunsIsNothing(answer: String) async {
        let runner = StubRunner()
        runner.answer = output(answer)
        #expect(await locator(runner: runner).find() == nil)
    }

    @Test func aShellThatTakesTooLongIsNothing() async {
        let runner = StubRunner()
        runner.answer = { throw CommandError.timedOut }
        #expect(await locator(runner: runner).find() == nil)
    }

    @Test func withoutALoginShellNothingIsAsked() async {
        let runner = StubRunner()
        #expect(await locator(shell: nil, runner: runner).find() == nil)
        #expect(runner.calls.isEmpty)
    }
}

@MainActor @Suite struct ClaudeStatusTests {
    /// A Mac on which a test can install or remove `claude`.
    private final class Disk: @unchecked Sendable {
        var hasClaude = false
        /// Where it is then.
        var place = "/Users/alice/.local/bin/claude"
    }
    private let disk = Disk()
    private let runner = StubRunner()

    private func makeStatus() -> ClaudeStatus {
        ClaudeStatus(locator: ClaudeLocator(
            runner: runner, path: "", home: "/Users/alice", shell: "/bin/zsh",
            isExecutable: { [disk] in disk.hasClaude && $0 == disk.place }
        ))
    }

    @Test func claudeIsMissingOnlyOnceACheckFoundNothing() async {
        let status = makeStatus()
        #expect(!status.isMissing)
        await status.check()
        #expect(status.isMissing)
        #expect(status.path == nil)
    }

    @Test func aFoundClaudeIsLookedForAgainOnlyByACheck() async {
        disk.hasClaude = true
        let status = makeStatus()
        await status.checkIfMissing()
        #expect(status.path == "/Users/alice/.local/bin/claude")

        disk.hasClaude = false
        await status.checkIfMissing()
        #expect(status.path == "/Users/alice/.local/bin/claude")
        await status.check()
        #expect(status.isMissing)
    }

    @Test func anInstallIsSeenOnTheNextCheck() async {
        let status = makeStatus()
        await status.check()
        disk.hasClaude = true
        await status.checkIfMissing()
        #expect(!status.isMissing)
    }

    /// A window does this every few seconds, and a login shell can take seconds to start.
    @Test func aLookInTheFoldersStartsNoShell() async {
        let status = makeStatus()
        await status.check()
        #expect(!status.checkFolders() && status.isMissing)
        disk.hasClaude = true
        #expect(status.checkFolders() && status.path == "/Users/alice/.local/bin/claude")
        // While an update takes it away, nobody knows where the new one will be.
        disk.hasClaude = false
        #expect(!status.checkFolders() && status.path == "/Users/alice/.local/bin/claude")
        #expect(runner.calls.count == 1)
    }

    /// Only the login shell knows the folder of nvm, and after an update `claude` is there again.
    @Test func itLooksWhereItWasToo() async {
        disk.place = "/Users/alice/.nvm/versions/node/v22.12.0/bin/claude"
        disk.hasClaude = true
        runner.answer = output("TUG_CLAUDE=\(disk.place)\n")
        let status = makeStatus()
        await status.check()
        disk.hasClaude = false
        await status.check()
        #expect(status.isMissing && !status.checkFolders())
        disk.hasClaude = true
        #expect(status.checkFolders() && status.path == disk.place && runner.calls.count == 2)
    }
}
