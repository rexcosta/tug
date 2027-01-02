import Shared
import SwiftUI

/// For `ClaudeInstallView`.
let actionsNeedClaude = "Actions run Claude Code, which isn’t on this Mac yet. Run this in Terminal:"

extension View {
    /// The install message and the failures of the actions that belong to this window.
    public func actionDialogs(_ runner: ActionRunner, where belongsHere: @escaping (Action.Kind) -> Bool) -> some View {
        modifier(ActionDialogs(runner: runner, belongsHere: belongsHere))
    }
}

struct ActionDialogs: ViewModifier {
    let runner: ActionRunner
    let belongsHere: (Action.Kind) -> Bool

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: needsClaude) { installSheet }
            .alert("Can’t run the action", isPresented: hasFailure) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(runner.failure ?? "")
            }
    }

    var installSheet: some View {
        ClaudeInstallView(claude: runner.claude, text: actionsNeedClaude) { runner.needsClaude = false }
    }

    var needsClaude: Binding<Bool> {
        Binding(get: { runner.needsClaude && runner.kind.map(belongsHere) == true }, set: { runner.needsClaude = $0 })
    }

    var hasFailure: Binding<Bool> {
        Binding(get: { runner.failure != nil && runner.kind.map(belongsHere) == true }, set: { if !$0 { runner.failure = nil } })
    }
}
