import Foundation
import Shared
import Testing
@testable import GitHubFeature

/// What the GitHub window makes of its items for a reminder.
@Suite struct GitHubReminderTests {
    @Test func aPRAndARepositoryKnowTheirKind() {
        #expect(ReminderSubject(pr(1)).kind == .pullRequest && ReminderSubject(repo("app-ios"), owner: "your-org").kind == .repository)
    }
}
