import Foundation
import Testing
@testable import SessionsFeature

private let terminal = HostApp(id: "com.apple.Terminal", url: URL(filePath: "/System/Applications/Utilities/Terminal.app"))
private let editor = HostApp(id: "com.example.editor", url: URL(filePath: "/Applications/Made-up Editor.app"))

/// Where a session runs, with made-up processes: 900 is the session.
@Suite struct SessionPlaceTests {
    /// `parents`: who started whom.
    private func facts(_ parents: [Int32: Int32], apps: [Int32: HostApp] = [:], tty: String? = "/dev/ttys004") -> ProcessFacts {
        ProcessFacts(parent: { parents[$0] }, tty: { $0 == 900 ? tty : nil }, app: { apps[$0] })
    }

    /// A shell and `login` are in between.
    @Test func aTabOfTerminal() {
        let found = place(of: 900, in: facts([900: 800, 800: 700, 700: 600, 600: 1], apps: [600: terminal]))
        #expect(found == SessionPlace(app: "Terminal", url: terminal.url, tab: "/dev/ttys004"))
    }

    /// Of another app, Tug can't say which tab has the device.
    @Test func anotherApp() {
        let found = place(of: 900, in: facts([900: 800, 800: 750, 750: 600, 600: 1], apps: [600: editor]))
        #expect(found == SessionPlace(app: "Made-up Editor", url: editor.url, tab: nil))
    }

    /// The one in the Finder. For macOS, this app is "Code".
    @Test func theNameOfTheApp() {
        #expect(HostApp(id: "com.microsoft.VSCode", url: URL(filePath: "/Applications/Visual Studio Code.app")).name == "Visual Studio Code")
    }

    @Test func terminalWithoutADevice() {
        #expect(place(of: 900, in: facts([900: 600], apps: [600: terminal], tty: nil)) == SessionPlace(app: "Terminal", url: terminal.url, tab: nil))
    }

    @Test(arguments: [
        // In tmux, whose server left its Terminal.
        [900: 800, 800: 700, 700: 1],
        // The session ended meanwhile.
        [:],
        // A number that another process got meanwhile can make a circle.
        [900: 800, 800: 900],
    ] as [[Int32: Int32]])
    func withoutAnApp(parents: [Int32: Int32]) {
        #expect(place(of: 900, in: facts(parents, apps: [1: terminal])) == nil)
    }
}
