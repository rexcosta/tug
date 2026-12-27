import Foundation
import JiraWrapper
import Shared
import Testing
import TestSupport
@testable import JiraFeature

/// What a Tug from before has saved. If this changes, people lose their marks, the people they chose, or their reminders.
@MainActor @Suite struct SavedJiraTests {
    /// Of the three work items that mention Sam, one is read, one was opened, and one is new.
    @Test func savedMarksAndPeopleStillLoad() async {
        let setup = JiraSetup()
        setup.defaults.set(Data(#"""
            {"chosen":[{"id":"zoe-1","name":"Zoe Park"}],
             "marks":{"since":0,"marks":{"11":{"at":900000000,"isRead":true}},"openedAt":{"OPS-77":900000000}}}
            """#.utf8), forKey: "jira mysite.atlassian.net/sam@example.com")
        let store = await setup.openStore()
        #expect(store.mentions?.filter(store.isNew).map(\.id) == ["TEAM-388"] && store.mentions?.count == 3)
        #expect(store.people.contains(JiraPerson(id: "zoe-1", name: "Zoe Park")))
    }

    /// Also in a notification that waits in macOS.
    @Test func theFormatOfAReminderStays() throws {
        let json = #"{"jira":{"key":"TEAM-431","site":"mysite.atlassian.net"},"owner":"","repo":"","#
            + #""title":"Crash when saving a draft offline","url":"https://mysite.atlassian.net/browse/TEAM-431"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        #expect(String(decoding: try encoder.encode(ReminderSubject(workItem())), as: UTF8.self) == json)
        #expect(try JSONDecoder().decode(ReminderSubject.self, from: Data(json.utf8)) == ReminderSubject(workItem()))
    }
}
