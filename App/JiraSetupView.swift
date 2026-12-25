import DashboardCore
import SwiftUI

/// Shown instead of the lists until `acli` can read Jira: first to install it, then to log in.
struct JiraSetupView: View {
    let problem: JiraStore.SetupProblem

    var body: some View {
        VStack(spacing: 20) {
            switch problem {
            case .missing: InstallStep()
            case .loggedOut: LoginStep()
            }
        }
        .frame(maxWidth: 420)
        .padding(40)
    }
}

private struct InstallStep: View {
    @Environment(JiraStore.self) private var jira

    var body: some View {
        StepHeader(
            symbol: "terminal", title: "Install the Atlassian CLI",
            text: "Tug reads Jira through the acli command line tool, which isn’t on this Mac yet. Run this in Terminal:"
        )
        CommandRow(command: "brew tap atlassian/homebrew-acli && brew install acli")
        Link("Other ways to install acli", destination: URL(string: "https://developer.atlassian.com/cloud/acli/guides/install-macos/")!)
        Button { jira.refresh() } label: {
            if jira.isReading {
                ProgressView().controlSize(.small)
            } else {
                Text("Check Again")
            }
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(jira.isReading)
    }
}

private struct LoginStep: View {
    @Environment(JiraStore.self) private var jira
    @State private var address = ""

    var body: some View {
        switch jira.loginState {
        case .idle: start
        case .waiting: waiting
        }
    }

    @ViewBuilder private var start: some View {
        StepHeader(
            symbol: "person.crop.circle", title: "Log in to Jira",
            text: "You log in on Atlassian’s website. The acli command line tool keeps the login, and Tug never sees your password or token."
        )
        if let error = jira.loginError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
        TextField("Address of your site", text: $address, prompt: Text("mysite.atlassian.net"))
            .textFieldStyle(.roundedBorder)
            .onSubmit(logIn)
        Button(action: logIn) {
            if jira.isReading {
                ProgressView().controlSize(.small)
            } else {
                Text("Log In with Atlassian")
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(jira.isReading || address.trimmingCharacters(in: .whitespaces).isEmpty)
        VStack(spacing: 8) {
            Text("Or run this in Terminal, then come back here:").foregroundStyle(.secondary)
            CommandRow(command: "acli jira auth login --web")
        }
        .padding(.top, 12)
    }

    @ViewBuilder private var waiting: some View {
        StepHeader(symbol: "safari", title: "Log in to Jira", text: "Accept in the browser, then come back here.")
        ProgressView()
        Button("Cancel", role: .cancel) { jira.cancelLogin() }
            .keyboardShortcut(.cancelAction)
    }

    private func logIn() {
        Task { await jira.logIn(to: address) }
    }
}
