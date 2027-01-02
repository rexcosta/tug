import Foundation
import GHWrapper
import Testing
import TestSupport
@testable import SessionsFeature

private let claude = "/Users/me/.local/bin/claude"

/// A made-up Claude Code that knows the commands for plugins, and keeps in mind what it has.
private final class FakeCode: CommandRunner, @unchecked Sendable {
    struct State {
        var hasMarketplace = false
        var hasPlugin = false
        /// The person can turn it off in `/plugin`, and then it is still there.
        var isEnabled = true
        /// The command that fails, such as "install", and what it says.
        var refusal: (command: String, words: String)?
        var commands: [[String]] = []
        /// What stands in front of `claude`, for each command.
        var calls: [(executable: String, variables: [String], timeout: TimeInterval)] = []
    }

    private let lock = NSLock()
    private var inside = State()
    var state: State {
        get { lock.withLock { inside } }
        set { lock.withLock { inside = newValue } }
    }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        lock.withLock {
            let variables = Array(arguments.prefix { $0 != claude }), command = Array(arguments.dropFirst(variables.count + 1))
            inside.calls.append((executable, variables, timeout))
            inside.commands.append(command)
            if let (name, words) = inside.refusal, command.contains(name) { return CommandResult(exitCode: 1, stderr: words) }
            switch command.prefix(3) {
            case ["plugin", "marketplace", "add"]: inside.hasMarketplace = true
            case ["plugin", "install", "tug-steps@tug"] where inside.hasMarketplace: inside.hasPlugin = true
            case ["plugin", "marketplace", "remove"] where inside.hasMarketplace: (inside.hasMarketplace, inside.hasPlugin) = (false, false)
            case ["plugin", "list", "--json"]:
                let own = inside.hasPlugin ? [#"{"id":"tug-steps@tug","scope":"user","enabled":\#(inside.isEnabled)}"#] : []
                let all = [#"{"id":"made-up@other","scope":"user","enabled":true}"#] + own
                return CommandResult(exitCode: 0, stdout: Data("[\(all.joined(separator: ","))]".utf8))
            default: return CommandResult(exitCode: 1, stderr: "✘ Not found\n")
            }
            return CommandResult(exitCode: 0)
        }
    }
}

/// The plugin on this Mac: its files, the commands of Claude Code, and the notes.
@Suite struct StepsPluginTests {
    private let code = FakeCode()
    /// Next to it is something that isn't Tug's.
    private let support: URL
    private var folder: URL { support.appending(path: "Claude Code", directoryHint: .isDirectory) }
    private var steps: URL { folder.appending(path: "Steps", directoryHint: .isDirectory) }
    private var plugin: StepsPlugin {
        let command = ClaudeCommand(runner: code, path: "/usr/bin:/bin", isExecutable: { $0 == claude })
        return StepsPlugin(folder: folder, command: command, now: { at("2027-01-02T12:00:00Z") })
    }

    init() throws {
        support = try temporaryFolder().appending(path: "Made up Support", directoryHint: .isDirectory)
        try write("keep", to: support.appending(path: "other.txt"))
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private func mode(_ url: URL) throws -> Int? { (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue }

    /// A file with notes that is `age` seconds old.
    private func note(_ text: String, for session: String, age: TimeInterval = 0) throws {
        let file = steps.appending(path: "\(session).jsonl")
        try write(text, to: file)
        try FileManager.default.setAttributes([.modificationDate: at("2027-01-02T12:00:00Z").addingTimeInterval(-age)], ofItemAtPath: file.path)
    }

    // MARK: On and off

    @Test func turningOn() async throws {
        try await plugin.turnOn(claude: claude)
        let place = folder.appending(path: "Plugin")
        #expect(code.state.commands == [["plugin", "marketplace", "add", place.path], ["plugin", "install", "tug-steps@tug"], ["plugin", "list", "--json"]])
        // Claude Code sends nothing about it to Anthropic.
        let variables = ["PATH=/Users/me/.local/bin:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1"]
        #expect(code.state.calls.allSatisfy { $0 == ("/usr/bin/env", variables, 60) })
        let files = pluginFiles(in: place, steps: steps)
        #expect(Set(files.keys) == [
            ".claude-plugin/marketplace.json", "tug-steps/.claude-plugin/plugin.json", "tug-steps/hooks/hooks.json", "tug-steps/note-step.sh",
        ])
        for (name, text) in files { #expect(try String(contentsOf: place.appending(path: name), encoding: .utf8) == text, "\(name)") }
        // Only the person can look into them.
        for url in [folder, place, steps] { #expect(try mode(url) == 0o700) }
        #expect(try await plugin.isOn(claude: claude))
    }

    /// Also after the person turned it off in `/plugin`.
    @Test func turningOnAgain() async throws {
        try await plugin.turnOn(claude: claude)
        code.state.isEnabled = false
        #expect(try await !plugin.isOn(claude: claude))
        code.state.isEnabled = true
        try await plugin.turnOn(claude: claude)
        #expect(try await plugin.isOn(claude: claude))
    }

    /// Such as by a rule of a company.
    @Test(arguments: ["add", "install", "list"])
    func whenClaudeCodeRefusesNothingStays(command: String) async throws {
        code.state.refusal = (command, "✘ Not allowed here\nmore\n")
        await #expect(throws: SessionError.failed("Not allowed here")) { try await plugin.turnOn(claude: claude) }
        #expect(!code.state.hasMarketplace && !code.state.hasPlugin)
        await expectOff()
    }

    /// Without the folder for the notes, the script notes nothing, and Tug doesn't ask Claude Code.
    private func expectOff() async {
        let asked = code.state.commands.count
        #expect(!exists(steps) && exists(support.appending(path: "other.txt")))
        #expect(await (try? plugin.isOn(claude: claude)) == false && code.state.commands.count == asked)
    }

    @Test func aPluginThatIsNotThereAfterwardsIsNotOn() async throws {
        code.state.isEnabled = false
        await #expect(throws: SessionError.failed("")) { try await plugin.turnOn(claude: claude) }
        #expect(!code.state.hasPlugin)
        await expectOff()
    }

    @Test func turningOff() async throws {
        try await plugin.turnOn(claude: claude)
        try note("{}", for: "made-up-1")
        code.state.commands = []
        try await plugin.turnOff(claude: claude)
        #expect(code.state.commands == [["plugin", "marketplace", "remove", "tug"]] && !code.state.hasPlugin)
        await expectOff()
    }

    /// A session that is open still runs the script, and would complain about each step without it.
    @Test func theScriptStaysWhileASessionIsOpen() async throws {
        let script = folder.appending(path: "Plugin/tug-steps/note-step.sh"), open = try session(#""pid":1"#)
        try await plugin.turnOn(claude: claude)
        await plugin.tidyUp(open: [])
        #expect(exists(script) && exists(steps))
        try await plugin.turnOff(claude: claude)
        await plugin.tidyUp(open: [open])
        #expect(exists(script))
        await plugin.tidyUp(open: [])
        #expect(!exists(folder) && exists(support.appending(path: "other.txt")))
    }

    /// The person took it out in `/plugin`, and then Claude Code can't find it.
    @Test func turningOffWhatIsGoneTidiesUp() async throws {
        try await plugin.turnOn(claude: claude)
        (code.state.hasMarketplace, code.state.hasPlugin) = (false, false)
        try await plugin.turnOff(claude: claude)
        await expectOff()
    }

    @Test func whenTurningOffFailsItStaysOn() async throws {
        try await plugin.turnOn(claude: claude)
        try note(line, for: "made-up-1")
        code.state.refusal = ("remove", "✘ Not allowed here\n")
        await #expect(throws: SessionError.failed("Not allowed here")) { try await plugin.turnOff(claude: claude) }
        #expect(try await plugin.isOn(claude: claude))
        #expect(await plugin.steps(of: ["made-up-1"]).count == 1)
    }

    /// Most people never turn the steps on.
    @Test func withoutTheFilesItAsksNobody() async throws {
        #expect(try await !plugin.isOn(claude: claude))
        #expect(code.state.commands.isEmpty && !exists(folder))
    }

    // MARK: A newer Tug

    @Test func itRenewsOnlyWhatIsDifferent() async throws {
        try await plugin.turnOn(claude: claude)
        let place = folder.appending(path: "Plugin"), script = place.appending(path: "tug-steps/note-step.sh"), long = Date(timeIntervalSince1970: 1_000)
        for name in pluginFiles(in: place, steps: steps).keys {
            try FileManager.default.setAttributes([.modificationDate: long], ofItemAtPath: place.appending(path: name).path)
        }
        try Data("an older one".utf8).write(to: script)
        await plugin.renew()
        #expect(try String(contentsOf: script, encoding: .utf8) == pluginFiles(in: place, steps: steps)["tug-steps/note-step.sh"])
        for name in pluginFiles(in: place, steps: steps).keys where !name.hasSuffix(".sh") {
            #expect(try FileManager.default.attributesOfItem(atPath: place.appending(path: name).path)[.modificationDate] as? Date == long, "\(name)")
        }
    }

    @Test func withoutTheFilesThereIsNothingToRenew() async {
        await plugin.renew()
        #expect(!exists(folder))
    }

    // MARK: The notes

    private let line = #"{"at":1798897581,"event":"PreToolUse","tool":"Read","file":"a.md"}"# + "\n"

    @Test func itReadsTheNotes() async throws {
        try note(line, for: "made-up-1")
        try note(line, for: "made-up-2")
        let found = await plugin.steps(of: ["made-up-1", "made-up-3"])
        #expect(Array(found.keys) == ["made-up-1"] && found["made-up-1"]?.current == "Reading a.md")
    }

    /// A session can go on for days.
    @Test func itReadsOnlyTheEndOfALongFile() async throws {
        let old = #"{"at":1798897581,"event":"PermissionRequest","tool":"Read","file":"old.md"}"# + "\n"
        try note(old + String(repeating: line, count: 15_000), for: "made-up-1")
        let found = try #require(await plugin.steps(of: ["made-up-1"])["made-up-1"])
        #expect(found.current == "Reading a.md" && found.question == nil && found.latest.count == 20)
    }

    /// The ID comes from another program, and becomes the name of a file.
    @Test func anIDIsNoPath() async throws {
        try write(line, to: folder.appending(path: "evil.jsonl"))
        try FileManager.default.createDirectory(at: steps, withIntermediateDirectories: true)
        #expect(await plugin.steps(of: ["../evil", "", "."]).isEmpty)
    }

    /// A session that crashed doesn't delete its own notes. A new one isn't in the list of Claude Code at once.
    @Test func itDeletesTheNotesOfSessionsThatAreOver() async throws {
        for (session, age) in [("open", 3_600.0), ("new", 59), ("over", 61)] { try note(line, for: session, age: age) }
        try write("x", to: steps.appending(path: "other.txt"))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: steps.appending(path: "other.txt").path)
        await plugin.tidyUp(open: [try session(#""pid":1,"sessionId":"open""#)])
        #expect(try FileManager.default.contentsOfDirectory(atPath: steps.path).sorted() == ["new.jsonl", "open.jsonl", "other.txt"])
    }
}
