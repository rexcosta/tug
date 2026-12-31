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
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let files = try FileManager.default.subpathsOfDirectory(atPath: sources.path).filter { $0.hasSuffix(".swift") }
        let texts = try files.map { ($0, try String(contentsOf: sources.appending(path: $0), encoding: .utf8)) }
        #expect(texts.filter { $0.1.contains("import EventKit") }.map(\.0) == ["CalendarFeature/EventKitCalendar.swift"])

        let code = texts.filter { $0.0 == "CalendarFeature/EventKitCalendar.swift" }.map(\.1).joined()
        let writing = [".save(", ".remove(", ".commit(", ".saveCalendar(", ".removeCalendar(", ".requestWriteOnlyAccess", "EKEvent(", "EKCalendar("]
        #expect(writing.filter { code.contains($0) } == [])
    }

    private func event(_ start: String, _ end: String, _ change: (EKEvent) -> Void = { _ in }) throws -> MacEvent {
        let event = EKEvent(eventStore: store), calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = "Work"
        calendar.cgColor = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        (event.calendar, event.title, event.startDate, event.endDate) = (calendar, "Dentist", at(start), at(end))
        change(event)
        return try #require(MacEvent(event, in: CalendarFeatureTests.calendar()))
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

    @Test func aWholeDayHasNoTimes() throws {
        #expect(try event("2027-01-14T00:00:00Z", "2027-01-15T23:59:59Z") { $0.isAllDay = true }.time == days("2027-01-14", "2027-01-15"))
    }

    @Test func aSeriesRepeats() throws {
        let weekly = EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        #expect(try event("2027-01-14T11:00:00Z", "2027-01-14T11:45:00Z") { $0.recurrenceRules = [weekly] }.repeats)
    }
}
