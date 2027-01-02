import Foundation
import GHWrapper
import Testing
import TestSupport
@testable import SessionsFeature

private let claudePath = ProcessInfo.processInfo.environment["LIVE_SESSIONS"]

/// With the Claude Code of this Mac. To run them, give the path of the command:
/// `LIVE_SESSIONS=$(which claude) swift test --filter LiveSessionTests`
@Suite(.enabled(if: claudePath != nil)) struct LiveSessionTests {
    /// Reads the open sessions, and prints only numbers.
    @Test func itFindsTheTabs() async throws {
        let found = try await LiveSessions().sessions(claude: try #require(claudePath))
        let groups = ClaudeSession.Group.allCases.map { group in "\(group.title): \(found.count { $0.group == group })" }.joined(separator: ", ")
        print("\(found.count) sessions, \(found.count { $0.place != nil }) of them in an app, and \(found.count { $0.place?.tab != nil }) in a tab of Terminal. \(groups)")
        #expect(found.allSatisfy { !$0.title.isEmpty && !$0.project.isEmpty && $0.startedAt != nil })
        #expect(found.allSatisfy { $0.place?.tab?.hasPrefix("/dev/ttys") != false })
    }

    /// The commands of this Mac, with settings that are only for the test. Those of the person stay as they are.
    private struct Apart: CommandRunner {
        let settings: URL

        func run(
            _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
        ) async throws -> CommandResult {
            try await ProcessRunner().run(executable, ["CLAUDE_CONFIG_DIR=\(settings.path)"] + arguments, timeout: timeout, onErrorLine: onErrorLine)
        }
    }

    @Test func thePluginGoesInAndOut() async throws {
        let claude = try #require(claudePath), folder = try temporaryFolder(), own = folder.appending(path: "Claude Code", directoryHint: .isDirectory)
        let command = ClaudeCommand(
            runner: Apart(settings: folder.appending(path: "settings")), path: ClaudeCommand.live.path, isExecutable: ClaudeCommand.live.isExecutable
        )
        let plugin = StepsPlugin(folder: own, command: command, now: { Date() })
        func settings() throws -> String { try String(contentsOf: folder.appending(path: "settings/settings.json"), encoding: .utf8) }

        try await plugin.turnOn(claude: claude)
        #expect(try await plugin.isOn(claude: claude))
        #expect(try settings().contains("tug-steps@tug-mac-app"))
        for part in ["Plugin", "Plugin/tug-steps"] {
            _ = try await command.output(of: claude, ["plugin", "validate", own.appending(path: part).path], atMost: 60)
        }
        // As the person can in `/plugin`.
        _ = try await command.output(of: claude, ["plugin", "disable", "tug-steps@tug-mac-app"], atMost: 60)
        #expect(try await !plugin.isOn(claude: claude))
        try await plugin.turnOn(claude: claude)
        #expect(try await plugin.isOn(claude: claude))

        try await plugin.turnOff(claude: claude)
        #expect(try await !plugin.isOn(claude: claude))
        #expect(try !settings().contains("tug"))
        // Once more, as when the person took it out first.
        try await plugin.turnOff(claude: claude)
        // Without an answer, Tug can't know whether Claude Code has it, and asks again.
        await #expect(throws: SessionError.self) { try await plugin.turnOn(claude: "/usr/bin/false") }
        #expect(try await !plugin.isOn(claude: claude))
        await plugin.tidyUp(open: [])
        #expect(!FileManager.default.fileExists(atPath: own.path))
    }
}
