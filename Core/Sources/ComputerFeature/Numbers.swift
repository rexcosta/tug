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

/// For the window and for the card on the dashboard, so that both say the same.
extension MacNumbers {
    /// "41%", without a decimal: it is the large number.
    var busy: String? { processor.map { "\(number($0, decimals: 0, .current))%" } }
    /// From 0 to 1.
    var memoryShare: Double { Double(memoryInUse) / Double(max(memory, 1)) }

    var memoryLevel: Meter.Level {
        switch pressure {
        case .normal: .normal
        case .warning: .warning
        case .critical: .critical
        }
    }

    /// What the level means. Nil while there is enough.
    var memoryAlert: String? {
        switch pressure {
        case .normal: nil
        case .warning: "Getting short"
        case .critical: "Nearly out"
        }
    }
}

/// "5.8 GB", "640 MB": with 1 GB as 1,024 MB, as Activity Monitor writes memory. From 1,000 MB on in GB, with one decimal.
func memoryText(_ bytes: UInt64, locale: Locale = .current) -> String {
    let megabytes = Double(bytes) / 1_048_576
    guard megabytes.rounded() >= 1000 else { return "\(number(megabytes, decimals: 0, locale)) MB" }
    return "\(number(megabytes / 1024, decimals: 1, locale)) GB"
}

/// "9.6 of 32 GB": a part of the Mac's memory.
func memoryText(_ part: UInt64, of memory: UInt64, locale: Locale = .current) -> String {
    "\(number(Double(part) / 1_073_741_824, decimals: 1, locale)) of \(wholeGigabytes(memory, locale: locale)) GB"
}

/// "32" for a Mac with 32 GB: the memory of a Mac is a whole number.
func wholeGigabytes(_ bytes: UInt64, locale: Locale = .current) -> String {
    number(Double(bytes) / 1_073_741_824, decimals: 0, locale)
}

/// "19.6%", and "–" for nil.
func shareText(_ share: Double?, locale: Locale = .current) -> String {
    share.map { "\(number($0, decimals: 1, locale))%" } ?? "–"
}

private func number(_ value: Double, decimals: Int, _ locale: Locale) -> String {
    value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
}
