import AppKit
import DashboardCore
import SwiftUI

/// Says that actions need Claude Code, and how to install it: in the Actions window, and in a
/// sheet when an action finds no `claude`.
struct ClaudeInstallView: View {
    @Environment(ClaudeStatus.self) private var claude
    /// For the sheet: it adds a Close button, and runs once `claude` is found.
    var onClose: (() -> Void)?

    var body: some View {
        VStack(spacing: 20) {
            StepHeader(
                symbol: "terminal", title: "Install Claude Code",
                text: "Actions run Claude Code, which isn’t on this Mac yet. Run this in Terminal:"
            )
            CommandRow(command: "curl -fsSL https://claude.ai/install.sh | bash")
            Link("Other ways to install Claude Code", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
            HStack(spacing: 12) {
                if let onClose {
                    Button("Close", role: .cancel, action: onClose)
                        .keyboardShortcut(.cancelAction)
                }
                Button { Task { await claude.check() } } label: {
                    if claude.isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Check Again")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(claude.isChecking)
            }
        }
        .frame(maxWidth: 420)
        .padding(40)
        // The person may have installed it in Terminal meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await claude.checkIfMissing() }
        }
        .onChange(of: claude.path) { _, path in
            if path != nil { onClose?() }
        }
    }
}
