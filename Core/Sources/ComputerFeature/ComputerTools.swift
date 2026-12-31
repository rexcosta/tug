import Foundation

/// Why the Mac didn't give what Tug asked for.
enum ComputerError: Error, Equatable, Sendable {
    /// In words for the person.
    case failed(String)
}

/// Everything that asks the Mac. The store and the tests know only this.
protocol ComputerTools: Sendable {
    /// One look at the Mac: a few milliseconds.
    func reading() async -> Reading
    /// The disk with the home folder. It can take a third of a second. Nil when macOS doesn't say.
    func disk() async -> Disk?
    /// It doesn't change, so ask once.
    func mac() async -> Mac
    /// Runs `ps`.
    func psLines() async throws(ComputerError) -> [Int32: PSLine]
    /// Nil when it can't be read.
    func emulator(avd: String) async -> EmulatorName?
    /// Asks Docker which containers run. It can take seconds.
    func docker() async -> DockerAnswer
}

/// The seconds of this many ticks of the kernel. On an Apple chip, a tick is 125/3 nanoseconds: read as nanoseconds, a processor time is
/// 42 times too small.
func seconds(ofTicks ticks: UInt64, numer: UInt32, denom: UInt32) -> Double {
    Double(ticks) * Double(numer) / Double(denom) / 1_000_000_000
}
