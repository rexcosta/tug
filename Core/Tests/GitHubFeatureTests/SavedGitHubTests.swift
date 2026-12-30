import Foundation
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import GitHubFeature

/// What a Tug from before has saved. If this changes, people lose their pins, their accounts, their pings or their reminders.
@MainActor @Suite struct SavedGitHubTests {
    private let github = FakeGitHub()

    init() { github.repos = [("app", [prJSON(1)]), ("beta", [prJSON(3)])] }

    @Test func theChoicesMoveIntoTheFolder() async throws {
        let place = try Place()
        place.preferences.set("Some-Project", forKey: "selectedOwner")
        place.preferences.set(["Some-Project"], forKey: "addedOwners")
        place.preferences.set(["Some-Project": ["beta"]], forKey: "pins")
        place.preferences.set(Data(#"{"Some-Project/app#1":{"at":100000,"isSure":true}}"#.utf8), forKey: "pings")
        let storage = try await place.open()
        let store = DashboardStore(client: github.client, storage: storage, now: { Date(timeIntervalSinceReferenceDate: 100_060) })
        await store.refresh()
        #expect(store.selectedOwner == "Some-Project" && store.owners == ["octocat", "your-org", "Some-Project"])
        #expect(store.sections?.pinned.map(\.name) == ["beta"])
        let pinged = try #require(store.snapshot?.repositories.first { $0.name == "app" }?.prs.first)
        #expect(store.pingState(of: pinged) == .pinged(at: Date(timeIntervalSinceReferenceDate: 100_000), isSure: true))
    }

    @Test func theFormatOfTheFileStays() async throws {
        github.repos = [("app", [idlePR(1)]), ("beta", [])]
        let storage = MemoryStorage(), now = at("2026-10-23T12:00:00Z")
        let store = DashboardStore(client: github.client, storage: storage, now: { now })
        await store.refresh()
        #expect(await store.addOwner("some-project") == nil)
        await store.refresh()
        store.togglePin(try #require(store.snapshot?.repositories.last))
        await store.ping(try #require(store.selectedPR))
        #expect(storage.files["github.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "addedOwners" : [
                "Some-Project"
              ],
              "owner" : "Some-Project",
              "pings" : {
                "Some-Project/app#1" : {
                  "at" : "2026-10-23T12:00:00Z",
                  "isSure" : true
                }
              },
              "pins" : {
                "Some-Project" : [
                  "beta"
                ]
              }
            }
            """)
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() async {
        let storage = MemoryStorage(["github.json": Data("{ not json".utf8)])
        let store = DashboardStore(client: github.client, storage: storage)
        await store.refresh()
        #expect(store.selectedOwner == "your-org" && storage.setAside == ["github.json"])
    }

    /// Also in a notification that waits in macOS.
    @Test(arguments: [
        (ReminderSubject(pr(1)), #"{"number":1,"owner":"your-org","repo":"app-ios","title":"PR 1","url":"https://github.com/your-org/app-ios/pull/1"}"#),
        (ReminderSubject(repo("app-ios"), owner: "your-org"), #"{"owner":"your-org","repo":"app-ios","url":"https://github.com/your-org/app-ios"}"#),
    ])
    func theFormatOfASubjectStays(subject: ReminderSubject, json: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        #expect(String(decoding: try encoder.encode(subject), as: UTF8.self) == json)
        #expect(try JSONDecoder().decode(ReminderSubject.self, from: Data(json.utf8)) == subject)
    }
}
