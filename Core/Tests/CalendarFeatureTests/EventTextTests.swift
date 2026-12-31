import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

/// The dates are as macOS writes them for English in the United Kingdom.
@Suite struct EventTextTests {
    private let text = EventText(today: day("2027-01-14"), calendar: calendar())

    @Test(arguments: [
        ("2027-01-14", "Today, Thursday 14 January"), ("2027-01-15", "Tomorrow, Friday 15 January"), ("2027-01-16", "Saturday 16 January"),
        ("2027-01-13", "Wednesday 13 January"), ("2028-01-14", "Friday, 14 January 2028"),
    ])
    func aDayHasItsName(date: String, name: String) {
        #expect(text.header(of: day(date)) == name)
    }

    @Test(arguments: [
        (moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"), "Today, 16:00 – 16:30"),
        (moments("2027-01-14T10:00:00Z", "2027-01-14T10:00:00Z"), "Today, 10:00"),
        (moments("2027-01-14T22:00:00Z", "2027-01-15T00:00:00Z"), "Today, 22:00 – 00:00"),
        (moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z"), "14 January 22:00 – 15 January 02:00"),
        // It isn't on 16 January, but that is when it ends.
        (moments("2027-01-14T10:00:00Z", "2027-01-16T00:00:00Z"), "14 January 10:00 – 16 January 00:00"),
        (moments("2027-01-20T09:00:00Z", "2027-01-20T09:30:00Z"), "Wednesday 20 January, 09:00 – 09:30"),
        (days("2027-01-14"), "Today, all day"), (days("2027-01-15"), "Tomorrow, all day"), (days("2027-01-20"), "Wednesday 20 January, all day"),
        (days("2027-01-21", "2027-01-22"), "21 January – 22 January, all day"),
        (days("2026-12-31", "2027-01-01"), "31 December 2026 – 1 January, all day"),
    ])
    func anEventSaysWhenItIs(time: EventTime, words: String) {
        #expect(text.when(time) == words)
    }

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

    /// All rows give the time the room of the longest one. On this day, the clocks skip an hour.
    @Test(arguments: ["en_GB", "en_US"]) func theLongestTimeFits(language: String) {
        var lisbon = calendar()
        lisbon.locale = Locale(identifier: language)
        let text = EventText(today: day("2027-03-28"), calendar: lisbon), start = day("2027-03-28").start(in: lisbon)
        #expect((0..<24).allSatisfy { text.clock(start.addingTimeInterval(Double($0) * 3600)).count <= text.longestClock.count })
    }

    @Test func eachAccessHasItsLine() {
        #expect(AccessLine(.full) == nil)
        #expect(AccessLine(.notAsked)?.text == "Tug can show the events of your Calendar app here, and never changes them.")
        #expect(AccessLine(.notAsked)?.button == "Allow Access…" && AccessLine(.refused)?.button == "Open System Settings")
        #expect(AccessLine(.refused)?.text == "Tug can’t see your Calendar events." && AccessLine(.restricted)?.text == AccessLine(.refused)?.text)
        #expect(AccessLine(.restricted)?.button == nil)
    }
}
