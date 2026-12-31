import GHWrapper
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import GitHubFeature

/// Stands in for reminders and actions, and writes down what it is asked for.
private final class FakeApp: Reminding, ActionRunning {
    private(set) var marks: Set<ReminderSubject.ID> = []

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

@MainActor @Suite(.timeLimit(.minutes(2))) struct GitHubWindowTests {
    private let github = FakeGitHub(), app = FakeApp()

    init() { github.repos = [("app", [prJSON(1), prJSON(2)]), ("website", [])] }

    private func makeStore(client: GitHubClient? = nil) -> GitHubStore {
        GitHubStore(client: client ?? github.client, storage: MemoryStorage())
    }
    private func draw(_ store: GitHubStore) -> NSWindow {
        let window = GitHubWindow(github: store, comments: CommentsStore(client: github.client), reminders: app, actions: app)
        return TestSupport.draw(window.defaultAppStorage(MemoryDefaults()), size: NSSize(width: 1180, height: 720))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        github.prComments = sampleComments
        let store = makeStore(), window = draw(store)
        // It reads by itself when it opens, and then the comments of the PR that it selects.
        await until { app.marks.count == 3 && !github.calls(with: "pullRequest(number:").isEmpty }
        #expect(app.marks == ["your-org/app", "your-org/app#1", "your-org/app#2"])
        await until { window.title == "app" }
        #expect(!github.calls(with: "pullRequest(number:").isEmpty && window.title == "app")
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
        #expect(loggedOut.loginState == .idle && loggedOut.setupProblem == .loggedOut)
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

    /// macOS keeps a submenu of the menu bar on, whatever SwiftUI says. While another window is in front, it would open empty.
    @Test func withoutASelectionTheMenuBarHasNoSubmenu() {
        let menus = VStack {
            SelectionItems(reminders: app)
            GitHubActionItems(comments: CommentsStore(client: github.client), actions: app)
        }
        #expect(!has(.menuButton, in: TestSupport.draw(menus)))
        #expect(has(.menuButton, in: TestSupport.draw(SelectionMenu(title: "Run on This PR", selection: 1) { Text("#\($0)") })))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(GitHubWindow.id == "github") }
}
