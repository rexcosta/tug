import Foundation
import Shared
import Testing
@testable import ComputerFeature

/// Reads this Mac, and changes nothing:
/// LIVE_COMPUTER=1 swift test --filter LiveComputerTests
/// It prints numbers and no names.
@Suite(.timeLimit(.minutes(2))) struct LiveComputerTests {
    static let isOn = ProcessInfo.processInfo.environment["LIVE_COMPUTER"] != nil

    @Test(.enabled(if: isOn)) func thisMacGivesRowsThatAddUp() async throws {
        let computer = LiveComputer()
        let before = await computer.reading()
        try await Task.sleep(for: .seconds(2))
        var now = before
        let took = await ContinuousClock().measure { now = await computer.reading() }
        let own = now.programs.filter(\.isOwn)
        let numbers = try #require(MacNumbers(now, before: before))
        let rows = now.rows(before: before)
        print("programs: \(now.programs.count), of the person: \(own.count), Dock apps: \(now.dockApps.count), rows: \(rows.count), one reading: \(took)")
        print("busy: \(shareText(numbers.processor)), in use: \(memoryText(numbers.memoryInUse)) of \(memoryText(numbers.memory)), responsible known for \(own.count { $0.responsible != nil })")
        #expect(now.programs.count > 100 && own.count > 20 && now.dockApps.count > 0)
        #expect(own.allSatisfy { $0.memory != nil && $0.processorTime != nil && !$0.path.isEmpty })
        #expect(now.programs.filter { !$0.isOwn }.allSatisfy { $0.memory == nil })
        #expect(numbers.memory > 0 && numbers.memoryInUse > 0 && numbers.memoryInUse < numbers.memory && numbers.cores > 0)
        let busy = try #require(numbers.processor)
        #expect(busy > 0 && busy <= 100)
        // The shares of the rows add up to the share at the top, unless the person's programs alone are more.
        let system = try #require(rows.first { $0.id == .system })
        #expect(system.memory == now.machine?.wired)
        if (system.processor ?? 0) > 0 { #expect(abs(rows.reduce(0) { $0 + ($1.processor ?? 0) } - busy) < 0.001) }
        #expect(rows.allSatisfy { ($0.processor ?? 0) >= 0 && ($0.processor ?? 0) <= 100 })
        #expect(now.at - before.at > 1.5 && now.at - before.at < 10)
    }

    @Test(.enabled(if: isOn)) func theRestOfThisMacAnswers() async throws {
        let computer = LiveComputer()
        let mac = await computer.mac()
        let found = await computer.disk()
        let disk = try #require(found)
        let lines = try await computer.psLines()
        print("cores: \(mac.cores), model known: \(mac.model != nil), disk: \(fileSize(disk.free)) of \(fileSize(disk.total)), lines of ps: \(lines.count)")
        #expect(mac.cores > 0 && mac.memory > 0 && !mac.chip.isEmpty && !mac.chip.hasPrefix("Apple"))
        #expect(disk.total > 0 && disk.free > 0 && disk.free < disk.total && !disk.name.isEmpty)
        #expect(lines.count > 100 && lines[1] != nil)
    }

    @Test(.enabled(if: isOn)) func dockerAnswersOrIsNotThere() async {
        let answer = await LiveComputer().docker()
        switch answer {
        case .missing: print("docker: not on this Mac")
        case .elsewhere: print("docker: works with another machine")
        case .stopped: print("docker: gave no answer")
        case .running(let found):
            print("docker: \(found.count) containers, \(found.count { $0.memory != nil }) with memory, \(found.count { $0.image != nil }) with an image")
            #expect(found.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty })
        }
    }
}
