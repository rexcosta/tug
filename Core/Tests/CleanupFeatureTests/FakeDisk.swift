import Foundation
import TestSupport
@testable import CleanupFeature

/// Says in place of macOS how full the disk is.
final class FakeDisk: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedReadings: [Bool] = []

    /// Nil when macOS doesn't say.
    var space: DiskSpace? = DiskSpace(free: 458_000_000_000, total: 994_000_000_000, readAt: at("2026-12-31T10:00:00Z"))

    /// Whether each of them was on the main thread.
    var readings: [Bool] { lock.withLock { recordedReadings } }

    func read() -> DiskSpace? {
        lock.withLock { recordedReadings.append(Thread.isMainThread) }
        return space
    }
}
