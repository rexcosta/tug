import JiraWrapper
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import JiraFeature

/// Stands in for reminders, notes and actions, and writes down what it is asked for.
private final class FakeApp: Reminding, NoteTaking, ActionRunning {
    private(set) var marks: Set<ReminderSubject.ID> = []
    private(set) var notes: [String] = []

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
    func makeNote(text: String, files: [URL]) { notes.append("\(text) \(files.count)") }
    func actions(of kind: Action.Kind) -> [Action] { [] }
    func run(_ action: Action, on target: ActionTarget) async {}
    func newAction(of kind: Action.Kind) {}
    func chooseFolder(for place: ActionFolder) async -> URL? { nil }
}

/// Shows the window until it is closed.
@MainActor @Observable private final class Switch { var isOpen = true }
private struct Host: View {
    let isOn: Switch
    let window: JiraWindow

    var body: some View { if isOn.isOpen { window } }
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct JiraWindowTests {
    private let setup = JiraSetup(), app = FakeApp()
    private let note = "TEAM-431 Crash when saving a draft offline\nhttps://mysite.atlassian.net/browse/TEAM-431 0"

    private func draw(_ jira: JiraStore) -> NSWindow {
        TestSupport.draw(JiraWindow(jira: jira, reminders: app, notes: app, actions: app), size: NSSize(width: 1040, height: 720))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async {
        let store = setup.makeStore(), window = draw(store)
        // It reads by itself when it opens: three mentions, and one more work item in the lists.
        await until { app.marks.count == 4 }
        #expect(app.marks == Set(["TEAM-431", "OPS-77", "TEAM-388", "TEAM-412"].map { "jira:mysite.atlassian.net/\($0)" }))
        store.selection = .work("TEAM-431")
        await until { store.page?.comments != nil }
        window.layoutIfNeeded()
        #expect(press("Make a Note", in: window) && app.notes == [note])
    }

    /// While Tug reads, the button of each step shows that instead of its name.
    /// Coming back to Tug reads again only what is old, and a closed window forgets what was selected.
    @Test func itReadsWhenTugComesToTheFrontUntilItCloses() async {
        let store = setup.makeStore(), isOn = Switch(), front = NSApplication.didBecomeActiveNotification
        let window = TestSupport.draw(Host(isOn: isOn, window: JiraWindow(jira: store, reminders: app, notes: app, actions: app)))
        await until { store.readAt != nil && !store.isReading }
        let reads = setup.jira.calls("work").count

        setup.jira.now += 11 * 60
        NotificationCenter.default.post(name: front, object: nil)
        await until { setup.jira.calls("work").count > reads }
        #expect(setup.jira.calls("work").count > reads)

        store.selection = .work("TEAM-431")
        isOn.isOpen = false
        await until { store.selection == nil }
        #expect(store.selection == nil)
        withExtendedLifetime(window) {}
    }

    @Test func theSetupNeedsOnlyWhatItIsGiven() async {
        setup.jira.isInstalled = false
        let missing = setup.makeStore(), first = draw(missing)
        await until { press("Check Again", in: first) }
        #expect(missing.setupProblem == .missing)

        (setup.jira.isInstalled, setup.jira.login) = (true, nil)
        let loggedOut = setup.makeStore(), second = draw(loggedOut)
        await until { loggedOut.setupProblem == .loggedOut && !loggedOut.isReading }
        second.layoutIfNeeded()
        #expect(loggedOut.setupProblem == .loggedOut && !views(NSTextField.self, in: second.contentView).isEmpty)
    }

    @Test func theMenuOfARowMakesANote() {
        let item = workItem(), others = OtherFeatures(reminders: app, notes: app, actions: app)
        let menu = JiraItemMenu(item: item, url: item.url, jira: setup.makeStore(), others: others)
        #expect(press("Make a Note", in: TestSupport.draw(VStack { menu })) && app.notes == [note])
    }

    @Test func theSheetNeedsOnlyTheStore() {
        #expect(press("Cancel", in: TestSupport.draw(JiraPersonSheet().environment(setup.makeStore()))))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(JiraWindow.id == "jira") }
}
