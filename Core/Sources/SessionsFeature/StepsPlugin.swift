import Foundation
import GHWrapper

/// What the store for the steps asks of this Mac.
protocol StepsTools: Sendable {
    /// The plugin needs `jq`. It is a part of macOS 15 and later.
    var hasJQ: Bool { get }
    /// Whether Claude Code has the plugin, and the person didn't turn it off in `/plugin`.
    func isOn(claude: String) async throws(SessionError) -> Bool
    func turnOn(claude: String) async throws(SessionError)
    func turnOff(claude: String) async throws(SessionError)
    /// Writes the files of the plugin that are different in this Tug.
    func renew() async
    /// What the plugin noted about these sessions. Those without notes are left out.
    func steps(of sessions: Set<String>) async -> [String: Steps]
    /// Deletes what no open session needs: the notes of all others, and after the steps were turned off, the plugin itself.
    func tidyUp(open sessions: [ClaudeSession]) async
}

/// Claude Code gets its plugins from marketplaces, and the folder of this plugin is one. There can be only one with each name, and its plugins go with it.
/// So nobody else may pick the same name.
private let marketplace = "tug-mac-app"

/// The plugin in a folder of Tug, and the commands of Claude Code that turn it on and off. Claude Code reads the files where they are.
struct StepsPlugin: StepsTools {
    private static let id = "tug-steps@\(marketplace)"

    private let folder: URL
    private let command: ClaudeCommand
    private let now: @Sendable () -> Date

    /// `folder` is only for this.
    init(folder: URL, command: ClaudeCommand, now: @escaping @Sendable () -> Date) {
        self.folder = folder
        self.command = command
        self.now = now
    }

    /// This Mac. The folder is the same whatever data Tug uses, because Claude Code is the same too.
    init() {
        self.init(folder: .applicationSupportDirectory.appending(path: "Tug/Claude Code", directoryHint: .isDirectory), command: .live, now: { Date() })
    }

    private var plugin: URL { folder.appending(path: "Plugin", directoryHint: .isDirectory) }
    /// It is there as long as Claude Code can have the plugin. Without it, the script notes nothing.
    private var notes: URL { folder.appending(path: "Steps", directoryHint: .isDirectory) }
    private var hasNotes: Bool { FileManager.default.fileExists(atPath: notes.path) }

    /// In the same places as the script.
    var hasJQ: Bool { ["/usr/bin", "/opt/homebrew/bin", "/usr/local/bin"].contains { FileManager.default.isExecutableFile(atPath: "\($0)/jq") } }

    // MARK: On and off

    /// Most people never turn the steps on, and then Tug doesn't ask Claude Code.
    func isOn(claude: String) async throws(SessionError) -> Bool {
        guard hasNotes else { return false }
        if let isEnabled = try await isEnabled(claude: claude) { return isEnabled }
        // The person took it out in `/plugin`. The sessions that are open still run the script, and now it stops too.
        try? FileManager.default.removeItem(at: notes)
        return false
    }

    /// Nil when Claude Code doesn't have the plugin.
    private func isEnabled(claude: String) async throws(SessionError) -> Bool? {
        // The next list of the sessions waits for this answer.
        let answer = try await run(claude, ["list", "--json"], atMost: 10)
        let all = (try? JSONSerialization.jsonObject(with: answer)) as? [Any]
        let known = all?.compactMap { $0 as? [String: Any] }.filter { $0["id"] is String } ?? []
        if let own = known.first(where: { $0["id"] as? String == Self.id }) { return own["enabled"] as? Bool == true }
        // It can be among those that Tug can't read, such as in the answer of a later version.
        guard known.count == all?.count else { throw .failed("") }
        return nil
    }

    func turnOn(claude: String) async throws(SessionError) {
        do throws(SessionError) {
            try writeFiles()
            _ = try await run(claude, ["marketplace", "add", plugin.path])
            _ = try await run(claude, ["install", Self.id])
            guard try await isOn(claude: claude) else { throw .failed("") }
        } catch {
            // Nothing stays half done. When Claude Code doesn't answer, such as in an update, it can still have the plugin, and Tug asks again later.
            try? await turnOff(claude: claude)
            throw error
        }
    }

    /// The marketplace takes its plugin with it.
    func turnOff(claude: String) async throws(SessionError) {
        do throws(SessionError) {
            _ = try await run(claude, ["marketplace", "remove", marketplace])
        } catch {
            // The person can have taken it out in `/plugin`.
            guard try await isEnabled(claude: claude) == nil else { throw error }
        }
        // The rest goes later: see `tidyUp`.
        try? FileManager.default.removeItem(at: notes)
    }

    /// Claude Code would send a note about each of these commands to Anthropic, and the person didn't type them.
    private func run(_ claude: String, _ arguments: [String], atMost seconds: TimeInterval = 60) async throws(SessionError) -> Data {
        try await command.output(of: claude, ["plugin"] + arguments, with: ["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1"], atMost: seconds)
    }

    // MARK: The files

    private func writeFiles() throws(SessionError) {
        do {
            // Only the person can look into them.
            for url in [folder, plugin, notes] {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            }
            for (name, text) in pluginFiles(in: plugin, steps: notes) {
                let file = plugin.appending(path: name)
                guard (try? Data(contentsOf: file)) != Data(text.utf8) else { continue }
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                // In one step, because a session can use them at this moment.
                try Data(text.utf8).write(to: file, options: .atomic)
            }
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    func renew() async {
        if hasNotes { try? writeFiles() }
    }

    // MARK: The notes

    private func file(of session: String) -> URL? {
        // It becomes the name of a file.
        let isName = !session.isEmpty && session.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return isName ? notes.appending(path: "\(session).jsonl") : nil
    }

    func steps(of sessions: Set<String>) async -> [String: Steps] {
        var found: [String: Steps] = [:]
        for session in sessions {
            guard let file = file(of: session), let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            guard let size = try? handle.seekToEnd() else { continue }
            let start = size - min(size, UInt64(Steps.length))
            guard (try? handle.seek(toOffset: start)) != nil, let end = try? handle.readToEnd() else { continue }
            found[session] = Steps(String(decoding: end, as: UTF8.self), isCut: start > 0)
        }
        return found
    }

    func tidyUp(open: [ClaudeSession]) async {
        guard hasNotes else {
            // A session that was open when the steps were turned off still runs the script, and would complain about each step without it.
            if open.isEmpty { try? FileManager.default.removeItem(at: folder) }
            return
        }
        let sessions = Set(open.compactMap(\.sessionID))
        let files = try? FileManager.default.contentsOfDirectory(at: notes, includingPropertiesForKeys: [.contentModificationDateKey])
        for file in files ?? [] where file.pathExtension == "jsonl" && !sessions.contains(file.deletingPathExtension().lastPathComponent) {
            // A new session can have notes before Claude Code lists it.
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now().timeIntervalSince(date) > 60 else {
                continue
            }
            try? FileManager.default.removeItem(at: file)
        }
    }
}

// MARK: - What is in the plugin

/// The files of the plugin, with their places in its folder. `steps` is the folder for the notes.
func pluginFiles(in folder: URL, steps: URL) -> [String: String] {
    let script = "tug-steps/note-step.sh"
    // One line, and no list of `args`: Claude Code knows that only since 2.1.139. An older one, such as in an editor, would leave it out and start a shell
    // without a script. That runs what it reads, and this is the event with the prompt of the person.
    let command = "/bin/sh \(quoted(folder.appending(path: script))) \(quoted(steps))"
    // Claude Code waits only for the last one, which deletes the notes.
    let hooks = ["UserPromptSubmit": true, "PreToolUse": true, "PermissionRequest": true, "SessionEnd": false].mapValues { isAsync in
        var hook: [String: Any] = ["type": "command", "command": command, "timeout": 5]
        if isAsync { hook["async"] = true }
        return [["hooks": [hook]]]
    }
    let purpose = "Notes what Claude does, for the Claude Sessions window of Tug."
    return [
        ".claude-plugin/marketplace.json": json([
            "name": marketplace, "owner": ["name": "Tug"], "description": "The plugin of Tug, a Mac app that shows your Claude Code sessions.",
            "plugins": [["name": "tug-steps", "source": "./tug-steps", "description": purpose]],
        ]),
        // Claude Code 2.0.15 to 2.1.75 refuses a plugin with a field that it doesn't know, such as `network`.
        "tug-steps/.claude-plugin/plugin.json": json(["name": "tug-steps", "version": "1.0.0", "description": purpose, "author": ["name": "Tug"]]),
        "tug-steps/hooks/hooks.json": json(["hooks": hooks]),
        script: noteStep,
    ]
}

/// The path as one word for a shell.
private func quoted(_ url: URL) -> String { "'\(url.path.replacingOccurrences(of: "'", with: #"'\''"#))'" }

/// The same text each time, so that Tug can see whether a file is different.
private func json(_ object: [String: Any]) -> String {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return String(decoding: data, as: UTF8.self) + "\n"
}

/// Gets one event of Claude Code, and adds a line to the file of its session.
private let noteStep = #"""
    #!/bin/sh
    # Notes what Claude does, one short line for each step, for the Claude Sessions window of Tug.
    # It never notes a prompt, a whole command or what is in a file. It prints nothing, and never fails.
    PATH=/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin
    umask 077
    [ -d "$1" ] || exit 0
    jq -r '
    # Only "cd folder" and "NAME=value" can come before it, without quotes. After anything else, a word of a text could look like a program.
    def program: "[A-Za-z0-9_./~$:@%+,-]" as $plain | "[A-Za-z_][A-Za-z0-9_]*=\($plain)*" as $value
      | [capture("\\A[ \\n]*(?:(?:cd +\($plain)+|\($value)) *(?:&&|[;\\n])[ \\n]*|\($value) +)*(?<name>[A-Za-z0-9_./~+-]+)(?=[ \\n;&|]|\\z)").name
        | split("/") | last | select(test("\\A[A-Za-z0-9_][A-Za-z0-9_.+-]*\\z"))
        | select(IN("cd", "echo", "export", "set", "sleep", "true", "for", "while", "until", "if", "case", "time") | not)][0];
    def detail:
      if .tool_name == "Bash" and (.tool_input.description // "") == "" then {program: (.tool_input.command // "" | program)}
      elif .tool_name | IN("Agent", "Task", "Bash") then {text: .tool_input.description}
      elif .tool_name | IN("Read", "Edit", "Write", "NotebookEdit") then {file: (.tool_input | .file_path // .notebook_path // "" | split("/") | last)}
      else {} end;
    select((.session_id // "") | test("\\A[A-Za-z0-9_-]+\\z"))
    | .session_id,
      ({at: (now | floor), event: .hook_event_name, tool: .tool_name, agent: (if .agent_id then .agent_type // "Subagent" else null end)} + detail
       | with_entries(select(.value != null and .value != "") | if .value | type == "string" then .value |= .[0:200] else . end) | tojson)' 2>/dev/null | {
      read -r session && IFS= read -r line || exit 0
      case $line in
        *'"event":"SessionEnd"'*) rm -f "$1/$session.jsonl" ;;
        *) printf '%s\n' "$line" >> "$1/$session.jsonl" ;;
      esac
    } 2>/dev/null
    exit 0

    """#
