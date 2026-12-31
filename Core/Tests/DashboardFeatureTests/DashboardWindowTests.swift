import Shared
import SwiftUI
import Testing
import TestSupport
@testable import DashboardFeature

/// Counts how often the window asks for its toolbar.
private final class Toolbar { var drawings = 0 }

private struct FakeButtons: ToolbarContent {
    let toolbar: Toolbar

    var body: some ToolbarContent {
        toolbar.drawings += 1
        return ToolbarItem(placement: .primaryAction) { Button("Other Feature") {} }
    }
}

/// A window says that someone can see it, though it never shows.
private final class SeenWindow: NSWindow {
    var isSeen = true
    override var occlusionState: NSWindow.OcclusionState { isSeen ? .visible : [] }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct DashboardWindowTests {
    private final class Opened { var windows: [String] = [] }
    private let opened = Opened(), toolbar = Toolbar(), feature = FakeFeature()

    private func window(_ store: DashboardStore) -> some View {
        DashboardWindow(dashboard: store, openWindow: { [opened] in opened.windows.append($0) }) { FakeButtons(toolbar: toolbar) }
    }
    private func draw(_ widgets: any DashboardWidget...) -> NSWindow {
        TestSupport.draw(window(DashboardStore(widgets: widgets)), size: NSSize(width: 1180, height: 720))
    }

    @Test(arguments: [
        WidgetState.needsTool("the GitHub CLI"), .needsSetup("Add a website.", button: "Add…"), .loading, .empty("Nothing is unread."), .ready,
    ], [nil, "GitHub can’t be reached."])
    func itNeedsOnlyWhatItIsGiven(state: WidgetState, problem: String?) {
        (feature.state, feature.problem, feature.readAt) = (state, problem, at("2026-12-31T10:00:00Z"))
        _ = draw(FakeWidget(feature: feature), FakeWidget(id: "without a window", windowID: nil, feature: feature))
        #expect((feature.drawings > 0) == (state == .ready) && toolbar.drawings > 0)
    }

    @Test func aClickOnTheTitleOpensTheWindowOfTheFeature() {
        #expect(press("Fake Widget", in: draw(FakeWidget(feature: feature))) && opened.windows == ["fake"])
        #expect(!press("Fake Widget", in: draw(FakeWidget(windowID: nil, feature: feature))))
    }

    /// The window shows the steps. Some features do more, such as to open a sheet there.
    @Test func theButtonForTheSetupLetsTheFeatureActAndOpensItsWindow() {
        feature.state = .needsTool("the GitHub CLI")
        #expect(press("Configure…", in: draw(FakeWidget(feature: feature))))
        #expect(feature.setUps == 1 && opened.windows == ["fake"])
    }

    /// Nothing is there yet, so the card has room to say why and to try again.
    @Test func aWidgetThatNeverCouldBeReadCanBeTriedAgain() async {
        (feature.state, feature.problem) = (.loading, "GitHub can’t be reached.")
        #expect(press("Try Again", in: draw(FakeWidget(feature: feature))))
        await until { feature.readings == 1 }
        #expect(feature.readings == 1)
    }

    @Test func itReadsOnlyWhileSomeoneCanSeeIt() async {
        let store = DashboardStore(widgets: [FakeWidget(feature: feature)])
        let window = SeenWindow(contentViewController: NSHostingController(rootView: window(store)))
        window.layoutIfNeeded()
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        #expect(store.isVisible)
        await until { feature.readings == 1 }
        #expect(feature.readings == 1)
        window.isSeen = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        #expect(!store.isVisible)
    }

    @Test(arguments: [NSWindow.didBecomeKeyNotification, NSApplication.didBecomeActiveNotification])
    func itLooksAgainAtTheSetupWhenItComesToTheFront(notification: Notification.Name) async {
        feature.state = .needsTool("the GitHub CLI")
        let window = draw(FakeWidget(feature: feature))
        NotificationCenter.default.post(name: notification, object: notification == NSWindow.didBecomeKeyNotification ? window : nil)
        await until { feature.readings == 1 }
        #expect(feature.readings == 1)
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(DashboardStore.windowID == "dashboard") }
}
