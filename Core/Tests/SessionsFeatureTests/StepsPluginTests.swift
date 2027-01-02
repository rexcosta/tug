import Foundation
import GHWrapper
import Testing
import TestSupport
@testable import SessionsFeature

private let claude = "/Users/me/.local/bin/claude"
private let own = "tug-steps@tug-mac-app"

/// What someone else made, with a name that fits a Mac app too.
private let others = ["pull-requests@tug": true]

/// A made-up Claude Code that knows the commands for plugins, and keeps in mind what it has.
private final class FakeCode: CommandRunner, @unchecked Sendable {
    struct State {
        /// The folders of the marketplaces, by their names. There is only one with each name.
        var marketplaces = ["tug": "/Users/me/Projects/made-up"]
        /// Whether they are on, by their IDs.
        var plugins = others
        /// Whether a new one is on.
        var turnsOn = true
        /// Instead of the list of the plugins. `OWN` stands for that of Tug.
        var list: String?
        /// The commands that fail, such as "install", and what they say.
        var refusal: (commands: Set<String>, words: String)?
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
            if let (names, words) = inside.refusal, !names.isDisjoint(with: command) { return CommandResult(exitCode: 1, stderr: words) }
            let last = command.last ?? ""
            switch command.dropLast() {
            case ["plugin", "marketplace", "add"]:
                inside.marketplaces[name(in: last)] = last
            case ["plugin", "install"] where inside.marketplaces.keys.contains { last.hasSuffix("@\($0)") }:
                inside.plugins[last] = inside.turnsOn
            case ["plugin", "marketplace", "remove"] where inside.marketplaces[last] != nil:
                inside.marketplaces[last] = nil
                inside.plugins = inside.plugins.filter { !$0.key.hasSuffix("@\(last)") }
            case ["plugin", "list"]:
                let all = inside.plugins.map { #"{"id":"\#($0.key)","scope":"user","enabled":\#($0.value)}"# }
                let list = inside.list?.replacing("OWN", with: #"{"id":"\#(own)","enabled":true}"#)
                return CommandResult(exitCode: 0, stdout: Data((list ?? "[\(all.joined(separator: ","))]").utf8))
            default: return CommandResult(exitCode: 1, stderr: "✘ Not found\n")
            }
            return CommandResult(exitCode: 0)
        }
    }

    /// The one that the marketplace in this folder gives itself.
    private func name(in folder: String) -> String {
        let file = (try? Data(contentsOf: URL(filePath: folder).appending(path: ".claude-plugin/marketplace.json"))) ?? Data()
        return ((try? JSONSerialization.jsonObject(with: file)) as? [String: Any])?["name"] as? String ?? ""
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
        #expect(code.state.commands == [["plugin", "marketplace", "add", place.path], ["plugin", "install", own], ["plugin", "list", "--json"]])
        // Claude Code sends nothing about it to Anthropic.
        let variables = ["PATH=/Users/me/.local/bin:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1"]
        #expect(code.state.calls.allSatisfy { $0.executable == "/usr/bin/env" && $0.variables == variables })
        // The list of the sessions waits for the last one.
        #expect(code.state.calls.map(\.timeout) == [60, 60, 10])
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
        code.state.plugins[own] = false
        #expect(try await !plugin.isOn(claude: claude))
        // Or there.
        code.state.plugins[own] = true
        #expect(try await plugin.isOn(claude: claude))
        code.state.plugins[own] = false
        try await plugin.turnOn(claude: claude)
        #expect(try await plugin.isOn(claude: claude))
    }

    /// Claude Code has only one marketplace with each name, and deletes all plugins with it.
    @Test func itLeavesThePluginsOfOthersAlone() async throws {
        let before = code.state.marketplaces
        try await plugin.turnOn(claude: claude)
        #expect(code.state.marketplaces.count == 2 && code.state.marketplaces["tug"] == before["tug"])
        try await plugin.turnOff(claude: claude)
        #expect(code.state.marketplaces == before && code.state.plugins == others)
    }

    /// Some versions refuse a plugin with a field that they don't know, and an editor can have such a version.
    @Test func oldVersionsKnowAllFields() throws {
        let file = try #require(pluginFiles(in: folder, steps: steps)["tug-steps/.claude-plugin/plugin.json"])
        let fields = try #require(JSONSerialization.jsonObject(with: Data(file.utf8)) as? [String: Any])
        #expect(Set(fields.keys) == ["name", "version", "description", "author"])
    }

    /// Such as by a rule of a company.
    @Test(arguments: ["add", "install", "list"])
    func whenClaudeCodeRefusesNothingStays(command: String) async throws {
        code.state.refusal = ([command], "✘ Not allowed here\nmore\n")
        await #expect(throws: SessionError.failed("Not allowed here")) { try await plugin.turnOn(claude: claude) }
        #expect(code.state.plugins == others && code.state.marketplaces.count == 1)
        await expectOff()
    }

    /// Such as in an update, when `claude` is gone for a moment. Tug can't take the plugin out again then, and must not forget it.
    @Test func aPluginThatClaudeCodeStillHasIsNotForgotten() async throws {
        code.state.refusal = (["list", "remove"], "✘ Not now\n")
        await #expect(throws: SessionError.failed("Not now")) { try await plugin.turnOn(claude: claude) }
        await plugin.tidyUp(open: [])
        code.state.refusal = nil
        #expect(try await plugin.isOn(claude: claude))
        #expect(exists(folder.appending(path: "Plugin/tug-steps/note-step.sh")))
    }

    /// Such as from a later version. Else Tug would delete the files of a plugin that Claude Code still has.
    @Test(arguments: ["", "Hello", "{}", "[7]", #"[{"name":"tug-steps"}]"#, #"[{"id":"made-up@other","enabled":true},{"id":7}]"#])
    func anAnswerThatTugCannotReadIsNoNo(list: String) async throws {
        try await plugin.turnOn(claude: claude)
        code.state.list = list
        await #expect(throws: SessionError.failed("")) { try await plugin.isOn(claude: claude) }
        #expect(exists(steps))
        code.state.list = "[7,OWN]"
        #expect(try await plugin.isOn(claude: claude))
    }

    /// Then the sessions that are open still run the script, and it has to stop too.
    @Test func whatThePersonTakesOutInClaudeCodeIsOver() async throws {
        try await plugin.turnOn(claude: claude)
        code.state.plugins = others
        #expect(try await !plugin.isOn(claude: claude))
        await expectOff()
        await plugin.tidyUp(open: [])
        #expect(!exists(folder))
    }

    /// Without the folder for the notes, the script notes nothing, and Tug doesn't ask Claude Code.
    private func expectOff() async {
        let asked = code.state.commands.count
        #expect(!exists(steps) && exists(support.appending(path: "other.txt")))
        #expect(await (try? plugin.isOn(claude: claude)) == false && code.state.commands.count == asked)
    }

    @Test func aPluginThatIsNotThereAfterwardsIsNotOn() async throws {
        code.state.turnsOn = false
        await #expect(throws: SessionError.failed("")) { try await plugin.turnOn(claude: claude) }
        #expect(code.state.plugins == others)
        await expectOff()
    }

    @Test func turningOff() async throws {
        try await plugin.turnOn(claude: claude)
        try note("{}", for: "made-up-1")
        code.state.commands = []
        try await plugin.turnOff(claude: claude)
        #expect(code.state.commands == [["plugin", "marketplace", "remove", "tug-mac-app"]] && code.state.plugins == others)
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
        (code.state.marketplaces, code.state.plugins) = ([:], others)
        try await plugin.turnOff(claude: claude)
        await expectOff()
    }

    @Test func whenTurningOffFailsItStaysOn() async throws {
        try await plugin.turnOn(claude: claude)
        try note(line, for: "made-up-1")
        code.state.refusal = (["remove"], "✘ Not allowed here\n")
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
