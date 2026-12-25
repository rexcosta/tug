import DashboardCore
import SwiftUI

/// Shown instead of the projects until `firebase` can read them: first to install or update it, then to log in.
struct FirebaseSetupView: View {
    let problem: FirebaseStore.SetupProblem

    var body: some View {
        VStack(spacing: 20) {
            switch problem {
            case .missing: InstallStep()
            case .outdated(let tool): UpdateStep(tool: tool)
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
            symbol: "terminal", title: "Install the Firebase CLI",
            text: "Tug reads Firebase through the firebase command line tool, which isn’t on this Mac yet. Run this in Terminal:"
        )
        CommandRow(command: "brew install firebase-cli")
        Link("Other ways to install firebase", destination: URL(string: "https://firebase.google.com/docs/cli")!)
        CheckAgainButton()
    }
}

private struct UpdateStep: View {
    /// "firebase 15.1.0", or the Node.js that it runs on.
    let tool: String

    var body: some View {
        StepHeader(
            symbol: "terminal", title: "Update the Firebase CLI",
            text: "\(tool) is too old. If it came from Homebrew, run this in Terminal. Otherwise, update it where you got it."
        )
        CommandRow(command: tool.hasPrefix("Node") ? "brew upgrade node" : "brew upgrade firebase-cli")
        CheckAgainButton()
    }
}

private struct CheckAgainButton: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        Button { Task { await firebase.recheckSetup() } } label: {
            if firebase.isReading {
                ProgressView().controlSize(.small)
            } else {
                Text("Check Again")
            }
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(firebase.isReading)
    }
}

private struct LoginStep: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        switch firebase.loginState {
        case .idle: start
        case .starting: ProgressView("Asking Google for a login page…")
        case .waiting(let session): CodeStep(session: session)
        case .finishing: ProgressView("Logging in…")
        }
    }

    @ViewBuilder private var start: some View {
        StepHeader(
            symbol: "person.crop.circle", title: "Log in to Firebase",
            text: "You log in on Google’s website. The firebase command line tool keeps the login, and Tug never sees your password or token."
        )
        if let error = firebase.loginError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
        Button { Task { await firebase.startLogin() } } label: {
            if firebase.isReading {
                ProgressView().controlSize(.small)
            } else {
                Text("Log In with Google")
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(firebase.isReading)
        VStack(spacing: 8) {
            Text("Or run this in Terminal, then come back here:").foregroundStyle(.secondary)
            CommandRow(command: "firebase login")
        }
        .padding(.top, 12)
    }
}

/// The page of Google gives the person a code, which goes back to `firebase` here.
private struct CodeStep: View {
    @Environment(FirebaseStore.self) private var firebase
    @Environment(\.openURL) private var openURL
    let session: Firebase.LoginSession
    @State private var code = ""

    private var isEmpty: Bool { code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        StepHeader(
            symbol: "key", title: "Get a code from Google",
            text: "Log in on the page, and check that it shows this session ID. Then paste the code from the page here."
        )
        Text(session.id)
            .font(.system(size: 34, weight: .semibold, design: .monospaced))
            .textSelection(.enabled)
            // Letter by letter: VoiceOver would read the ID as a word.
            .accessibilityLabel(session.id.map(String.init).joined(separator: " "))
        if isEmpty {
            openButton.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        } else {
            openButton
        }
        HStack {
            TextField("Code", text: $code)
                .textFieldStyle(.roundedBorder)
                .onSubmit(logIn)
            Button("Log In", action: logIn)
                .disabled(isEmpty)
        }
        Button("Cancel", role: .cancel) { firebase.cancelLogin() }
            .keyboardShortcut(.cancelAction)
    }

    private var openButton: some View {
        Button("Open the Login Page") { openURL(session.url) }.controlSize(.large)
    }

    private func logIn() {
        guard !isEmpty else { return }
        Task { await firebase.finishLogin(code: code) }
    }
}
