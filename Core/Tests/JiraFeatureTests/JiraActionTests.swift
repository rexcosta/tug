import Foundation
import JiraWrapper
import Shared
import Testing
import TestSupport
@testable import JiraFeature

@MainActor @Suite struct JiraActionTests {
    private let jira = FakeJira()

    private func target(_ item: Tracker.WorkItem = workItem()) -> ActionTarget {
        let store = JiraStore(account: jira, workItems: jira, comments: jira, defaults: MemoryDefaults(), now: { jira.now })
        return .jira(item, comments: store, timeZone: .gmt)
    }

    @Test func aWorkItemHasItsValuesAndTheFolderOfItsProject() async throws {
        #expect(target().kind == .jira && target().folder == .jira(site: "mysite.atlassian.net", project: "TEAM"))
        #expect(try await target().values([]) == [
            .jiraKey: "TEAM-431", .jiraTitle: "Crash when saving a draft offline", .jiraType: "Bug", .jiraStatus: "To Do",
            .jiraURL: "https://mysite.atlassian.net/browse/TEAM-431", .jiraDescription: "The app quits when the network drops.",
        ])
        #expect(try await target(workItem(description: nil)).values([])[.jiraDescription] == nil)
    }

    @Test func aLongDescriptionIsCutAtItsEnd() async throws {
        let text = String(repeating: "a", count: 100_000)
        #expect(try await target(workItem(description: text + "b")).values([])[.jiraDescription] == text)
    }

    @Test func theCommentsAreReadOnlyForAPromptThatHasThem() async throws {
        #expect(try await target().values([.jiraKey])[.jiraComments] == nil && jira.calls.isEmpty)
        #expect(try await target().values([.jiraComments])[.jiraComments] == """
            Ben Ortiz, 2026-12-23 11:00, comment:
            It has 14 photos.

            Ann Lee, 2026-12-24 11:40, comment:
            @Sam Reed can you look?
            """)
        #expect(jira.calls("comments") == ["comments TEAM-431"])
    }

    @Test func aCommentOfADeletedAccountSaysSo() {
        let comment = PromptText.Comment(jiraComment("1", by: nil, "2026-12-24T10:00:00Z"))
        #expect(PromptText.comments([comment], timeZone: .gmt).hasPrefix("Deleted account, 2026-12-24 10:00, comment:"))
    }

    @Test func commentsThatCantBeReadSayWhy() async {
        jira.login = nil
        let error = await #expect(throws: ActionProblem.self) { try await target().values([.jiraComments]) }
        #expect(error?.localizedDescription == "Can’t read the comments of TEAM-431: \(Tracker.Error.loggedOut.message)")
    }
}
