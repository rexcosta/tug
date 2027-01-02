import Foundation
import Shared

/// One thing that Claude did, as the plugin notes it.
struct Step: Equatable, Sendable {
    enum Event: String, Sendable {
        case prompt = "UserPromptSubmit"
        case tool = "PreToolUse"
        /// Claude Code asks the person whether a tool may run.
        case question = "PermissionRequest"
    }

    let at: Date
    let event: Event
    /// Such as "Editing theme.css".
    let words: String
    /// The kind of subagent that did it, such as "Explore". Nil for a step of the session itself.
    let agent: String?

    /// Nil for a line that Tug can't read, such as one of a newer plugin.
    init?(line: some StringProtocol) {
        guard let note = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
            let at = note["at"] as? Double, let event = (note["event"] as? String).flatMap(Event.init)
        else { return nil }
        self.at = Date(timeIntervalSince1970: at)
        self.event = event
        // Claude writes some of these, and a file can have any name.
        func text(_ key: String) -> String? {
            let text = oneLine(note[key] as? String ?? "")
            return text.isEmpty ? nil : text
        }
        agent = text("agent")
        words = event == .prompt ? "Thinking" : Self.words(tool: text("tool"), text: text("text"), program: text("program"), file: text("file"))
    }

    private static func words(tool: String?, text: String?, program: String?, file: String?) -> String {
        switch tool {
        case "Bash": text ?? program.map { "Running \($0)" } ?? "Running a command"
        case "Edit", "Write", "NotebookEdit": "Editing \(file ?? "a file")"
        case "Read": "Reading \(file ?? "a file")"
        case "Grep", "Glob": "Searching the code"
        case "WebSearch", "WebFetch": "Looking things up online"
        case "Agent", "Task": text.map { "Subagent: \($0)" } ?? "Subagent"
        case "AskUserQuestion": "Asking you something"
        case "ExitPlanMode": "Showing you its plan"
        case let tool?: "Using \(server(of: tool) ?? tool)"
        case nil: "Using a tool"
        }
    }

    /// "github" for the tool "mcp__github__search".
    private static func server(of tool: String) -> String? {
        let parts = tool.components(separatedBy: "__")
        return parts.count > 2 && parts[0] == "mcp" && !parts[1].isEmpty ? parts[1] : nil
    }
}

/// What the plugin noted about one session.
struct Steps: Equatable, Sendable {
    /// How much of the end of a file Tug reads, in bytes. That is about 500 steps, because a subagent can work for long.
    static let length = 64 * 1024
    private static let shown = 20

    /// The newest first. Without the questions, because each one is about a step that is there already.
    let latest: [Step]
    /// What the session itself does, and not one of its subagents.
    let current: String?
    /// What the last question since the last prompt was about. When Claude starts several steps at once, the last of them can be another one.
    let question: String?

    /// `isCut` says that the text starts somewhere in the file, and so most likely in the middle of a line.
    init(_ text: String, isCut: Bool) {
        var (latest, current, question, isSamePrompt) = ([Step](), String?.none, String?.none, true)
        // From the end, because all of it is there most of the time, and reading a line takes longer than finding it.
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(isCut ? 1 : 0).reversed() {
            guard let step = Step(line: line) else { continue }
            if step.event == .question {
                if isSamePrompt, question == nil { question = step.words }
            } else {
                if latest.count < Self.shown { latest.append(step) }
                if step.agent == nil, current == nil { current = step.words }
                if step.event == .prompt { isSamePrompt = false }
            }
            if latest.count == Self.shown, current != nil, question != nil || !isSamePrompt { break }
        }
        (self.latest, self.current, self.question) = (latest, current, question)
    }
}
