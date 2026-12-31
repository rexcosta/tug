import Foundation

/// How full the disk is.
struct DiskSpace: Hashable, Sendable {
    let free: Int64
    let total: Int64
    let readAt: Date

    /// From 0 to 1.
    var used: Double { 1 - Double(free) / Double(total) }
    /// Less than a tenth is free.
    var isLow: Bool { free * 10 < total }
}

extension DiskSpace {
    /// Of the disk with the home folder. It takes a moment.
    static func ofHome() -> DiskSpace? {
        // A new URL each time, because one keeps what it has read.
        let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? home.resourceValues(forKeys: keys) else { return nil }
        return DiskSpace(
            total: values.volumeTotalCapacity, free: values.volumeAvailableCapacity, freeInFinder: values.volumeAvailableCapacityForImportantUsage,
            readAt: .now
        )
    }

    /// From what macOS says of a disk. `freeInFinder` also counts what macOS deletes when something needs the room. Some disks don't have
    /// it, and then it is 0. Nil when the rest is missing too.
    init?(total: Int?, free: Int?, freeInFinder: Int64?, readAt: Date) {
        let freeInFinder = freeInFinder == 0 ? nil : freeInFinder
        guard let total, total > 0, let free = freeInFinder ?? free.map(Int64.init) else { return nil }
        self.init(free: free, total: Int64(total), readAt: readAt)
    }
}
