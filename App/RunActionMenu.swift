import DashboardCore
import SwiftUI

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
