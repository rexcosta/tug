import EventKit
import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

/// What these tests make is only in memory, and needs no access: they save nothing, and read nothing of the Calendar app.
@Suite struct EventKitTests {
    private let store = EKEventStore()

    /// macOS has no access that only reads. So this test keeps Tug from writing: nothing there changes an event or a calendar.
    @Test func onlyOneFileKnowsEventKit() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardizedFileURL
        let files = try ["App", "Core/Sources"].flatMap { folder in
            try FileManager.default.subpathsOfDirectory(atPath: project.appending(path: folder).path).map { "\(folder)/\($0)" }
        }.filter { $0.hasSuffix(".swift") }
        let texts = try files.map { ($0, try String(contentsOf: project.appending(path: $0), encoding: .utf8)) }
        #expect(texts.count > 100 && texts.contains { $0.0 == "App/TugApp.swift" })
        #expect(texts.filter { $0.1.contains("EventKit\n") || $0.1.contains("EKEvent") }.map(\.0) == ["Core/Sources/CalendarFeature/EventKitCalendar.swift"])

        // All that Tug asks of it. A new one has to be looked at here: does it only read?
        let code = texts.filter { $0.0.hasSuffix("/EventKitCalendar.swift") }.map(\.1).joined()
        let calls = Set(code.matches(of: /\b(?:store|EKEventStore(?:\(\))?)\??\.(\w+)/).map { String($0.1) })
        #expect(calls == ["authorizationStatus", "requestFullAccessToEvents", "calendars", "events", "predicateForEvents", "refreshSourcesIfNecessary"])
        #expect(["EKEvent(", "EKCalendar(", "EKReminder("].filter { code.contains($0) } == [])
    }

    private func event(_ start: String, _ end: String, as kind: EKEvent.Type = EKEvent.self, _ change: (EKEvent) -> Void = { _ in }) throws -> MacEvent {
        let event = kind.init(eventStore: store), calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = "Work"
        calendar.cgColor = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        (event.calendar, event.title, event.startDate, event.endDate) = (calendar, "Dentist", at(start), at(end))
        change(event)
        return try #require(MacEvent(event, in: TestSupport.calendar()))
    }

    @Test func anEventHasWhatShows() throws {
        let dentist = try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") { ($0.location, $0.notes) = ("Main Street 12", "Bring the card.") }
        #expect(dentist.title == "Dentist" && dentist.place == "Main Street 12" && dentist.notes == "Bring the card." && dentist.calendar.name == "Work")
        #expect(dentist.time == moments("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") && dentist.planned == at("2027-01-14T11:00:00Z"))
        #expect(!dentist.repeats && !dentist.id.isEmpty)
    }

    /// Such as a file from another app.
    @Test func anEventCanBeWithoutMuch() throws {
        let empty = try event("2027-01-14T11:00:00Z", "2027-01-14T11:00:00Z") { $0.title = nil }
        #expect(empty.title.isEmpty && empty.place == nil && empty.notes.isEmpty && empty.time == moments("2027-01-14T11:00:00Z", "2027-01-14T11:00:00Z"))
    }

    /// The ID of its server is the same on each Mac, but a server can leave it empty. All events without one would be the same event.
    @Test func itHasTheIDOfItsServerUnlessThatIsEmpty() throws {
        final class WithID: EKEvent { override var calendarItemExternalIdentifier: String! { "server-1" } }
        #expect(try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z", as: WithID.self).id == "server-1")

        final class WithoutID: EKEvent { override var calendarItemExternalIdentifier: String! { "" } }
        let first = try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z", as: WithoutID.self)
        let second = try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z", as: WithoutID.self)
        #expect(!first.id.isEmpty && !second.id.isEmpty && first.id != second.id)
    }

    /// The files keep no fractions. With one, an event would seem to have moved after each start of Tug.
    @Test func everyTimeIsAWholeSecond() throws {
        let event = try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") {
            ($0.startDate, $0.endDate) = ($0.startDate.addingTimeInterval(0.4), $0.endDate.addingTimeInterval(0.6))
        }
        #expect(event.time == moments("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") && event.planned == at("2027-01-14T11:00:00Z"))
    }

    @Test func aWholeDayHasNoTimes() throws {
        #expect(try event("2027-01-14T00:00:00Z", "2027-01-15T23:59:59Z") { $0.isAllDay = true }.time == days("2027-01-14", "2027-01-15"))
    }

    @Test func aSeriesRepeats() throws {
        let weekly = EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        #expect(try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") { $0.recurrenceRules = [weekly] }.repeats)
    }

    // MARK: What macOS says

    /// Instead of that of this Mac, where the real Calendar app could say something. It counts who listens.
    private final class Center: NotificationCenter, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var listeners: Int { lock.withLock { count } }

        override func addObserver(
            forName name: NSNotification.Name?, object: Any?, queue: OperationQueue?, using block: @escaping @Sendable (Notification) -> Void
        ) -> any NSObjectProtocol {
            lock.withLock { count += 1 }
            return super.addObserver(forName: name, object: object, queue: queue, using: block)
        }

        override func removeObserver(_ observer: Any) {
            lock.withLock { count -= 1 }
            super.removeObserver(observer)
        }
    }

    /// An account that syncs changes many events in a row, and Tug reads once for all of them. The first ones come before anybody takes them.
    /// Other notices of macOS are no change.
    @Test(arguments: [(Notification.Name.EKEventStoreChanged, 1), (.NSCalendarDayChanged, 0)])
    func manyChangesInARowAreOne(notice: Notification.Name, changed: Int) async {
        let center = Center(), changes = EventKitCalendar(center: center).changes()
        for _ in 1...50 { center.post(name: notice, object: nil) }
        // A cancelled task takes what is there, and doesn't wait for more.
        let taking = Task { await changes.reduce(0) { count, _ in count + 1 } }
        taking.cancel()
        let count = await taking.value
        #expect(count == changed)
    }

    @Test @MainActor func eachLaterChangeCountsToo() async throws {
        let center = Center(), changes = EventKitCalendar(center: center).changes()
        var count = 0
        let taking = Task { for await _ in changes { count += 1 } }
        for expected in 1...3 {
            center.post(name: .EKEventStoreChanged, object: nil)
            await until { count == expected }
            try #require(count == expected)
        }
        taking.cancel()
    }

    @Test func nobodyListensAfterTheEnd() async {
        let center = Center(), changes = EventKitCalendar(center: center).changes()
        #expect(center.listeners == 1)
        let taking = Task { for await _ in changes {} }
        taking.cancel()
        await taking.value
        #expect(center.listeners == 0)
    }
}
