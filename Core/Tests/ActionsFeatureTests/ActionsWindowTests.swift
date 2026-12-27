import Shared
import SwiftUI
import Testing
import TestSupport
@testable import ActionsFeature

@MainActor @Suite struct ActionsWindowTests {
    private func makeClaude(isInstalled: Bool) -> ClaudeStatus {
        ClaudeStatus(locator: ClaudeLocator(runner: StubRunner(), path: "/bin", home: "/", shell: nil, isExecutable: { _ in isInstalled }))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        let store = ActionStore(defaults: MemoryDefaults()), claude = makeClaude(isInstalled: true)
        store.update({ var action = store.actions[0]; action.prompt = "{reop}"; return action }())
        store.selectedID = store.actions[0].id
        let window = draw(ActionsWindow(actions: store, claude: claude))
        await until { claude.hasChecked }
        window.layoutIfNeeded()
        #expect(views(NSTextView.self, in: window.contentView).contains { $0.string == "{reop}" })
    }

    @Test func withoutClaudeItSaysHowToInstallIt() async {
        let claude = makeClaude(isInstalled: false)
        let window = draw(ActionsWindow(actions: ActionStore(defaults: MemoryDefaults()), claude: claude))
        await until { claude.hasChecked }
        window.layoutIfNeeded()
        // Not Copy: that would change the clipboard of whoever runs the tests.
        #expect(press("Check Again", in: window) && !press("Close", in: window))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(ActionsWindow.id == "actions") }
}
