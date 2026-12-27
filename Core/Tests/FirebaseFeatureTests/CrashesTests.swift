import Foundation
import Testing
import TestSupport
@testable import FirebaseFeature

@Suite struct CrashesTests {
    private func calendar(_ zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func starts(_ period: CrashPeriod, _ now: String, _ zone: String = "UTC") -> [String] {
        period.bars(until: at(now), calendar: calendar(zone)).map { $0.start.formatted(.iso8601) }
    }

    @Test func aWeekHasABarForEachDayAndEndsNow() {
        #expect(starts(.week, "2026-12-24T10:20:00Z") == [
            "2026-12-18T00:00:00Z", "2026-12-19T00:00:00Z", "2026-12-20T00:00:00Z", "2026-12-21T00:00:00Z", "2026-12-22T00:00:00Z",
            "2026-12-23T00:00:00Z", "2026-12-24T00:00:00Z",
        ])
        #expect(CrashPeriod.week.bars(until: at("2026-12-24T10:20:00Z"), calendar: calendar()).last?.end == at("2026-12-24T10:20:00Z"))
    }

    @Test func theLast24HoursHaveBarsOf3Hours() {
        #expect(starts(.day, "2026-12-24T10:20:00Z") == [
            "2026-12-23T11:00:00Z", "2026-12-23T14:00:00Z", "2026-12-23T17:00:00Z", "2026-12-23T20:00:00Z", "2026-12-23T23:00:00Z",
            "2026-12-24T02:00:00Z", "2026-12-24T05:00:00Z", "2026-12-24T08:00:00Z",
        ])
    }

    @Test func aMonthHasABarForEachDayAndAQuarterOneForEachWeek() {
        let month = starts(.month, "2026-12-24T10:20:00Z"), quarter = starts(.quarter, "2026-12-24T10:20:00Z")
        #expect(month.count == 30 && month.first == "2026-11-25T00:00:00Z" && month.last == "2026-12-24T00:00:00Z")
        #expect(quarter.count == 12 && quarter.first == "2026-10-02T00:00:00Z" && quarter.last == "2026-12-18T00:00:00Z")
    }

    /// `firebase` fails for a time without any time in it, such as a day that starts now.
    @Test func atMidnightTheLastBarIsTheDayThatEnded() {
        #expect(starts(.week, "2026-12-24T00:00:00Z").last == "2026-12-23T00:00:00Z")
        #expect(starts(.week, "2026-12-24T00:00:59Z").last == "2026-12-23T00:00:00Z")
        #expect(starts(.week, "2026-12-24T00:01:00Z").last == "2026-12-24T00:00:00Z")
        #expect(starts(.day, "2026-12-24T10:00:00Z").last == "2026-12-24T07:00:00Z")
    }

    /// The clocks go back on 25 October in Lisbon, and forward on 29 March.
    @Test func aDayHasItsOwnLengthWhenTheClocksChange() {
        func hours(_ now: String) -> [Double] {
            CrashPeriod.week.bars(until: at(now), calendar: calendar("Europe/Lisbon")).map { $0.duration / 3600 }
        }
        #expect(hours("2026-10-27T09:00:00Z") == [24, 24, 24, 24, 25, 24, 9])
        #expect(hours("2026-03-31T09:00:00Z") == [24, 24, 24, 24, 23, 24, 10])
    }

    @Test(arguments: CrashPeriod.allCases, ["UTC", "Europe/Lisbon", "Asia/Kolkata", "Australia/Lord_Howe", "America/Havana", "Pacific/Apia"])
    func theBarsTouchAndFirebaseTakesThem(_ period: CrashPeriod, _ zone: String) throws {
        for now in ["2026-12-24T10:20:30Z", "2026-11-01T05:00:00Z", "2026-03-08T05:01:00Z", "2026-10-25T00:59:59Z", "2026-04-05T15:00:00Z"].map(at) {
            let bars = period.bars(until: now, calendar: calendar(zone))
            let (first, last) = (try #require(bars.first), try #require(bars.last))
            #expect(bars.allSatisfy { $0.duration >= 60 })
            #expect(zip(bars, bars.dropFirst()).allSatisfy { $0.end == $1.start })
            // The end is the start of this minute, so that every report counts the same events.
            #expect((0..<60).contains(now.timeIntervalSince(last.end)))
            #expect(now.timeIntervalSince(first.start) < 90 * 24 * 3600)
        }
    }

    @Test func eachPlatformHasItsOwnKinds() {
        #expect(CrashKind.choices(for: .apple) == [.crashes, .nonFatals, .all])
        #expect(CrashKind.choices(for: .android) == [.crashes, .nonFatals, .anrs, .all])
        #expect(CrashKind.choices(for: .web) == [.all])
    }

    @Test(arguments: [
        (100, "100%"), (99.996, "99.99%"), (99.999999, "99.99%"), (99.99, "99.99%"), (97.5875836473036, "97.58%"), (99.8, "99.80%"), (99.29, "99.29%"), (64.1, "64.10%"),
        (0, "0.00%"),
    ])
    func anAppWithACrashNeverShows100Percent(_ percent: Double, _ text: String) {
        #expect(crashFreeText(percent, locale: Locale(identifier: "en_US")) == text)
    }

    /// An app that doesn't report its crashes must not look like one that never crashes.
    @Test func anAppIsSilentWhenFirebaseKnowsOfNoEventsAndNoPeople() {
        func summary(_ events: Int, _ crashFree: Double?) -> CrashSummary {
            CrashSummary(events: events, affectedUsers: 0, crashFreeUsers: crashFree, crashFreeSessions: crashFree)
        }
        #expect(summary(0, nil).isSilent && !summary(0, 100).isSilent && !summary(3, nil).isSilent)
    }

    /// A chart of its own accord also writes 2.5 crashes, or the same number twice.
    @Test(arguments: [
        (0, [0, 1]), (1, [0, 1]), (3, [0, 1, 2, 3]), (4, [0, 1, 2, 3, 4]), (5, [0, 2, 4, 6]), (9, [0, 5, 10]),
        (40, [0, 10, 20, 30, 40]), (105, [0, 50, 100, 150]), (1529, [0, 500, 1000, 1500, 2000]),
    ])
    func theAxisHasOnlyWholeNumbersAndRoomForTheHighestBar(_ most: Int, _ ticks: [Int]) {
        #expect(axisTicks(upTo: most) == ticks)
    }
}
