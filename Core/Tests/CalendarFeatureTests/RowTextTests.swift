import Foundation
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

@Suite struct RowTextTests {
    private let text = EventText(today: day("2027-01-14"), calendar: calendar())

    @Test func aRowSaysUntilWhen() {
        func until(_ time: EventTime) -> [String?] {
            dayRows(of: [event("Dentist", time)], from: day("2027-01-14"), count: 5, in: calendar()).flatMap { $0.rows.map(text.until) }
        }
        #expect(until(moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z")) == ["until 16:30"])
        #expect(until(moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z")) == ["until 15 January", "until 02:00"])
        #expect(until(moments("2027-01-14T22:00:00Z", "2027-01-16T02:00:00Z")) == ["until 16 January", nil, "until 02:00"])
        #expect(until(moments("2027-01-14T10:00:00Z", "2027-01-14T10:00:00Z")) == [nil])
        #expect(until(days("2027-01-14", "2027-01-15")) == [nil, nil])
    }

    @Test func eachAccessHasItsLine() {
        #expect(AccessLine(.full) == nil)
        #expect(AccessLine(.notAsked)?.text == "Tug can show the events of your Calendar app here, and never changes them.")
        #expect(AccessLine(.notAsked)?.button == "Allow Access…" && AccessLine(.refused)?.button == "Open System Settings")
        #expect(AccessLine(.refused)?.text == "Tug can’t see your Calendar events." && AccessLine(.restricted)?.text == AccessLine(.refused)?.text)
        #expect(AccessLine(.restricted)?.button == nil)
    }
}
