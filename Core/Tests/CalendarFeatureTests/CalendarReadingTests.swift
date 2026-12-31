import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

@MainActor @Suite(.timeLimit(.minutes(2))) struct CalendarReadingTests {
    private let setup = CalendarSetup()

    /// Until then, a day without events isn't free: nobody knows.
    @Test func untilTheFirstReadingItWaits() async {
        let gate = Gate(), store = setup.makeStore()
        setup.mac.events = [macEvent("Team standup")]
        setup.mac.beforeAnswer = { await gate.pass() }
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14")))
        #expect(store.isWaiting)
        let reading = Task { await store.read() }
        await gate.waitForArrival()
        #expect(store.isWaiting && store.list == ["2027-01-14 Dentist"])
        await gate.open()
        await reading.value
        #expect(!store.isWaiting && store.list == ["2027-01-14 Dentist", "2027-01-14 Team standup"])
    }

    @Test func whatShowsStaysWhileItReads() async {
        setup.mac.events = [macEvent("Team standup")]
        let store = await setup.openStore(), gate = Gate(), trigger = store.readTrigger
        setup.mac.events = [macEvent("Design review")]
        setup.mac.beforeAnswer = { await gate.pass() }
        store.refresh()
        #expect(store.readTrigger != trigger)
        let reading = Task { await store.read() }
        await gate.waitForArrival()
        #expect(!store.isWaiting && store.list == ["2027-01-14 Team standup"])
        await gate.open()
        await reading.value
        #expect(store.list == ["2027-01-14 Design review"])
        await until { setup.mac.syncs == 1 }
        #expect(setup.mac.syncs == 1)
    }

    /// The window starts another reading, and gives up the one that is still busy.
    @Test func anOldAnswerChangesNothing() async {
        let store = await setup.openStore(), gate = Gate()
        setup.mac.events = [macEvent("Old")]
        setup.mac.beforeAnswer = { await gate.pass() }
        let old = Task { await store.read() }
        await gate.waitForArrival()
        setup.mac.beforeAnswer = {}
        setup.mac.events = [macEvent("New")]
        old.cancel()
        await store.read()
        await gate.open()
        await old.value
        #expect(store.list == ["2027-01-14 New"])
    }

    /// An account that syncs changes many events in a row.
    @Test func manyChangesAreFewReadings() async {
        let store = await setup.openStore(), gate = Gate()
        var triggers = [store.readTrigger]
        let following = Task {
            await store.followChanges { _ in
                triggers.append(store.readTrigger)
                await gate.pass()
            }
        }
        await until { setup.mac.isFollowed }
        for number in 1...50 {
            setup.mac.events = [macEvent("Call \(number)")]
            setup.mac.change()
        }
        await gate.waitForArrival()
        setup.mac.stopChanges()
        await gate.open()
        await following.value
        // The one that Tug waits for, and one for all that came meanwhile.
        #expect(triggers.count <= 3 && store.readTrigger != triggers[0])
        await store.read()
        #expect(store.list == ["2027-01-14 Call 50"])
    }

    /// The Mac slept over midnight, or the window was closed then.
    @Test func openingTheWindowLooksAtTheDay() async {
        let store = setup.makeStore()
        setup.now = at("2027-01-15T08:00:00Z")
        let following = Task { await store.followChanges() }
        await until { setup.mac.isFollowed }
        #expect(store.today == day("2027-01-15") && store.chosenDay == day("2027-01-15"))
        setup.mac.stopChanges()
        await following.value
    }

    /// From two months before the chosen one to three months after it. From 28 March on, Lisbon has summer time.
    @Test func itReadsWhatShows() async {
        let store = await setup.openStore()
        #expect(setup.mac.reads == [at("2026-11-01T00:00:00Z")..<at("2027-04-30T23:00:00Z")])
        // The month is there already, but not all of the 60 days. And the other way round.
        for chosen in ["2027-03-20", "2026-09-10"] {
            store.choose(day(chosen))
            #expect(store.isWaiting)
        }
        store.choose(day("2027-05-20"))
        #expect(store.isWaiting)
        await store.read()
        #expect(setup.mac.reads.last == at("2027-03-01T00:00:00Z")..<at("2027-08-31T23:00:00Z") && !store.isWaiting)
    }

    /// Else the list would say that Tug reads after each click, for a moment.
    @Test func goingThroughTheDaysAndMonthsHasNoGaps() async {
        let store = await setup.openStore(), trigger = store.readTrigger
        for chosen in ["2027-01-01", "2027-01-31"] {
            store.choose(day(chosen))
            #expect(!store.isWaiting && store.readTrigger == trigger)
        }
        for months in [1, -2] {
            store.move(months: months)
            #expect(!store.isWaiting && store.readTrigger != trigger)
        }
    }

    /// Two accounts of one calendar can give the same event twice. Other days of a series are events of their own.
    @Test func twoWithOneIDShowOnce() async {
        let monday = moments("2027-01-18T09:30:00Z", "2027-01-18T09:45:00Z"), tuesday = moments("2027-01-19T09:30:00Z", "2027-01-19T09:45:00Z")
        setup.mac.events = [
            macEvent("Standup", monday, repeats: true), macEvent("Standup", monday, repeats: true), macEvent("Standup", tuesday, repeats: true),
            macEvent("Standup", monday, in: .home, repeats: true),
        ]
        let store = await setup.openStore()
        #expect(store.list == ["2027-01-14", "2027-01-18 Standup", "2027-01-18 Standup", "2027-01-19 Standup"])
        #expect(Set(store.days.flatMap { $0.rows.map(\.event.id) }).count == 3)
    }

    /// Tug reads only the months around the chosen day, and the right side shows an event of another one.
    @Test func theRightSideStaysWhenTheListIsMonthsAway() async throws {
        setup.mac.events = [macEvent("Team standup")]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        for months in [4, 4, -20] {
            store.move(months: months)
            await store.read()
            #expect(store.selected?.title == "Team standup")
        }

        // Tug sees that it is gone when it reads that day again. Then it stays gone.
        setup.mac.events = []
        for chosen in ["2027-01-14", "2027-07-14"] {
            store.choose(day(chosen))
            await store.read()
            #expect(store.selected == nil)
        }
    }

    /// Such as one that went away in the moment of the click. The right side showed another event until then.
    @Test func aRowThatIsGoneSelectsNothing() async throws {
        setup.mac.events = [macEvent("Team standup")]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        store.move(months: 6)
        await store.read()
        store.selection = .event(.own(UUID()), on: day("2027-07-14"))
        #expect(store.selected == nil)
    }

    @Test func aGoneEventIsNotSelected() async throws {
        setup.mac.events = [macEvent("Team standup"), macEvent("Design review")]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.last).event.id, on: day("2027-01-14"))
        #expect(store.selected?.title == "Team standup")
        setup.mac.events = [macEvent("Design review")]
        await store.read()
        #expect(store.selected == nil)
    }

    /// The other days of the series are other events.
    @Test func aGoneDayOfASeriesIsNotSelected() async throws {
        let friday = macEvent("Standup", moments("2027-01-15T09:30:00Z", "2027-01-15T09:45:00Z"), repeats: true)
        setup.mac.events = [macEvent("Standup", repeats: true), friday]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        #expect(store.selected != nil)
        setup.mac.events = [friday]
        await store.read()
        #expect(store.selected == nil)
    }

    /// An event that moves has another start. For one that doesn't repeat, that is still the same event.
    @Test func aMovedEventStaysSelected() async throws {
        setup.mac.events = [macEvent("Dentist", days("2027-01-14"), in: .home), macEvent("Dentist")]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.last).event.id, on: day("2027-01-14"))
        setup.mac.events = [macEvent("Dentist", days("2027-01-14"), in: .home), macEvent("Dentist", days("2027-01-20", "2027-01-21"))]
        await store.read()
        #expect(store.selected?.time == days("2027-01-20", "2027-01-21") && store.chosenDay == day("2027-01-14"))
        #expect(store.selection == .event(try #require(store.selected).id, on: day("2027-01-20")))
    }

    /// What an event of Calendar can be without.
    @Test func whatIsMissingHasAnOtherText() async throws {
        setup.mac.events = [macEvent(" ", id: "1", place: " ", notes: "\n"), macEvent("Zoo", place: "Main gate", notes: "Bring the tickets.")]
        let rows = try #require(await setup.openStore().days.first?.rows)
        #expect(rows.map(\.event.title) == ["New Event", "Zoo"] && rows.map(\.event.place) == [nil, "Main gate"])
        #expect(rows.map(\.event.notes) == ["", "Bring the tickets."] && rows.map(\.event.calendar) == [.work, .work])
    }
}
