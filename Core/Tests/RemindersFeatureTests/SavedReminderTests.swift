import Foundation
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import RemindersFeature

/// What a Tug from before has saved. If this changes, people lose their reminders.
@MainActor @Suite struct SavedReminderTests {
    private func makeStore(_ storage: any Storage) -> ReminderStore {
        ReminderStore(scheduler: FakeScheduler(), storage: storage, now: { at("2026-10-23T12:00:00Z") })
    }

    /// The first ones were saved without `isRead`. Until there was a folder, all were in the preferences.
    @Test func remindersOfAllTimesMoveIntoTheFolder() async throws {
        let place = try Place(), note = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        place.preferences.set(Data("""
            [{"dueAt":814366800,"isRead":true,"subject":{"owner":"your-org","repo":"app-ios"}},
             {"dueAt":814453200,"subject":{"owner":"your-org","repo":"app-ios","number":12,"title":"PR 12"}},
             {"dueAt":814453300,"isRead":false,"subject":{"owner":"","repo":"","title":"Release checklist","note":"\(note)"}},
             {"dueAt":814453400,"isRead":false,"subject":{"owner":"","repo":"","title":"Item 1","news":{"feed":"https://example.com/feed","item":"1","source":"Example"}}}]
            """.utf8), forKey: "reminders")
        let store = makeStore(try await place.open())
        #expect(store.upcoming.map(\.subject.id) == ["your-org/app-ios#12", "note:\(note)", "news:https://example.com/feed 1"])
        #expect(store.upcoming.first?.dueAt == at("2026-10-23T13:00:00Z"))
        #expect(store.history.map(\.subject.id) == ["your-org/app-ios"] && store.unreadCount == 0)
    }

    @Test func theFormatOfTheFileStays() async throws {
        let json = """
            {
              "reminders" : [
                {
                  "dueAt" : "2026-10-23T13:00:00Z",
                  "isRead" : false,
                  "subject" : {
                    "number" : 1,
                    "owner" : "your-org",
                    "repo" : "app-ios",
                    "title" : "PR 1",
                    "url" : "https://github.com/your-org/app-ios/pull/1"
                  }
                }
              ]
            }
            """
        let storage = MemoryStorage()
        await makeStore(storage).set(.pr(1), at: at("2026-10-23T13:00:00Z"))
        #expect(storage.files["reminders.json"].map { String(decoding: $0, as: UTF8.self) } == json)
        #expect(makeStore(storage).upcoming == [Reminder(subject: .pr(1), dueAt: at("2026-10-23T13:00:00Z"))])
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() {
        let storage = MemoryStorage(["reminders.json": Data("{ not json".utf8)])
        #expect(makeStore(storage).upcoming.isEmpty && storage.setAside == ["reminders.json"])
    }
}
