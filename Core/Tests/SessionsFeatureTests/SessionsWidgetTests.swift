import Shared
import SwiftUI
import Testing
import TestSupport
@testable import SessionsFeature

private let terminal = SessionPlace(app: "Terminal", url: URL(filePath: "/System/Applications/Utilities/Terminal.app"), tab: "/dev/ttys004")

@MainActor @Suite(.timeLimit(.minutes(1))) struct SessionsWidgetTests {
    private final class Opened { var windows: [String] = [] }
    private let opened = Opened()

    /// Three that work, the newest first, each in its tab.
    private func three() throws -> [ClaudeSession] {
        try ["Fix the login screen", "Add dark mode", "Try the new parser"].enumerated().map { number, name in
            var made = try session(#""pid":\#(number + 1),"name":"\#(name)","status":"busy""#)
            made.place = terminal
            return made
        }
    }

    /// As wide as the narrowest card, and as high as the room in it.
    private func draw(_ widget: SessionsWidget, height: CGFloat = 226) -> NSWindow {
        let window = WidgetWindow(id: SessionsWindow.id) { [opened] in opened.windows.append($0) }
        return TestSupport.draw(widget.content.environment(\.widgetWindow, window), size: NSSize(width: 292, height: height))
    }

    // MARK: What it says

    @Test func itSaysWhatThereIs() async throws {
        let setup = SessionSetup(.success([]), .success(try three())), widget = SessionsWidget(sessions: setup.makeStore())
        #expect(widget.state == .loading && widget.readAt == nil)
        await widget.refresh()
        #expect(widget.state == .empty("No Claude Code session is open.") && widget.readAt == setup.clock.now)
        setup.clock.now += 5
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil)
        let texts = spoken(in: draw(widget))
        for text in ["Fix the login screen", "app-ios · Working", "Add dark mode", "Try the new parser"] {
            #expect(texts.contains { $0.contains(text) }, "\(text) is missing in \(texts)")
        }
    }

    /// With the steps turned on.
    @Test func aRowSaysWhatClaudeDoes() async throws {
        let setup = SessionSetup(.success([try session(#""pid":1,"sessionId":"made-up-1","status":"busy""#, folder: "/Users/me/Projects/website")]))
        setup.steps.state.isOn = true
        setup.steps.state.notes = ["made-up-1": noted(#""event":"PreToolUse","tool":"Edit","file":"theme.css""#)]
        let widget = SessionsWidget(sessions: setup.makeStore())
        await widget.refresh()
        #expect(spoken(in: draw(widget)).contains { $0.contains("website · Editing theme.css") })
    }

    @Test func withoutClaudeItSaysWhatItNeeds() async throws {
        let setup = SessionSetup(.success(try three()), claude: FakeClaude(nil)), widget = SessionsWidget(sessions: setup.makeStore())
        await widget.refresh()
        #expect(widget.state == .needsTool("Claude Code"))
        // The person installs it, and does nothing in Tug.
        setup.claude.inFolders = "/Users/me/.local/bin/claude"
        await widget.refresh()
        #expect(widget.state == .ready && setup.claude.shells == 1)
    }

    @Test func aFailureShows() async throws {
        let setup = SessionSetup(.failure(.failed("error: x")), .success(try three()), .failure(.failed("error: x")))
        let widget = SessionsWidget(sessions: setup.makeStore())
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == SessionStore.failure)
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil)
        setup.clock.now += 5
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == SessionStore.failure && widget.readAt == setup.clock.now.addingTimeInterval(-5))
    }

    // MARK: What a click does

    @Test func aClickLeadsToTheTab() async throws {
        let setup = SessionSetup(.success(try three())), widget = SessionsWidget(sessions: setup.makeStore())
        await widget.refresh()
        #expect(press("Fix the login screen", in: draw(widget)))
        await until { !setup.mac.shown.isEmpty }
        #expect(setup.mac.shown == [terminal])
        // The window would cover the tab.
        await until(within: .milliseconds(200)) { !opened.windows.isEmpty }
        #expect(opened.windows.isEmpty)
    }

    /// A session in tmux, or one in the background.
    @Test func withoutAnAppAClickOpensTheWindow() async throws {
        var sessions = try three()
        sessions[1].place = nil
        let setup = SessionSetup(.success(sessions)), store = setup.makeStore(), widget = SessionsWidget(sessions: store)
        await widget.refresh()
        #expect(press("Add dark mode", in: draw(widget)))
        await until { !opened.windows.isEmpty }
        #expect(opened.windows == ["sessions"] && store.selectedID == .process(2) && setup.mac.shown.isEmpty)
    }

    /// The window says where to allow it.
    @Test func whenMacOSRefusesAClickOpensTheWindow() async throws {
        let setup = SessionSetup(.success(try three())), store = setup.makeStore(), widget = SessionsWidget(sessions: store)
        setup.mac.showAnswer = .notAllowed
        await widget.refresh()
        #expect(press("Fix the login screen", in: draw(widget)))
        await until { !opened.windows.isEmpty }
        #expect(opened.windows == ["sessions"] && store.isNotAllowed)
    }

    /// With room for one row.
    @Test func theOthersAreInTheWindow() async throws {
        let setup = SessionSetup(.success(try three())), widget = SessionsWidget(sessions: setup.makeStore())
        await widget.refresh()
        #expect(press("2 more", in: draw(widget, height: 90)) && opened.windows == ["sessions"] && setup.mac.shown.isEmpty)
    }

    /// The first command does the same as a click, also when macOS refuses.
    @Test func theRightClickMenu() async throws {
        let setup = SessionSetup(.success(try three())), widget = SessionsWidget(sessions: setup.makeStore())
        setup.mac.showAnswer = .notAllowed
        await widget.refresh()
        // On the row in the middle.
        let menu = try #require(menu(at: NSPoint(x: 146, y: 113), in: draw(widget)))
        #expect(menu.items.map(\.title) == ["Show in Terminal", "Show Folder in Finder"])
        #expect(menu.choose("Show in Terminal"))
        await until { !opened.windows.isEmpty }
        #expect(setup.mac.shown == [terminal] && opened.windows == ["sessions"])
    }

    // MARK: The card

    @Test func itLooksEveryFiveSeconds() {
        let widget = SessionsWidget(sessions: SessionSetup().makeStore())
        #expect(widget.refreshInterval == .seconds(5) && widget.isQuick && widget.windowID == SessionsWindow.id)
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(SessionsWidget(sessions: SessionSetup().makeStore()).id == "sessions.open") }
}
