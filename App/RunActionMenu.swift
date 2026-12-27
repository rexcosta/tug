import DashboardCore
import SwiftUI

/// The content of a Run Action menu: the actions of the target's kind. The store and the runner
/// are passed in, because the menu bar has no environment.
struct RunActionItems: View {
    @Environment(\.openWindow) private var openWindow
    let target: ActionTarget
    let actions: ActionStore
    let runner: ActionRunner

    var body: some View {
        let matching = actions.actions(of: target.kind)

        if matching.isEmpty {
            Button("New \(target.kind.title) Action…") {
                actions.add(target.kind)
                openWindow(id: "actions")
            }
        } else {
            ForEach(matching) { action in
                Button(action.title) { Task { await runner.run(action, on: target) } }
            }
        }
    }
}

extension View {
    /// The install message and the failures of the actions that belong to this window.
    func actionDialogs(_ runner: ActionRunner, for window: AppWindow) -> some View {
        modifier(ActionDialogs(runner: runner, window: window))
    }
}

private struct ActionDialogs: ViewModifier {
    let runner: ActionRunner
    let window: AppWindow

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { runner.needsClaude && runner.kind?.window == window }, set: { runner.needsClaude = $0 })) {
                ClaudeInstallView { runner.needsClaude = false }
            }
            .alert(
                "Can’t run the action",
                isPresented: Binding(get: { runner.failure != nil && runner.kind?.window == window }, set: { if !$0 { runner.failure = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(runner.failure ?? "")
            }
    }
}
