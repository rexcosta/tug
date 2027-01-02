import Foundation
import Testing
@testable import ComputerFeature

@Suite struct NumbersTests {
    @Test func memoryInUseIsAppAndWiredAndCompressed() {
        let numbers = MacNumbers(reading([], machine: machine(app: 20 * GB, wired: 4 * GB, compressed: 2 * GB)), before: nil)
        #expect(numbers?.memoryInUse == 26 * GB && numbers?.memoryFree == 10 * GB && numbers?.memory == 36 * GB)
        #expect(numbers?.processor == nil && numbers?.cores == 14)
    }

    @Test func freeMemoryIsNeverUnderZero() {
        #expect(MacNumbers(reading([], machine: machine(app: 40 * GB)), before: nil)?.memoryFree == 0)
    }

    @Test(arguments: [(MemoryPressure.normal, Meter.Level.normal, nil), (.warning, .warning, "Getting short"), (.critical, .critical, "Nearly out")])
    func theMemoryHasALevelInColorAndInWords(_ pressure: MemoryPressure, _ level: Meter.Level, _ words: String?) {
        let mac = Machine(
            memory: 32 * GB, appMemory: 16 * GB, wired: 4 * GB, compressed: 2 * GB, swapUsed: 0, pressure: pressure, busyTicks: 0, idleTicks: 0,
            cores: 10
        )
        let numbers = MacNumbers(reading([], machine: mac), before: nil)
        #expect(numbers?.memoryLevel == level && numbers?.memoryAlert == words && numbers?.memoryShare == 22.0 / 32)
    }

    @Test func aReadingWithoutTheMachineHasNoNumbers() {
        #expect(MacNumbers(reading([], machine: nil), before: nil) == nil)
    }

    /// Of 2,800 ticks, 1,400 were busy.
    @Test func theBusyShareIsBetweenTwoReadings() {
        let before = reading(at: 0, [], machine: machine(busy: 10_000, idle: 50_000))
        let now = reading(at: 2, [], machine: machine(busy: 11_400, idle: 51_400))
        #expect(MacNumbers(now, before: before)?.processor == 50)
    }

    /// Review Focus 2.
    @Test func ticksThatStandStillOrGoBackGiveNoShare() {
        let before = reading(at: 0, [], machine: machine(busy: 10_000, idle: 50_000))
        #expect(MacNumbers(reading(at: 2, [], machine: machine(busy: 10_000, idle: 50_000)), before: before)?.processor == nil)
        #expect(MacNumbers(reading(at: 2, [], machine: machine(busy: 9_000, idle: 51_000)), before: before)?.processor == nil)
        #expect(MacNumbers(reading(at: 2, [], machine: machine(busy: 11_000, idle: 49_000)), before: before)?.processor == nil)
        #expect(MacNumbers(reading(at: 2, [], machine: machine(busy: 11_000, idle: 51_000)), before: reading(at: 0, [], machine: nil))?.processor == nil)
    }

    @Test func oneWholeCoreOf14Is7Point1() throws {
        let share = try #require(processorShare(now: program(7, "/usr/bin/yes", time: 12), before: program(7, "/usr/bin/yes", time: 10), seconds: 2, cores: 14))
        #expect(abs(share - 100.0 / 14) < 0.000_001)
    }

    /// Review Focus 2.
    @Test func aProgramHasNoShareWithoutTwoGoodTimes() {
        let now = program(7, "/usr/bin/yes", time: 12)
        #expect(processorShare(now: now, before: nil, seconds: 2, cores: 14) == nil)
        #expect(processorShare(now: now, before: program(7, "/usr/bin/yes", time: 13), seconds: 2, cores: 14) == nil)
        #expect(processorShare(now: now, before: program(7, "/usr/bin/yes", time: 10), seconds: 0, cores: 14) == nil)
        #expect(processorShare(now: now, before: program(7, "/usr/bin/yes", time: 10), seconds: 2, cores: 0) == nil)
        #expect(processorShare(now: program(7, "/sbin/launchd", own: false), before: program(7, "/sbin/launchd", own: false), seconds: 2, cores: 14) == nil)
    }

    @Test func memoryIsWrittenAsActivityMonitorDoes() {
        #expect(memoryText(640 * MB, locale: english) == "640 MB" && memoryText(0, locale: english) == "0 MB")
        #expect(memoryText(999 * MB, locale: english) == "999 MB" && memoryText(1000 * MB, locale: english) == "1.0 GB")
        #expect(memoryText(5939 * MB, locale: english) == "5.8 GB" && memoryText(36 * GB, locale: english) == "36.0 GB")
        #expect(memoryText(5939 * MB, locale: Locale(identifier: "pt_PT")) == "5,8 GB")
    }

    @Test func aPartOfTheMemoryIsWrittenWithAllOfIt() {
        #expect(memoryText(9830 * MB, of: 32 * GB, locale: english) == "9.6 of 32 GB")
        #expect(memoryText(410 * MB, of: 8 * GB, locale: english) == "0.4 of 8 GB")
    }

    @Test func aShareHasOneDecimal() {
        #expect(shareText(19.64, locale: english) == "19.6%" && shareText(0.04, locale: english) == "0.0%" && shareText(100, locale: english) == "100.0%")
        #expect(shareText(nil, locale: english) == "–")
    }
}
