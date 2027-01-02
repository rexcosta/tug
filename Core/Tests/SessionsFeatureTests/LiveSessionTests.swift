import Foundation
import Testing
@testable import SessionsFeature

private let claudePath = ProcessInfo.processInfo.environment["LIVE_SESSIONS"]

/// Reads the sessions of this Mac through its `claude`, and prints only numbers. To run it, give the path of the command:
/// `LIVE_SESSIONS=$(which claude) swift test --filter LiveSessionTests`
@Suite(.enabled(if: claudePath != nil)) struct LiveSessionTests {
    @Test func itFindsTheTabs() async throws {
        let found = try await LiveSessions().sessions(claude: try #require(claudePath))
        let groups = ClaudeSession.Group.allCases.map { group in "\(group.title): \(found.count { $0.group == group })" }.joined(separator: ", ")
        print("\(found.count) sessions, \(found.count { $0.place != nil }) of them in an app, and \(found.count { $0.place?.tab != nil }) in a tab of Terminal. \(groups)")
        #expect(found.allSatisfy { !$0.title.isEmpty && !$0.project.isEmpty && $0.startedAt != nil })
        #expect(found.allSatisfy { $0.place?.tab?.hasPrefix("/dev/ttys") != false })
    }
}
