import DashboardCore
import SwiftUI

/// Shown instead of the dashboard until `gh` can read GitHub: first to install it, then to log in.
struct SetupView: View {
    let problem: DashboardStore.SetupProblem

    var body: some View {
        VStack(spacing: 20) {
            switch problem {
            case .ghMissing: InstallStep()
            case .loggedOut: LoginStep()
            }
        }
        .frame(maxWidth: 420)
        .padding(40)
    }
}

private struct InstallStep: View {
    var body: some View {
        StepHeader(
            symbol: "terminal", title: "Install the GitHub CLI",
            text: "Tug reads GitHub through the gh command line tool, which isn’t on this Mac yet. Run this in Terminal:"
        )
        CommandRow(command: "brew install gh")
        Link("Other ways to install gh", destination: URL(string: "https://cli.github.com")!)
        RetryButton(title: "Check Again")
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }
}

private struct LoginStep: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        switch store.loginState {
        case .idle: start
        case .starting: ProgressView("Asking GitHub for a code…")
        case .waiting(let code): CodeEntry(code: code)
        }
    }

    @ViewBuilder private var start: some View {
        StepHeader(
            symbol: "person.crop.circle", title: "Log in to GitHub",
            text: "You log in on GitHub’s website. The gh command line tool keeps the login, and Tug never sees your password or token."
        )
        if let error = store.loginError {
            Label("Login failed: \(error)", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
        Button { Task { await store.logIn() } } label: {
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Text("Log In with GitHub")
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(store.isRefreshing)
        VStack(spacing: 8) {
            Text("Or run this in Terminal, then come back here:").foregroundStyle(.secondary)
            CommandRow(command: "gh auth login")
        }
        .padding(.top, 12)
    }
}

/// The code to type on GitHub, while `gh` waits for it.
private struct CodeEntry: View {
    @Environment(DashboardStore.self) private var store
    @Environment(\.openURL) private var openURL
    let code: LoginCode

    var body: some View {
        StepHeader(symbol: "key", title: "Enter this code on GitHub", text: "It works for 15 minutes. Only enter it on github.com.")
        Text(code.code)
            .font(.system(size: 34, weight: .semibold, design: .monospaced))
            .textSelection(.enabled)
            // Letter by letter: VoiceOver would read the code as words.
            .accessibilityLabel(code.code.map(String.init).joined(separator: " "))
        Button("Copy Code and Open GitHub") {
            copy(code.code)
            openURL(code.url)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Waiting for GitHub…").foregroundStyle(.secondary)
            Button("Cancel", role: .cancel) { store.cancelLogin() }
                .keyboardShortcut(.cancelAction)
        }
    }
}

private struct StepHeader: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 44))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        VStack(spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CommandRow: View {
    let command: String
    @State private var isCopied = false

    var body: some View {
        HStack {
            Text(command)
                .monospaced()
                .textSelection(.enabled)
            Spacer()
            Button(isCopied ? "Copied" : "Copy") {
                copy(command)
                isCopied = true
            }
            .controlSize(.small)
            .accessibilityLabel("Copy \(command)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
