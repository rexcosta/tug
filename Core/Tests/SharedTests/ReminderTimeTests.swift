import Foundation
import Shared
import Testing
import TestSupport

private let berlin: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

/// Clocks in Berlin go back one hour on 25 October 2026, so 24 October has 24 hours and the next day 25.
@Suite struct ReminderTimeTests {
    @Test(arguments: [
        (ReminderPreset.in30Minutes, "2026-10-24T13:30:00+02:00"), (.in1Hour, "2026-10-24T14:00:00+02:00"),
        (.in3Hours, "2026-10-24T16:00:00+02:00"), (.tomorrowMorning, "2026-10-25T09:00:00+01:00"),
        (.in3Days, "2026-10-27T13:00:00+01:00"),
    ])
    func aPresetKeepsTheClockTimeAcrossDays(preset: ReminderPreset, expected: String) {
        #expect(preset.date(from: at("2026-10-24T13:00:00+02:00"), calendar: berlin) == at(expected))
    }

    @Test func tomorrowIsTheNextCalendarDayAlsoAfterMidnight() {
        #expect(ReminderPreset.tomorrowMorning.date(from: at("2026-10-07T00:30:00+02:00"), calendar: berlin) == at("2026-10-08T09:00:00+02:00"))
    }

    /// A widget shows it next to a time without a day. In many countries, one was "09:05" and the other one "9:05".
    @Test func aTimeWithADayLooksLikeOneWithoutADay() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 5))!
        #expect(reminderTime(date).hasSuffix(" at \(clockTime(date))"))
    }

    @Test(arguments: [
        (ReminderUnit.minutes, 45, "2026-10-24T13:45:00+02:00"), (.hours, 24, "2026-10-25T12:00:00+01:00"), (.days, 1, "2026-10-25T13:00:00+01:00"),
    ])
    func aTypedTimeCountsHoursAndDaysApart(unit: ReminderUnit, amount: Int, expected: String) {
        #expect(unit.date(amount, from: at("2026-10-24T13:00:00+02:00"), calendar: berlin) == at(expected))
    }
}
