import AppKit
import SwiftUI

/// Says how to install Claude Code: in place of a window that needs it, and in a sheet when an action finds no `claude`.
public struct ClaudeInstallView: View {
    let claude: any ClaudeFinding
    let text: String
    let onClose: (() -> Void)?

    /// `text` says what needs it, and ends with the words for the command under it. `onClose` is for a sheet: it adds a Close button, and runs
    /// once `claude` is found.
    public init(claude: any ClaudeFinding, text: String, onClose: (() -> Void)? = nil) {
        self.claude = claude
        self.text = text
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 20) {
            StepHeader(symbol: "terminal", title: "Install Claude Code", text: text)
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
