import Foundation

/// The numbers at the top of the window.
struct MacNumbers: Equatable, Sendable {
    /// Share of all cores that was busy since the reading before, from 0 to 100. Nil without one.
    let processor: Double?
    let cores: Int
    let memory: UInt64
    /// App memory, wired and compressed: what Activity Monitor calls Memory Used.
    let memoryInUse: UInt64
    let swapUsed: UInt64
    let pressure: MemoryPressure

    /// Never under 0.
    var memoryFree: UInt64 { memory - min(memory, memoryInUse) }
}

extension MacNumbers {
    /// Nil when the reading has no `machine`.
    init?(_ reading: Reading, before: Reading?) {
        guard let machine = reading.machine else { return nil }
        self.init(
            processor: before?.machine.flatMap { busyShare(from: $0, to: machine) }, cores: machine.cores, memory: machine.memory,
            memoryInUse: machine.appMemory + machine.wired + machine.compressed, swapUsed: machine.swapUsed, pressure: machine.pressure
        )
    }
}

/// The share of the ticks between two moments that were busy, from 0 to 100. Nil when no tick was added, or when a counter went back:
/// then the two moments don't belong together.
private func busyShare(from before: Machine, to now: Machine) -> Double? {
    guard now.busyTicks >= before.busyTicks, now.idleTicks >= before.idleTicks else { return nil }
    let (busy, idle) = (now.busyTicks - before.busyTicks, now.idleTicks - before.idleTicks)
    guard busy + idle > 0 else { return nil }
    return Double(busy) * 100 / Double(busy + idle)
}

/// Share of the whole Mac that a program used, from 0 to 100. Nil when one of the two has no time, when the time went back, or when
/// `seconds` isn't more than 0.
func processorShare(now: Program, before: Program?, seconds: Double, cores: Int) -> Double? {
    guard let time = now.processorTime, let earlier = before?.processorTime, time >= earlier, seconds > 0, cores > 0 else { return nil }
    return (time - earlier) / seconds / Double(cores) * 100
}

// MARK: - In words

/// "5.8 GB", "640 MB": with 1 GB as 1,024 MB, as Activity Monitor writes memory. From 1,000 MB on in GB, with one decimal.
func memoryText(_ bytes: UInt64, locale: Locale = .current) -> String {
    let megabytes = Double(bytes) / 1_048_576
    guard megabytes.rounded() >= 1000 else { return "\(number(megabytes, decimals: 0, locale)) MB" }
    return "\(number(megabytes / 1024, decimals: 1, locale)) GB"
}

/// "123 GB", "9.4 GB", "1.2 TB", "640 MB": with 1 GB as 1,000 MB, as Finder writes disk space. One decimal under 10 of a unit.
func diskText(_ bytes: Int64, locale: Locale = .current) -> String {
    var (value, unit) = (Double(max(bytes, 0)) / 1_000_000, "MB")
    for larger in ["GB", "TB"] where value.rounded() >= 1000 { (value, unit) = (value / 1000, larger) }
    // 9.96 is "10", not "10.0".
    let isSmall = value > 0 && (value * 10).rounded() < 100
    return "\(number(value, decimals: isSmall ? 1 : 0, locale)) \(unit)"
}

/// "19.6%", and "–" for nil.
func shareText(_ share: Double?, locale: Locale = .current) -> String {
    share.map { "\(number($0, decimals: 1, locale))%" } ?? "–"
}

private func number(_ value: Double, decimals: Int, _ locale: Locale) -> String {
    value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
}
