import Foundation
import Shared
import Testing
import TestSupport

@Suite struct ReminderRuleTests {
    private let lisbon = calendar()
    private let meeting = moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z")

    @Test(arguments: [
        (ReminderRule(0, .minutes, .before), "2027-01-14T16:00:00Z"), (.init(10, .minutes, .before), "2027-01-14T15:50:00Z"),
        (.init(1, .hours, .before), "2027-01-14T15:00:00Z"), (.init(1, .days, .before), "2027-01-13T16:00:00Z"),
        (.init(1, .weeks, .before), "2027-01-07T16:00:00Z"), (.init(1, .months, .before), "2026-12-14T16:00:00Z"),
        (.init(0, .minutes, .after), "2027-01-14T16:30:00Z"), (.init(30, .minutes, .after), "2027-01-14T17:00:00Z"),
        (.init(2, .hours, .after), "2027-01-14T18:30:00Z"),
        (.init(1, .days, .after), "2027-01-15T09:00:00Z"), (.init(1, .weeks, .after), "2027-01-21T09:00:00Z"),
        (.init(1, .months, .after), "2027-02-14T09:00:00Z"),
    ])
    func itCountsFromTheStartOrTheEnd(rule: ReminderRule, expected: String) {
        #expect(rule.date(for: meeting, in: lisbon) == at(expected))
    }

    /// As if it started and ended at 9:00.
    @Test(arguments: [
        (ReminderRule(0, .minutes, .before), "2027-01-14T09:00:00Z"), (.init(10, .minutes, .before), "2027-01-14T08:50:00Z"),
        (.init(1, .days, .before), "2027-01-13T09:00:00Z"), (.init(1, .months, .after), "2027-02-14T09:00:00Z"),
    ])
    func aWholeDayIsAtNine(rule: ReminderRule, expected: String) {
        #expect(rule.date(for: days("2027-01-14"), in: lisbon) == at(expected))
    }

    @Test func severalDaysCountFromTheFirstAndTheLast() {
        let time = days("2027-01-21", "2027-01-22")
        #expect(ReminderRule(1, .days, .before).date(for: time, in: lisbon) == at("2027-01-20T09:00:00Z"))
        #expect(ReminderRule(1, .days, .after).date(for: time, in: lisbon) == at("2027-01-23T09:00:00Z"))
        #expect(ReminderRule(0, .minutes, .after).date(for: time, in: lisbon) == at("2027-01-22T09:00:00Z"))
    }

    /// It isn't on 15 January any more, but its minutes count from midnight.
    @Test func anEventUntilMidnightIsOverThatDay() {
        let party = moments("2027-01-14T20:00:00Z", "2027-01-15T00:00:00Z")
        #expect(ReminderRule(1, .days, .after).date(for: party, in: lisbon) == at("2027-01-15T09:00:00Z"))
        #expect(ReminderRule(30, .minutes, .after).date(for: party, in: lisbon) == at("2027-01-15T00:30:00Z"))
    }

    @Test(arguments: [("2027-01-31", "2027-02-28T09:00:00Z"), ("2028-01-31", "2028-02-29T09:00:00Z")])
    func aMonthAfterTheLastDayOfAMonthIsAlsoTheLast(first: String, expected: String) {
        #expect(ReminderRule(1, .months, .after).date(for: days(first), in: lisbon) == at(expected))
    }

    /// The clocks in Lisbon change on 28 March 2027. That day at 10:00 is 9:00 in UTC.
    @Test func aDayKeepsTheClockAndHoursAreExact() {
        let time = moments("2027-03-28T09:00:00Z", "2027-03-28T10:00:00Z")
        #expect(ReminderRule(1, .days, .before).date(for: time, in: lisbon) == at("2027-03-27T10:00:00Z"))
        #expect(ReminderRule(24, .hours, .before).date(for: time, in: lisbon) == at("2027-03-27T09:00:00Z"))
    }

    @Test func nineIsThatOfTheMac() {
        #expect(ReminderRule(0, .minutes, .before).date(for: days("2027-01-14"), in: calendar(in: "Asia/Tokyo")) == at("2027-01-14T00:00:00Z"))
        #expect(ReminderRule(1, .days, .after).date(for: meeting, in: calendar(in: "Asia/Tokyo")) == at("2027-01-16T00:00:00Z"))
    }

    /// Otherwise a month would have another length there.
    @Test func aMacWithAnotherCalendarCountsTheSame() {
        var islamic = Calendar(identifier: .islamicUmmAlQura)
        islamic.timeZone = lisbon.timeZone
        #expect(ReminderRule(1, .months, .after).date(for: meeting, in: islamic) == at("2027-02-14T09:00:00Z"))
        #expect(ReminderRule(1, .months, .before).date(for: meeting, in: islamic) == at("2026-12-14T16:00:00Z"))
    }

    /// macOS and the files keep no more.
    @Test func itComesAtAWholeSecond() {
        let time = EventTime.moments(at("2027-01-14T16:00:00Z").addingTimeInterval(0.7), to: at("2027-01-14T16:30:00Z"))
        #expect(ReminderRule(10, .minutes, .before).date(for: time, in: lisbon) == at("2027-01-14T15:50:00Z"))
    }

    // MARK: Words

    @Test(arguments: [
        (ReminderRule(0, .minutes, .before), "When it starts", "When It Starts"), (.init(0, .minutes, .after), "When it ends", "When It Ends"),
        (.init(1, .hours, .before), "1 hour before", "1 Hour Before"), (.init(10, .minutes, .before), "10 minutes before", "10 Minutes Before"),
        (.init(3, .weeks, .after), "3 weeks after", "3 Weeks After"), (.init(1, .months, .after), "1 month after", "1 Month After"),
    ])
    func aRuleHasItsWords(rule: ReminderRule, title: String, inMenus: String) {
        #expect(rule.title(for: meeting) == title && rule.menuTitle(for: meeting) == inMenus)
    }

    @Test func aWholeDayHasOtherWords() {
        let start = ReminderRule(0, .minutes, .before), end = ReminderRule(0, .minutes, .after)
        let day = days("2027-01-14"), both = days("2027-01-21", "2027-01-22")
        #expect([start, end].map { $0.title(for: day) } == ["On the day", "On the day"] && start.menuTitle(for: day) == "On the Day")
        #expect([start, end].map { $0.title(for: both) } == ["On the first day", "On the last day"])
        #expect([start, end].map { $0.menuTitle(for: both) } == ["On the First Day", "On the Last Day"])
        #expect(ReminderRule(1, .days, .before).title(for: day) == "1 day before")
    }

    @Test func noDaysAreNoMinutes() {
        #expect(ReminderRule(0, .days, .before) == ReminderRule(0, .minutes, .before))
        #expect(ReminderRule(0, .months, .after) == ReminderRule(0, .minutes, .after))
    }

    @Test func theMenuOffersWhatFits() {
        #expect(ReminderRule.offered(for: meeting).map { $0.menuTitle(for: meeting) } == [
            "When It Starts", "10 Minutes Before", "1 Hour Before", "1 Day Before", "1 Week Before", "1 Day After", "1 Week After", "1 Month After",
        ])
        let day = days("2027-01-14")
        #expect(ReminderRule.offered(for: day).map { $0.menuTitle(for: day) } == [
            "On the Day", "1 Day Before", "1 Week Before", "1 Day After", "1 Week After", "1 Month After",
        ])
    }
}

@Suite struct EventSubjectTests {
    private let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!

    private func subject(planned: EventStart, repeats: Bool, time: EventTime = days("2027-01-14")) -> ReminderSubject {
        let home = ReminderSubject.Event.Mac.Home(id: "home-1", name: "Home", account: "iCloud")
        let mac = ReminderSubject.Event.Mac(id: "A", planned: planned, repeats: repeats, calendar: home, isOnlyOfDay: true, isOnlyOfWeek: true)
        return ReminderSubject(event: .init(mac: mac, time: time), title: "Team lunch")
    }

    /// Each day of a repeating event has reminders of its own. The start in the series stays when only this day moves.
    @Test func anEventHasAnIDThatNothingElseCanHave() {
        let own = ReminderSubject(event: .init(own: id, time: days("2027-01-14")), title: "Renew the domain")
        #expect(own.id == "event:6F9619FF-8B86-D011-B42D-00C04FC964FF" && own.id == ReminderSubject.id(ofEvent: id))
        #expect(own.name == "Renew the domain" && own.url == nil && own.kind == .event(own.event!))
        #expect(subject(planned: .day(day("2027-01-14")), repeats: false).id == "event:A")
        #expect(subject(planned: .day(day("2027-01-14")), repeats: true).id == "event:A 2027-01-14")
        #expect(subject(planned: .moment(at("2027-01-14T16:00:00Z")), repeats: true).id == "event:A 2027-01-14T16:00:00Z")
    }

    /// In a file, a moment is text. In a notification that waits in macOS, it is a number.
    @Test(arguments: [EventStart.day(day("2027-01-14")), .moment(at("2027-01-14T16:00:00Z"))])
    func itComesBackFromAFileAndFromANotification(planned: EventStart) throws {
        for time in [days("2027-01-14", "2027-01-15"), moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z")] {
            let subject = subject(planned: planned, repeats: true, time: time), encoder = JSONEncoder(), decoder = JSONDecoder()
            #expect(try decoder.decode(ReminderSubject.self, from: encoder.encode(subject)) == subject)
            (encoder.dateEncodingStrategy, decoder.dateDecodingStrategy) = (.iso8601, .iso8601)
            #expect(try decoder.decode(ReminderSubject.self, from: encoder.encode(subject)) == subject)
        }
    }
}
