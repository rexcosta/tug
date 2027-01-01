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

    /// Those of an event have more, and only what they need.
    @Test func theFileOfAnEvent() {
        let json = """
            {
              "reminders" : [
                {
                  "dueAt" : "2026-10-23T12:30:00Z",
                  "isOffRule" : true,
                  "isRead" : false,
                  "rule" : {
                    "amount" : 1,
                    "side" : "before",
                    "unit" : "days"
                  },
                  "stoppedAt" : "2026-10-23T12:00:00Z",
                  "subject" : {
                    "event" : {
                      "firstDay" : "2026-10-24",
                      "lastDay" : "2026-10-24",
                      "mac" : {
                        "calendar" : {
                          "account" : "iCloud",
                          "id" : "home-1",
                          "name" : "Home"
                        },
                        "id" : "A",
                        "isOnlyOfDay" : true,
                        "isOnlyOfWeek" : false,
                        "planned" : "2026-10-24",
                        "repeats" : true
                      }
                    },
                    "owner" : "",
                    "repo" : "",
                    "title" : "Team lunch"
                  }
                },
                {
                  "dueAt" : "2026-10-24T09:00:00Z",
                  "isRead" : false,
                  "rule" : {
                    "amount" : 0,
                    "side" : "before",
                    "unit" : "minutes"
                  },
                  "subject" : {
                    "event" : {
                      "end" : "2026-10-24T09:30:00Z",
                      "own" : "33333333-8B86-D011-B42D-00C04FC964FF",
                      "start" : "2026-10-24T09:00:00Z"
                    },
                    "owner" : "",
                    "repo" : "",
                    "title" : "Dentist"
                  }
                }
              ]
            }
            """
        let home = ReminderSubject.Event.Mac.Home(id: "home-1", name: "Home", account: "iCloud")
        let mac = ReminderSubject.Event.Mac(
            id: "A", planned: .day(day("2026-10-24")), repeats: true, calendar: home, isOnlyOfDay: true, isOnlyOfWeek: false
        )
        let lunch = Reminder(
            subject: ReminderSubject(event: .init(mac: mac, time: days("2026-10-24")), title: "Team lunch"), dueAt: at("2026-10-23T12:30:00Z"),
            rule: ReminderRule(1, .days, .before), isOffRule: true, stoppedAt: at("2026-10-23T12:00:00Z")
        )
        let dentist = Reminder(
            subject: .event(moments("2026-10-24T09:00:00Z", "2026-10-24T09:30:00Z")), dueAt: at("2026-10-24T09:00:00Z"), rule: ReminderRule(0, .minutes, .before)
        )
        let storage = MemoryStorage()
        storage.save(["reminders": [lunch, dentist]], to: "reminders.json")
        #expect(storage.files["reminders.json"].map { String(decoding: $0, as: UTF8.self) } == json)
        #expect(makeStore(storage).upcoming == [lunch, dentist])
    }

    /// A newer Tug can remind you of something else, or at other times, and people can change the file.
    nonisolated private static let unreadable = [
        #"{"dueAt":"2026-10-24T13:00:00Z","isRead":false,"subject":{"owner":"","pipeline":{"id":4711,"name":"Nightly"},"repo":"","title":"Nightly"}}"#,
        #"{"dueAt":"2026-10-24T13:00:00Z","isRead":false,"subject":{"event":{"end":"2026-10-25T10:00:00Z","shared":"A7","start":"2026-10-25T09:00:00Z"},"owner":"","repo":"","title":"Stand-up"}}"#,
        #"{"dueAt":"2026-10-24T13:00:00Z","isRead":false,"rule":{"amount":1,"side":"before","unit":"years"},"subject":{"owner":"your-org","repo":"app-ios"}}"#,
        #"{"dueAt":"tomorrow","isRead":false,"subject":{"owner":"your-org","repo":"app-ios"}}"#,
        #""app-ios #12""#, "null",
    ]
    private func file(_ reminders: [String]) -> MemoryStorage {
        MemoryStorage(["reminders.json": Data(#"{"reminders":[\#(reminders.joined(separator: ","))]}"#.utf8)])
    }
    private func pr(_ number: Int, _ dueAt: String) -> String {
        #"{"dueAt":"\#(dueAt)","isRead":false,"subject":{"number":\#(number),"owner":"your-org","repo":"app-ios","title":"PR \#(number)"}}"#
    }
    /// The entries of the file, whatever their order and their spaces.
    private func entries(of storage: MemoryStorage) throws -> Set<String> {
        let file = try JSONSerialization.jsonObject(with: try #require(storage.files["reminders.json"])) as? [String: [Any]]
        return Set(try #require(file?["reminders"]).map {
            String(decoding: try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]), as: UTF8.self)
        })
    }

    @Test(arguments: unreadable) func oneThatCanNotBeReadHidesNoOther(_ unreadable: String) {
        let storage = file([pr(1, "2026-10-23T13:00:00Z"), unreadable, pr(2, "2026-10-23T14:00:00Z")]), store = makeStore(storage)
        #expect(store.upcoming.map(\.subject.number) == [1, 2] && store.unreadableCount == 1 && storage.setAside.isEmpty)
    }

    /// So a newer Tug has all of them again.
    @Test func whatCanNotBeReadStaysInTheFile() async throws {
        let one = pr(1, "2026-10-23T13:00:00Z"), storage = file([one] + Self.unreadable), store = makeStore(storage)
        await store.set(.repository, at: at("2026-10-23T15:00:00Z"))
        await store.remove(try #require(store.upcoming.last).id)
        #expect(try entries(of: storage) == Set([one] + Self.unreadable))
        #expect(makeStore(storage).unreadableCount == Self.unreadable.count)
    }

    /// People can change the file, and an older Tug puts what it can't read at the end.
    @Test func theOrderInTheFileDoesNotMatter() {
        let store = makeStore(file([pr(4, "2026-10-23T15:00:00Z"), pr(2, "2026-10-23T11:00:00Z"), pr(3, "2026-10-23T14:00:00Z"), pr(1, "2026-10-23T10:00:00Z")]))
        #expect(store.upcoming.map(\.subject.number) == [3, 4] && store.history.map(\.subject.number) == [2, 1])
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() {
        let storage = MemoryStorage(["reminders.json": Data("{ not json".utf8)])
        #expect(makeStore(storage).upcoming.isEmpty && storage.setAside == ["reminders.json"])
    }
}
