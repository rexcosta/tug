import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

/// What `events.json` holds. If this changes, people lose the events that are only in Tug.
@MainActor @Suite struct OwnEventTests {
    private let setup = CalendarSetup()
    private let domain = OwnEvent(
        id: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!, title: "Renew the domain", notes: "The old card is gone.",
        time: moments("2027-01-20T10:00:00Z", "2027-01-20T10:30:00Z")
    )
    private let noMeetings = OwnEvent(
        id: UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")!, title: "No meetings", notes: "", time: days("2027-01-21", "2027-01-22")
    )

    @Test func ownEventsAreInTheFile() {
        let store = setup.makeStore()
        store.save(domain)
        store.save(noMeetings)
        #expect(setup.storage.files["events.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "events" : [
                {
                  "end" : "2027-01-20T10:30:00Z",
                  "id" : "6F9619FF-8B86-D011-B42D-00C04FC964FF",
                  "notes" : "The old card is gone.",
                  "start" : "2027-01-20T10:00:00Z",
                  "title" : "Renew the domain"
                },
                {
                  "firstDay" : "2027-01-21",
                  "id" : "0F8FAD5B-D9CB-469F-A165-70867728950E",
                  "lastDay" : "2027-01-22",
                  "notes" : "",
                  "title" : "No meetings"
                }
              ]
            }
            """)
        #expect(setup.makeStore().list == ["2027-01-14", "2027-01-20 Renew the domain", "2027-01-21 No meetings", "2027-01-22 No meetings"])
    }

    /// Those two as they are in the file.
    nonisolated private static let readable = [
        #"{"end":"2027-01-20T10:30:00Z","id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","notes":"The old card is gone.","start":"2027-01-20T10:00:00Z","title":"Renew the domain"}"#,
        #"{"firstDay":"2027-01-21","id":"0F8FAD5B-D9CB-469F-A165-70867728950E","lastDay":"2027-01-22","notes":"","title":"No meetings"}"#,
    ]
    /// A newer Tug can have events at other times, and people can change the file.
    nonisolated private static let unreadable = [
        #"{"id":"33333333-8B86-D011-B42D-00C04FC964FF","notes":"","title":"Stand-up","weekday":"monday"}"#,
        #"{"firstDay":"2027-02-30","id":"44444444-8B86-D011-B42D-00C04FC964FF","lastDay":"2027-02-30","notes":"","title":"Party"}"#,
        #"{"end":"later","id":"55555555-8B86-D011-B42D-00C04FC964FF","notes":"","start":"2027-01-20T10:00:00Z","title":"Call"}"#,
        #""Dentist""#, "null",
    ]

    @Test(arguments: unreadable) func oneThatCanNotBeReadHidesNoOther(_ unreadable: String) {
        setup.storage.write([Self.readable[0], unreadable, Self.readable[1]], as: "events", to: "events.json")
        let store = setup.makeStore()
        #expect(store.list == ["2027-01-14", "2027-01-20 Renew the domain", "2027-01-21 No meetings", "2027-01-22 No meetings"])
        #expect(store.unreadableCount == 1 && setup.storage.setAside.isEmpty)
    }

    /// So a newer Tug has all of them again.
    @Test func whatCanNotBeReadStaysInTheFile() {
        setup.storage.write([Self.readable[0]] + Self.unreadable, as: "events", to: "events.json")
        let store = setup.makeStore()
        store.save(noMeetings)
        store.delete(domain.id)
        #expect(setup.storage.entries(of: "events", in: "events.json") == [Self.readable[1]] + Self.unreadable)
        #expect(setup.makeStore().unreadableCount == Self.unreadable.count)
    }

    /// Setting it aside keeps it: the next event would replace it.
    @Test(arguments: ["{", #"{"events":{}}"#]) func aDamagedFileIsSetAside(text: String) {
        setup.storage.write(Data(text.utf8), to: "events.json")
        #expect(setup.makeStore().list == ["2027-01-14"] && setup.storage.setAside == ["events.json"])
    }

    /// Also when another one is changed in between.
    @Test func aChangedEventKeepsItsPlaceInTheFile() throws {
        let store = setup.makeStore()
        var changed = domain
        store.save(domain)
        store.save(noMeetings)
        (changed.title, changed.time) = ("Renew two domains", days("2027-01-25"))
        store.save(changed)
        let text = String(decoding: try #require(setup.storage.files["events.json"]), as: UTF8.self)
        let first = try #require(text.range(of: "Renew two domains")), second = try #require(text.range(of: "No meetings"))
        #expect(first.lowerBound < second.lowerBound && !text.contains("Renew the domain") && !text.contains("start"))
        #expect(store.list == ["2027-01-25 Renew two domains"])
    }

    @Test func aDeletedEventIsGone() {
        let store = setup.makeStore()
        store.save(noMeetings)
        store.save(domain)
        #expect(store.selected?.title == "Renew the domain")
        store.delete(domain.id)
        #expect(store.selected == nil && store.selection == nil)
        #expect(store.list == ["2027-01-20", "2027-01-21 No meetings", "2027-01-22 No meetings"] && setup.makeStore().list.count == 3)
    }

    /// Only the one that is deleted leaves the right side.
    @Test func deletingAnotherOneKeepsTheSelection() {
        let store = setup.makeStore()
        store.save(noMeetings)
        store.save(domain)
        store.delete(noMeetings.id)
        #expect(store.selected?.title == "Renew the domain" && store.selection == .event(.own(domain.id), on: day("2027-01-20")))
    }
}
