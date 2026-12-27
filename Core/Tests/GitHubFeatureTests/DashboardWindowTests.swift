import GHWrapper
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import GitHubFeature

/// Stands in for reminders and actions, and writes down what it is asked for.
private final class FakeApp: Reminding, ActionRunning {
    private(set) var marks: Set<ReminderSubject.ID> = []
    var buttonsShown = 0

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
    func actions(of kind: Action.Kind) -> [Action] { [] }
    func run(_ action: Action, on target: ActionTarget) async {}
    func newAction(of kind: Action.Kind) {}
    func chooseFolder(for place: ActionFolder) async -> URL? { nil }
}

/// Makes its button only when the window asks for its toolbar.
private struct FakeButtons: ToolbarContent {
    let app: FakeApp

    var body: some ToolbarContent {
        app.buttonsShown += 1
        return ToolbarItem(placement: .primaryAction) { Button("Other Feature") {} }
    }
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct DashboardWindowTests {
    private let github = FakeGitHub(), app = FakeApp()

    init() { github.repos = [("app", [prJSON(1), prJSON(2)]), ("website", [])] }

    private func makeStore(client: GitHubClient? = nil) -> DashboardStore {
        DashboardStore(client: client ?? github.client, defaults: MemoryDefaults())
    }
    private func draw(_ store: DashboardStore) -> NSWindow {
        let window = DashboardWindow(store: store, comments: CommentsStore(client: github.client), reminders: app, actions: app) {
            FakeButtons(app: app)
        }
        return TestSupport.draw(window.defaultAppStorage(MemoryDefaults()), size: NSSize(width: 1180, height: 720))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        github.prComments = sampleComments
        let store = makeStore(), window = draw(store)
        #expect(app.buttonsShown == 0)
        // It reads by itself when it opens, and then the comments of the PR that it selects.
        await until { app.marks.count == 3 && !github.calls(with: "pullRequest(number:").isEmpty }
        #expect(app.marks == ["your-org/app", "your-org/app#1", "your-org/app#2"])
        #expect(!github.calls(with: "pullRequest(number:").isEmpty && app.buttonsShown > 0)
        withExtendedLifetime(window) {}
    }

    @Test func theSetupNeedsOnlyWhatItIsGiven() async {
        let missing = makeStore(client: GitHubClient(runner: github, locateGH: { nil })), first = draw(missing)
        await until { press("Check Again", in: first) }
        #expect(missing.setupProblem == .ghMissing)

        github.failure = .loggedOut
        let gate = Gate()
        github.beforeLoginEnds = { await gate.pass() }
        let loggedOut = makeStore(), second = draw(loggedOut)
        await until { press("Log In with GitHub", in: second) }
        await until { if case .waiting = loggedOut.loginState { true } else { false } }
        await until { press("Cancel", in: second) }
        #expect(loggedOut.loginState == .idle && loggedOut.setupProblem == .loggedOut && app.buttonsShown == 0)
        await gate.open()
    }

    /// The person may have logged in, in Terminal.
    @Test func itLooksAgainWhenTugComesToTheFront() async {
        github.failure = .loggedOut
        let store = makeStore(), window = draw(store)
        await until { store.setupProblem == .loggedOut && !store.isRefreshing }
        github.failure = nil
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await until { store.snapshot != nil }
        #expect(store.setupProblem == nil && store.snapshot != nil)
        withExtendedLifetime(window) {}
    }

    @Test func theSheetForAnAccountNeedsOnlyTheStore() {
        #expect(press("Cancel", in: TestSupport.draw(AddAccountSheet().environment(makeStore()))))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(DashboardStore.windowID == "dashboard") }
}
