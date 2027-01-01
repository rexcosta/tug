import Foundation
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

/// Number 1 is `.work`.
private func work(_ number: Int, _ name: String = "Work") -> MacCalendarInfo {
    MacCalendarInfo(id: "work-\(number)", name: name, account: "Example Mail", color: .blue)
}

@MainActor @Suite struct HiddenCalendarTests {
    private let setup = CalendarSetup()

    init() {
        setup.mac.events = [macEvent("Team standup"), macEvent("Swimming", days("2027-01-14"), in: .home)]
    }

    @Test func aHiddenCalendarStaysHidden() async {
        let store = await setup.openStore()
        #expect(store.list == ["2027-01-14 Swimming", "2027-01-14 Team standup"] && !store.isHidden(.work))
        store.hide(true, .work)
        #expect(store.list == ["2027-01-14 Swimming"] && store.isHidden(.work) && !store.isHidden(.home))
        #expect(await setup.openStore().list == ["2027-01-14 Swimming"])
        store.hide(false, .work)
        #expect(await setup.openStore().list == ["2027-01-14 Swimming", "2027-01-14 Team standup"])
    }

    @Test func whatIsHiddenIsInTheFile() async {
        let store = await setup.openStore()
        store.hide(true, .work)
        setup.mac.calendars = [work(2), .home]
        await store.read()
        store.hide(true, .home)
        await store.read()
        store.hidesOwn = true
        #expect(setup.storage.files["calendar.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "hidden" : [
                {
                  "account" : "Example Mail",
                  "id" : "work-1",
                  "name" : "Work",
                  "newIDs" : [
                    "work-2"
                  ],
                  "others" : [
                    "home-1"
                  ]
                },
                {
                  "account" : "iCloud",
                  "id" : "home-1",
                  "name" : "Home",
                  "others" : [
                    "work-2"
                  ]
                }
              ],
              "hidesOwn" : true,
              "showsReminders" : true
            }
            """)
    }

    /// The Mac gives a calendar another ID after a full sync.
    @Test func itStaysHiddenWithAnotherID() async {
        await setup.openStore().hide(true, .work)
        let again = MacCalendarInfo(id: "work-2", name: "Work", account: "Example Mail", color: .blue)
        let elsewhere = MacCalendarInfo(id: "work-3", name: "Work", account: "iCloud", color: .orange)
        let new = MacCalendarInfo(id: "new-1", name: "Travel", account: "Example Mail", color: .pink)
        setup.mac.calendars = [again, elsewhere, new]
        setup.mac.events = [macEvent("Hidden", in: again), macEvent("Other account", in: elsewhere), macEvent("Trip", in: new)]
        let store = await setup.openStore()
        #expect(store.list == ["2027-01-14 Other account", "2027-01-14 Trip"])
        store.hide(false, again)
        #expect(store.list.contains("2027-01-14 Hidden") && !store.isHidden(again))
    }

    /// The person gives it another name, then it gets another ID, and so on. Tug reads in between.
    @Test func itStaysHiddenWhateverChangesNext() async {
        let store = await setup.openStore()
        store.hide(true, .holidays)
        store.hide(true, .work)
        for now in [work(1, "Office"), work(2, "Office"), work(2, "Team"), work(3, "Team"), work(3, "Crew"), work(4, "Crew")] {
            setup.mac.calendars = [now, .home]
            setup.mac.events = [macEvent("Hidden", in: now), macEvent("Swimming", days("2027-01-14"), in: .home)]
            await store.read()
            #expect(store.isHidden(now) && store.list == ["2027-01-14 Swimming"])
            #expect(await setup.openStore().list == ["2027-01-14 Swimming"])
            // A reminder can still have it as it was at first.
            #expect(store.isHidden(.work))
        }
        // Its first name can be one of another calendar now.
        setup.mac.calendars = [work(4, "Crew"), work(5)]
        await store.read()
        #expect(store.isHidden(work(4, "Crew")) && !store.isHidden(work(5)))
    }

    /// Two with its name have new IDs, and nobody can say which one it was. They can also come one after the other, and Tug can start in between.
    @Test(arguments: [[[2, 3]], [[2], [2, 3]], [[3], [2, 3]], [[], [3], [2, 3]]], [false, true])
    func twoThatCanBeItAreHidden(readings: [[Int]], withAStart: Bool) async {
        setup.mac.calendars = [work(1), work(9)]
        var store = await setup.openStore()
        store.hide(true, work(1))
        for reading in readings {
            setup.mac.calendars = reading.map { work($0) }
            if withAStart { store = await setup.openStore() } else { await store.read() }
        }
        #expect(store.isHidden(work(2)) && store.isHidden(work(3)))
        // One of them gets another name and is away for a while. The other one gets another ID meanwhile.
        for reading in [[work(2, "Office"), work(3)], [work(4)], [work(2, "Office"), work(4)]] {
            setup.mac.calendars = reading
            await store.read()
            #expect(reading.allSatisfy(store.isHidden))
        }
        // Each can be shown alone.
        store.hide(false, work(4))
        #expect(store.isHidden(work(2, "Office")) && !store.isHidden(work(4)))
        #expect(await setup.openStore().isHidden(work(2, "Office")))
    }

    /// Such as while its account is off.
    @Test func itCanBeAwayForAWhile() async {
        let store = await setup.openStore()
        store.hide(true, .work)
        setup.mac.calendars = [.home]
        await store.read()
        setup.mac.calendars = [.work, .home]
        await store.read()
        #expect(store.isHidden(.work) && !store.isHidden(.home))
    }

    /// While the hidden one is away, Tug takes another one with its name for it. That is over when it is back.
    @Test func anotherOneIsHiddenOnlyMeanwhile() async {
        let store = await setup.openStore()
        store.hide(true, work(1))
        for (now, isHidden) in [(work(2), true), (work(2, "Office"), true), (work(1), true), (work(2, "Office"), false)] {
            setup.mac.calendars = [now]
            await store.read()
            #expect(store.isHidden(now) == isHidden)
        }
    }

    /// Number 2 was there next to the hidden number 1. So it can't be that one with a new ID, also when Tug starts in between.
    @Test(arguments: [
        // Both have one name, and the hidden one is away.
        [[work(1), work(2)], [work(2)], [work(1), work(2)]],
        [[work(1), work(2)], [work(1)], [], [work(2)]],
        // Meanwhile, the other one gets another name. Then the hidden one is back with a new ID.
        [[work(1), work(2)], [work(2, "Office")], [work(3), work(2, "Office")], [work(3), work(2)]],
        // The hidden one takes the name of the other one.
        [[work(1), work(2, "Office")], [work(1, "Office"), work(2, "Office")], [work(2, "Office")]],
        [[work(1), work(2, "Office")], [work(3), work(2, "Office")], [work(3, "Office"), work(2, "Office")]],
        // The other one has its name for a while.
        [[work(1), work(2, "Office")], [work(2)], [work(2, "Office")]],
    ], [false, true])
    func theOtherOneIsNeverHidden(readings: [[MacCalendarInfo]], withAStart: Bool) async {
        setup.mac.calendars = readings[0]
        var store = await setup.openStore()
        store.hide(true, work(1))
        for reading in readings.dropFirst() {
            setup.mac.calendars = reading
            if withAStart { store = await setup.openStore() } else { await store.read() }
            #expect(reading.allSatisfy { store.isHidden($0) == ($0.id != "work-2") })
        }
    }

    /// The name counts only when the hidden one isn't there any more.
    @Test func twoWithOneNameAreApart() async {
        let other = MacCalendarInfo(id: "work-2", name: "Work", account: "Example Mail", color: .orange)
        setup.mac.calendars = [.work, other]
        setup.mac.events = [macEvent("Hidden"), macEvent("Shown", in: other)]
        let store = await setup.openStore()
        store.hide(true, .work)
        #expect(store.isHidden(.work) && !store.isHidden(other) && store.list == ["2027-01-14 Shown"])
    }

    @Test func hiddenOwnEventsComeBack() async {
        let store = await setup.openStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14"))
        store.save(dentist)
        store.hidesOwn = true
        #expect(store.list == ["2027-01-14 Swimming", "2027-01-14 Team standup"] && setup.makeStore().hidesOwn)
        store.save(dentist)
        #expect(!store.hidesOwn && store.list.contains("2027-01-14 Dentist") && !setup.makeStore().hidesOwn)
    }

    /// Hiding it changes only the list and the month.
    @Test func aHiddenEventCanStaySelected() async throws {
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.last).event.id, on: day("2027-01-14"))
        store.hide(true, .work)
        #expect(store.selected?.title == "Team standup")
    }

    @Test func aDamagedFileIsSetAside() async {
        setup.storage.write(Data("{".utf8), to: "calendar.json")
        #expect(await setup.openStore().list.count == 2 && setup.storage.setAside == ["calendar.json"])
    }

    @Test func calendarsComeByAccount() async {
        let zoo = MacCalendarInfo(id: "zoo-1", name: "Zoo", account: "Example Mail", color: .pink)
        setup.mac.calendars = [zoo, .holidays, .home, .work]
        #expect(await setup.openStore().calendars == [.work, zoo, .home, .holidays])
    }

    /// One for each calendar, always in the same order, also when it has several events that day. The month also shows days of the ones next to it.
    @Test func theMonthHasMarks() async {
        setup.mac.events = [
            macEvent("Team standup"), macEvent("Design review"), macEvent("Swimming", days("2027-01-14", "2027-01-15"), in: .home),
            macEvent("New Year’s Eve", days("2026-12-31"), in: .home), macEvent("February", days("2027-02-01")),
        ]
        let store = await setup.openStore()
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-15")))
        let marks = store.marks(with: [])
        #expect(marks[day("2027-01-14")] == DayMarks(calendars: [.work, .home], hasOwn: false, count: 3))
        #expect(marks[day("2027-01-15")] == DayMarks(calendars: [.home], hasOwn: true, count: 2))
        #expect(marks[day("2026-12-31")]?.count == 1 && marks[day("2027-02-01")] == nil && marks[day("2027-01-16")] == nil)
        store.hide(true, .home)
        #expect(store.marks(with: [])[day("2027-01-14")] == DayMarks(calendars: [.work], hasOwn: false, count: 2))
        #expect(store.marks(with: [])[day("2026-12-31")] == nil)
    }
}
