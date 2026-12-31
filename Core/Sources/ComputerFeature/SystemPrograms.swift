import Foundation

/// What `ps` says of one program. Only `ps` can read the programs of other users, because it has the rights of root.
struct PSLine: Equatable, Sendable {
    /// In seconds, since it started.
    let processorTime: Double
    /// In bytes: what it has in memory right now, which is less than Activity Monitor shows.
    let memory: UInt64
}

/// What Tug gives `ps`: the number, the processor time and the memory of every program, without a title line.
let psArguments = ["-Axo", "pid=,time=,rss="]
/// So that `ps` writes a point in a time, whatever the language of the Mac is.
let psEnvironment = ["LC_ALL": "C"]

/// Reads the answer of `ps`: a number, a time such as "39:58.72", and the memory in units of 1,024 bytes. A line that isn't like that is
/// left out.
func psLines(_ text: String) -> [Int32: PSLine] {
    var lines: [Int32: PSLine] = [:]
    for line in text.split(separator: "\n") {
        let fields = line.split(separator: " ")
        guard fields.count == 3, let pid = Int32(fields[0]), let time = seconds(ofTime: fields[1]), let units = UInt64(fields[2]) else { continue }
        lines[pid] = PSLine(processorTime: time, memory: units * 1024)
    }
    return lines
}

/// "39:58.72" is 2,398.72 seconds: minutes, which grow past 59, a colon, and seconds with a point. Counted in whole parts of a second, so
/// that the result is the number that was written.
private func seconds(ofTime text: Substring) -> Double? {
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2, let minutes = UInt64(parts[0]) else { return nil }
    let seconds = parts[1].split(separator: ".", omittingEmptySubsequences: false)
    guard seconds.count == 2, let whole = UInt64(seconds[0]), let fraction = UInt64(seconds[1]), (1...9).contains(seconds[1].count) else { return nil }
    let scale = (1...seconds[1].count).reduce(UInt64(1)) { scale, _ in scale * 10 }
    return Double((minutes * 60 + whole) * scale + fraction) / Double(scale)
}

/// What is inside System: the programs of other users, those with the same name as one, the heaviest in memory first. One that `ps`
/// doesn't know is left out. After `limit` lines, one more holds the rest.
func systemParts(now: [Int32: PSLine], before: [Int32: PSLine]?, seconds: Double, programs: [Program], cores: Int, limit: Int = 30) -> [Part] {
    let known = programs.filter { !$0.isOwn && !$0.name.isEmpty && now[$0.id.pid] != nil }
    let parts = Dictionary(grouping: known, by: \.name).map { name, same in
        let numbers = same.map(\.id.pid)
        // One that wasn't there before has no share yet. A time that went back is of a new program with an old number.
        let shares = numbers.compactMap { pid -> Double? in
            guard let line = now[pid], let earlier = before?[pid], line.processorTime >= earlier.processorTime, seconds > 0, cores > 0 else { return nil }
            return (line.processorTime - earlier.processorTime) / seconds / Double(cores) * 100
        }
        return Part(
            name: name, count: same.count, memory: numbers.reduce(0) { $0 + (now[$1]?.memory ?? 0) }, processor: before == nil ? nil : shares.reduce(0, +)
        )
    }
    return parts.heaviestFirst(limit)
}
