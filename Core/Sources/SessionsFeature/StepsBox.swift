import Shared
import SwiftUI

/// What a session does, step by step, or the way to turn that on.
struct StepsBox: View {
    @Environment(SessionStore.self) private var sessions
    let session: ClaudeSession
    let now: Date

    var body: some View {
        let steps = sessions.steps

        // Until Claude Code has answered, each text could be wrong.
        if steps.state != .unknown {
            VStack(alignment: .leading, spacing: 10) {
                Text("Steps").fontWeight(.semibold)
                switch steps.state {
                case .unknown: EmptyView()
                case .changing: ProgressView().controlSize(.small)
                case .off:
                    Explanation("See what Claude does, step by step. That needs a small plugin in Claude Code.")
                    Button("Turn On…") { steps.question = .on }
                case .noJQ:
                    Explanation("The steps need “jq”, which isn’t on this Mac. Run this in Terminal:")
                    CommandRow(command: "brew install jq").frame(maxWidth: 420)
                    Button("Turn On…") { steps.question = .on }
                case .on:
                    if let latest = steps[session]?.latest, !latest.isEmpty {
                        StepList(steps: latest, now: now)
                    } else {
                        // An open session loads a new plugin after its current work, and by itself only since Claude Code 2.1.339.
                        Explanation("No steps yet. They start with your next prompt in this session. If they don’t, type this in it:")
                        CommandRow(command: "/reload-plugins").frame(maxWidth: 420)
                    }
                    Button("Turn Off…") { steps.question = .off }
                }
                if let problem = steps.problem { Refusal(words: problem) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
    }
}

private struct Explanation: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct StepList: View {
    @Environment(\.calendar) private var calendar
    let steps: [Step]
    let now: Date

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                GridRow {
                    Text(time(of: step)).monospacedDigit().foregroundStyle(.secondary)
                    Text(step.line)
                        .foregroundStyle(step.agent == nil ? .primary : .secondary)
                        .lineLimit(1)
                        .help(step.line)
                }
            }
        }
    }

    /// "10:42", and "yesterday at 18:03" for a session that stopped then.
    private func time(of step: Step) -> String {
        calendar.isDate(step.at, inSameDayAs: now) ? clockTime(step.at) : startedText(step.at, now: now, calendar: calendar)
    }
}

extension Step {
    /// "Explore · Searching the code" for a subagent.
    fileprivate var line: String { [agent, words].compactMap(\.self).joined(separator: " · ") }
}

/// After Claude Code didn't add the plugin, or didn't take it out.
private struct Refusal: View {
    let words: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Claude Code didn’t change the plugin.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            if !words.isEmpty { Text(words).foregroundStyle(.secondary) }
        }
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Asks before Tug adds something to Claude Code, and before it takes that out.
    func askingAboutSteps(_ sessions: SessionStore) -> some View {
        let steps = sessions.steps
        return confirmationDialog(
            steps.question?.title ?? "", isPresented: Binding(get: { steps.question != nil }, set: { if !$0 { steps.question = nil } }),
            presenting: steps.question
        ) { question in
            Button(question.button) { Task { await sessions.accept(question) } }
            Button("Cancel", role: .cancel) {}
        } message: { question in
            Text(question.explanation)
        }
    }
}

extension StepsStore.Question {
    fileprivate var title: String {
        switch self {
        case .on: "Turn on the steps?"
        case .off: "Turn off the steps?"
        }
    }

    fileprivate var button: String {
        switch self {
        case .on: "Turn On"
        case .off: "Turn Off"
        }
    }

    fileprivate var explanation: String {
        switch self {
        case .on:
            "Tug adds a small plugin to Claude Code. For each step, it notes the time, the tool, the kind of subagent, the name of the file, and Claude’s short description of a command or a subagent. For a command without one, it notes the name of the program. It never notes your prompts, whole commands or what is in a file. The notes stay on this Mac, and go when the session ends."
        case .off: "Tug takes the plugin out of Claude Code, and deletes its notes."
        }
    }
}
