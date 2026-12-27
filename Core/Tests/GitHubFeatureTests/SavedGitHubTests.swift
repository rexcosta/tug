import Foundation
import Shared
import Testing
import TestSupport
@testable import GitHubFeature

/// What a Tug from before has saved. If this changes, people lose their pins, their accounts, their pings or their reminders.
@MainActor @Suite struct SavedGitHubTests {
    @Test func savedChoicesStillLoad() async throws {
        let github = FakeGitHub(), defaults = MemoryDefaults()
        github.repos = [("app", [prJSON(1)]), ("beta", [prJSON(3)])]
        defaults.set("Some-Project", forKey: "selectedOwner")
        defaults.set(["Some-Project"], forKey: "addedOwners")
        defaults.set(["Some-Project": ["beta"]], forKey: "pins")
        defaults.set(Data(#"{"Some-Project/app#1":{"at":100000,"isSure":true}}"#.utf8), forKey: "pings")
        let store = DashboardStore(client: github.client, defaults: defaults, now: { Date(timeIntervalSinceReferenceDate: 100_060) })
        await store.refresh()
        #expect(store.selectedOwner == "Some-Project" && store.owners == ["octocat", "your-org", "Some-Project"])
        #expect(store.sections?.pinned.map(\.name) == ["beta"])
        let pinged = try #require(store.snapshot?.repositories.first { $0.name == "app" }?.prs.first)
        #expect(store.pingState(of: pinged) == .pinged(at: Date(timeIntervalSinceReferenceDate: 100_000), isSure: true))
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
