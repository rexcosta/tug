import Foundation
import Testing
@testable import ComputerFeature

@Suite struct SystemProgramsTests {
    /// The first and the last line are as this Mac gave them on 2026-12-31. The one in the middle is made up, for minutes past 99.
    @Test func itReadsWhatPSWrites() {
        let lines = psLines("  417  39:58.72 217216\n  344 131:07.40  11264\n98081   0:00.02    992\n")
        #expect(lines.count == 3)
        #expect(lines[417] == PSLine(processorTime: 2398.72, memory: 217_216 * 1024))
        #expect(lines[344] == PSLine(processorTime: 7867.4, memory: 11_264 * 1024))
        #expect(lines[98081] == PSLine(processorTime: 0.02, memory: 992 * 1024))
    }

    /// Review Focus 3.
    @Test func aLineThatItCannotReadIsLeftOut() {
        let text = "  PID      TIME    RSS\n\n  12   0:00,02     10\n   x   0:01.00      5\n  13   0:01.00\n  14  1:02:03     7\n  15   0:03.50     20 more\n  16   0:04.00     30\n"
        #expect(psLines(text) == [16: PSLine(processorTime: 4, memory: 30 * 1024)])
        #expect(psLines("") == [:])
    }

    @Test func theInsideOfSystemIsByName() throws {
        let programs = [
            program(2, "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", own: false),
            program(3, "/usr/libexec/logd", own: false), program(4, "/usr/libexec/logd", own: false),
            program(5, "/usr/libexec/gone", own: false), program(100, "/Applications/Safari.app/Contents/MacOS/Safari"),
        ]
        let before: [Int32: PSLine] = [2: .init(processorTime: 100, memory: 200 * MB), 3: .init(processorTime: 1, memory: 10 * MB), 100: .init(processorTime: 0, memory: MB)]
        let now: [Int32: PSLine] = [2: .init(processorTime: 100.84, memory: 220 * MB), 3: .init(processorTime: 1.42, memory: 10 * MB), 4: .init(processorTime: 9, memory: 30 * MB), 100: .init(processorTime: 5, memory: 900 * MB)]
        let parts = systemParts(now: now, before: before, seconds: 6, programs: programs, cores: 14)
        #expect(parts.map(\.name) == ["WindowServer", "logd"] && parts.map(\.count) == [1, 2])
        #expect(parts[0].memory == 220 * MB && parts[1].memory == 40 * MB)
        // 0.84 s in 6 s on 14 cores is 1%. The new one of the two has no share yet.
        #expect(near(parts[0].processor, 1) && near(parts[1].processor, 0.5))
        #expect(systemParts(now: now, before: nil, seconds: 6, programs: programs, cores: 14).map(\.processor) == [nil, nil])
    }

    /// What the window lists of them depends on the order of the list.
    @Test func itHasEveryProgramOfTheSystem() {
        let programs = (1...45).map { program(Int32($0), "/usr/libexec/daemon-\($0)", own: false) }
        let now = Dictionary(uniqueKeysWithValues: (1...45).map { (Int32($0), PSLine(processorTime: 0, memory: UInt64($0) * MB)) })
        let parts = systemParts(now: now, before: nil, seconds: 6, programs: programs, cores: 14)
        #expect(parts.count == 45 && parts.first?.name == "daemon-45" && parts.last?.name == "daemon-1")
    }
}
