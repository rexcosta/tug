import Foundation
import JiraWrapper
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import JiraFeature

/// What a Tug from before has saved. If this changes, people lose their marks, the people they chose, or their reminders.
@MainActor @Suite struct SavedJiraTests {
    private let setup = JiraSetup()

    /// Of the three work items that mention Sam, one is read, one was opened, and one is new.
    @Test func theMarksAndPeopleOfEachLoginMoveIntoTheFolder() async throws {
        let place = try Place()
        place.preferences.set(Data(#"""
            {"chosen":[{"id":"zoe-1","name":"Zoe Park"}],
             "marks":{"since":0,"marks":{"11":{"at":900000000,"isRead":true}},"openedAt":{"OPS-77":900000000}}}
            """#.utf8), forKey: "jira mysite.atlassian.net/sam@example.com")
        place.preferences.set(Data(#"""
            {"chosen":[{"id":"max-1","name":"Max Bell"}],"marks":{"since":0,"marks":{},"openedAt":{}}}
            """#.utf8), forKey: "jira other.atlassian.net/sam@example.com")
        let store = await setup.openStore(try await place.open())
        #expect(store.mentions?.filter(store.isNew).map(\.id) == ["TEAM-388"] && store.mentions?.count == 3)
        #expect(store.people.contains(JiraPerson(id: "zoe-1", name: "Zoe Park")))
        setup.switchLogin(to: .ann)
        await setup.refresh(store)
        #expect(store.people.map(\.name) == ["Max Bell"])
    }

    /// What belongs to the login that isn't in use stays too.
    @Test func theFormatOfTheFileStays() async {
        setup.jira.now = at("2026-12-24T15:00:00Z")
        setup.storage.write(Data(#"""
            {"logins":{"other.atlassian.net/sam@example.com":{"chosen":[{"id":"max-1","name":"Max Bell"}],"marks":{
              "marks":{"5":{"at":"2026-12-02T08:00:00Z","isRead":false}},"openedAt":{"APP-1":"2026-12-03T09:30:00Z"},"since":"2026-12-01T10:00:00Z"
            }}}}
            """#.utf8), to: "jira.json")
        let store = await setup.openStore()
        store.setRead(true, "TEAM-388")
        store.markAsOpened(.init(site: "mysite.atlassian.net", key: "OPS-77"))
        store.choose(JiraPerson(id: "zoe-1", name: "Zoe Park"))
        #expect(setup.storage.files["jira.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "logins" : {
                "mysite.atlassian.net/sam@example.com" : {
                  "chosen" : [
                    {
                      "id" : "zoe-1",
                      "name" : "Zoe Park"
                    }
                  ],
                  "marks" : {
                    "marks" : {
                      "30" : {
                        "at" : "2026-12-24T15:00:00Z",
                        "isRead" : true
                      }
                    },
                    "openedAt" : {
                      "OPS-77" : "2026-12-24T15:00:00Z"
                    },
                    "since" : "2026-12-24T15:00:00Z"
                  }
                },
                "other.atlassian.net/sam@example.com" : {
                  "chosen" : [
                    {
                      "id" : "max-1",
                      "name" : "Max Bell"
                    }
                  ],
                  "marks" : {
                    "marks" : {
                      "5" : {
                        "at" : "2026-12-02T08:00:00Z",
                        "isRead" : false
                      }
                    },
                    "openedAt" : {
                      "APP-1" : "2026-12-03T09:30:00Z"
                    },
                    "since" : "2026-12-01T10:00:00Z"
                  }
                }
              }
            }
            """)
        #expect(await setup.openStore().people.contains(JiraPerson(id: "zoe-1", name: "Zoe Park")))
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() async {
        setup.storage.write(Data("{ not json".utf8), to: "jira.json")
        #expect(await setup.openStore().newCount == 0 && setup.storage.setAside == ["jira.json"])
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
