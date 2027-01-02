import Foundation
import Testing
import TestSupport
@testable import SessionsFeature

private let hasJQ = ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].contains { FileManager.default.isExecutableFile(atPath: $0) }

/// The hooks of the plugin, run as Claude Code runs them.
@Suite(.enabled(if: hasJQ)) struct NoteStepTests {
    /// The real one has a space in its name, and a home folder can have anything in it.
    private let folder: URL
    private let steps: URL
    /// By the event.
    private let hooks: [String: [String: Any]]

    init() throws {
        folder = try temporaryFolder().appending(path: #"It's "$HOME" here"#, directoryHint: .isDirectory)
        steps = folder.appending(path: "Steps", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: steps, withIntermediateDirectories: true)
        let plugin = folder.appending(path: "Plugin", directoryHint: .isDirectory), files = pluginFiles(in: plugin, steps: steps)
        for (name, text) in files { try write(text, to: plugin.appending(path: name)) }
        let all = try JSONSerialization.jsonObject(with: Data(try #require(files["tug-steps/hooks/hooks.json"]).utf8))
        hooks = try #require(all as? [String: [String: [[String: [[String: Any]]]]]])["hooks", default: [:]].compactMapValues { $0.first?["hooks"]?.first }
    }

    /// One event, as Claude Code writes it. `fields` comes after those that each event has.
    private func event(_ name: String, _ fields: String = "", session: String = "made-up-1") -> String {
        let always = #""session_id":"\#(session)","hook_event_name":"\#(name)","cwd":"/Users/me/Projects/app-ios""#
        return "{\(fields.isEmpty ? always : "\(always),\(fields)")}"
    }

    private func tool(_ name: String, _ input: String, _ more: String = "") -> String {
        event("PreToolUse", #""tool_name":"\#(name)","tool_input":{\#(input)}\#(more)"#)
    }

    /// Claude Code gives the line to a shell.
    private func start(_ input: String) throws -> (process: Process, output: Pipe) {
        let process = Process(), pipe = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", try #require(hooks["PreToolUse"]?["command"] as? String)]
        process.currentDirectoryURL = folder
        (process.standardInput, process.standardOutput, process.standardError) = (pipe, output, output)
        try process.run()
        // A script that ends before it reads must not end the tests.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? pipe.fileHandleForWriting.close()
        return (process, output)
    }

    /// What it printed, and how it ended.
    @discardableResult private func note(_ input: String) throws -> (code: Int32, output: String) {
        let (process, output) = try start(input)
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: printed, as: UTF8.self))
    }

    private func file(_ session: String = "made-up-1") -> URL { steps.appending(path: "\(session).jsonl") }
    private func noted(_ session: String = "made-up-1") -> String { (try? String(contentsOf: file(session), encoding: .utf8)) ?? "" }

    /// Claude Code waits only for the end, which deletes the notes.
    @Test func allHooksRunTheSameLine() {
        #expect(Set(hooks.keys) == ["UserPromptSubmit", "PreToolUse", "PermissionRequest", "SessionEnd"])
        #expect(Set(hooks.values.map { $0["command"] as? String }).count == 1)
        for (event, hook) in hooks {
            #expect(hook["type"] as? String == "command" && hook["timeout"] as? Int == 5 && hook["async"] as? Bool ?? false == (event != "SessionEnd"), "\(event)")
            // An old Claude Code, such as one in an editor, leaves out what it doesn't know. With the script in `args`, it would start a bare shell.
            #expect(Set(hook.keys).isSubset(of: ["type", "command", "timeout", "async"]), "\(event)")
        }
    }

    @Test func itNotesNothingPrivate() throws {
        try note(event("UserPromptSubmit", #""prompt":"my secret plan""#))
        try note(tool("Bash", #""command":"TOKEN=secret cd /tmp && /usr/bin/git log secret""#))
        try note(tool("Edit", #""file_path":"/Users/me/secret/Login View.swift","old_string":"secret","new_string":"secret""#))
        // What another tool calls a description can be all that it writes.
        try note(tool("mcp__github__search", #""query":"secret","description":"secret""#))
        try note(tool("WebFetch", #""url":"https://example.com/secret","prompt":"secret""#))
        try note(event("PermissionRequest", #""tool_name":"Bash","tool_input":{"command":"secret","description":"Run the tests"}"#))
        #expect(!noted().contains("secret"))
        #expect(noted().split(separator: "\n").count == 6)
        let all = Steps(noted(), isCut: false)
        #expect(all.latest.map(\.words) == ["Looking things up online", "Using github", "Editing Login View.swift", "Running git", "Thinking"])
        #expect(all.question == "Run the tests")
    }

    /// Without a description, only the name of the first program that says something.
    @Test(arguments: [
        ("A=1 B=secret npm test", "Running npm"), ("cd /tmp && ./build.sh --all", "Running build.sh"), ("cd /tmp\\nls | grep secret", "Running ls"),
        ("for f in *; do echo $f; done", "Running a command"), ("\\\"secret plan\\\" --all", "Running a command"), ("", "Running a command"),
    ])
    func theProgramOfACommand(command: String, words: String) throws {
        try note(tool("Bash", #""command":"\#(command)""#))
        #expect(Steps(noted(), isCut: false).current == words && !noted().contains("secret"))
    }

    /// Claude writes it, and Tug reads only the end of a file.
    @Test func aLongDescriptionIsCut() throws {
        try note(tool("Agent", #""description":"\#(String(repeating: "a", count: 5_000))""#))
        #expect(noted().contains("aaa") && noted().count < 300)
    }

    /// Claude Code shows what a hook prints, and a hook that fails can stop a step.
    @Test func itNeverFailsAndPrintsNothing() throws {
        let inputs = [
            event("UserPromptSubmit"), tool("Bash", #""command":"ls""#), event("PermissionRequest"), event("SessionEnd"), event("Stop"), "", "no json", "[]", "{}",
            event("PreToolUse", #""tool_name":7,"tool_input":"x""#), event("UserPromptSubmit", session: "../evil"), event("UserPromptSubmit", session: ""),
            // A shell would run parts of these.
            event("UserPromptSubmit", #""prompt":"`touch evil` $(touch evil) '; touch evil; '""#), "touch evil",
        ]
        for hasSteps in [true, false] {
            // After the steps were turned off, an open session still has the hooks.
            if !hasSteps { try FileManager.default.removeItem(at: steps) }
            for input in inputs {
                let (code, output) = try note(input)
                #expect(code == 0 && output.isEmpty, "\(input)")
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == (hasSteps ? ["Plugin", "Steps"] : ["Plugin"]))
        }
    }

    /// Claude Code has an `agent_type` also when the person started a session as an agent.
    @Test func onlyASubagentHasAnAgent() throws {
        try note(tool("Grep", "", #","agent_type":"Explore""#))
        try note(tool("Read", "", #","agent_type":"Explore","agent_id":"made-up""#))
        #expect(Steps(noted(), isCut: false).latest.map(\.agent) == ["Explore", nil])
    }

    @Test func onlyThePersonCanReadIt() throws {
        try note(event("UserPromptSubmit"))
        let facts = try FileManager.default.attributesOfItem(atPath: file().path)
        #expect((facts[.posixPermissions] as? NSNumber)?.int16Value == 0o600)
    }

    @Test func theEndDeletesTheFile() throws {
        try note(event("UserPromptSubmit"))
        try note(event("UserPromptSubmit", session: "made-up-2"))
        try note(event("SessionEnd", #""reason":"other""#))
        #expect(noted().isEmpty && !FileManager.default.fileExists(atPath: file().path) && !noted("made-up-2").isEmpty)
    }

    /// Claude Code starts one for each step, and several steps can start at the same moment.
    @Test func tenStepsAtOnceLoseNone() throws {
        let all = try (1...10).map { try start(tool("Read", #""file_path":"/Users/me/\#($0).md""#)) }
        for (process, _) in all { process.waitUntilExit() }
        #expect(Set(Steps(noted(), isCut: false).latest.map(\.words)) == Set((1...10).map { "Reading \($0).md" }))
    }
}
