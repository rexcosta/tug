import Foundation
import Shared
import Testing
@testable import ComputerFeature

/// Reads this Mac, and changes nothing:
/// LIVE_COMPUTER=1 swift test --filter LiveComputerTests
/// It prints numbers and no names. Three of its tests run small commands of the shell, to try the time limit of a command. Two of them
/// leave a `sleep` behind, which ends by itself within 30 seconds.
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

    /// The limit was one request to end. A program that goes on after it held Tug until it ended by itself.
    @Test(.enabled(if: isOn)) func aProgramThatGoesOnAfterTheLimitIsEnded() {
        var result: Result<String, ComputerError> = .success("")
        let took = ContinuousClock().measure {
            do throws(ComputerError) {
                result = .success(try LiveComputer.output(of: "/bin/sh", ["-c", "trap '' TERM; sleep 30"], environment: nil, atMost: 1))
            } catch {
                result = .failure(error)
            }
        }
        print("a program that goes on after the limit: \(took)")
        // 1 second, 2 more until Tug ends it, and a moment for the pipes.
        #expect(took < .seconds(6))
        #expect(result == .failure(.failed("sh gave no answer")))
    }

    /// A child that keeps the pipe held Tug after the program itself had ended.
    @Test(.enabled(if: isOn)) func aChildThatKeepsThePipeDoesNotHoldTheAnswer() throws {
        var text = ""
        let took = try ContinuousClock().measure {
            text = try LiveComputer.output(of: "/bin/sh", ["-c", "sleep 30 & echo done"], environment: nil, atMost: 10)
        }
        print("a child that keeps the pipe: \(took)")
        #expect(text == "done\n")
        #expect(took < .seconds(5))
    }

    /// A program that fills its second pipe waited for Tug to read the first one to its end, which never came.
    @Test(.enabled(if: isOn)) func aProgramThatWritesALotToBothPipesIsReadWhole() throws {
        // 200,000 characters to each pipe: more than a pipe holds.
        let lot = "head -c 200000 /dev/zero | tr '\\0' 'e' >&2; head -c 200000 /dev/zero | tr '\\0' 'o'"
        var text = ""
        let took = try ContinuousClock().measure { text = try LiveComputer.output(of: "/bin/sh", ["-c", lot], environment: nil, atMost: 10) }
        print("a lot in both pipes: \(took)")
        #expect(text.count == 200_000 && text.allSatisfy { $0 == "o" })
        #expect(took < .seconds(5))
    }
}
