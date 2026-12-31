import Foundation
import Testing
@testable import ComputerFeature

/// What `sysctl` gives: the count as 4 bytes, the path, zeros to fill, and then each word with a zero after it.
private func procArgs(count: Int32, path: String, words: [String]) -> [UInt8] {
    withUnsafeBytes(of: count) { Array($0) } + Array(path.utf8) + [0, 0, 0] + words.flatMap { Array($0.utf8) + [0] }
}

@Suite struct LaunchTests {
    @Test func itTellsTheArgumentsFromTheEnvironment() {
        let bytes = procArgs(count: 3, path: "/sdk/emulator/qemu-system-aarch64", words: ["qemu-system-aarch64", "-avd", "Medium_Phone", "HOME=/Users/me", "A=b=c", "EMPTY="])
        #expect(Launch(procArgs: bytes) == Launch(arguments: ["qemu-system-aarch64", "-avd", "Medium_Phone"], environment: ["HOME": "/Users/me", "A": "b=c", "EMPTY": ""]))
    }

    @Test func whatIsCutOrEmptyGivesNothingOrWhatIsThere() {
        #expect(Launch(procArgs: []) == nil && Launch(procArgs: [1, 0]) == nil)
        // The count says 5, and only 2 words are there.
        #expect(Launch(procArgs: procArgs(count: 5, path: "/x", words: ["x", "y"])) == Launch(arguments: ["x", "y"], environment: [:]))
        // A word without "=" after the arguments is no part of the environment.
        #expect(Launch(procArgs: procArgs(count: 1, path: "/x", words: ["x", "stray", "K=v"])) == Launch(arguments: ["x"], environment: ["K": "v"]))
    }

    @Test func ticksGoThroughTheTimeBase() {
        #expect(seconds(ofTicks: 24_000_000, numer: 125, denom: 3) == 1)
        #expect(seconds(ofTicks: 1_000_000_000, numer: 1, denom: 1) == 1 && seconds(ofTicks: 0, numer: 125, denom: 3) == 0)
    }
}
