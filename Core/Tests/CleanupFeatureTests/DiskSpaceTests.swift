import Foundation
import Testing
import TestSupport
@testable import CleanupFeature

@Suite struct DiskSpaceTests {
    private let readAt = at("2026-12-31T10:00:00Z")

    /// It counts what macOS can delete to make room.
    @Test func itSaysWhatTheFinderSays() {
        #expect(DiskSpace(total: 1000, free: 400, freeInFinder: 450, readAt: readAt) == DiskSpace(free: 450, total: 1000, readAt: readAt))
    }

    /// macOS says 0 there, and the disk would look full.
    @Test(arguments: [0, nil] as [Int64?]) func someDisksHaveNoNumberForTheFinder(_ freeInFinder: Int64?) {
        #expect(DiskSpace(total: 1000, free: 400, freeInFinder: freeInFinder, readAt: readAt)?.free == 400)
    }

    @Test func aFullDiskIsNoFailure() { #expect(DiskSpace(total: 1000, free: 0, freeInFinder: 0, readAt: readAt)?.free == 0) }

    @Test(arguments: [(nil, 400, 450), (0, 400, 450), (1000, nil, nil), (1000, nil, 0)] as [(Int?, Int?, Int64?)])
    func withoutAnAnswerThereIsNone(_ total: Int?, _ free: Int?, _ freeInFinder: Int64?) {
        #expect(DiskSpace(total: total, free: free, freeInFinder: freeInFinder, readAt: readAt) == nil)
    }

    @Test(arguments: [(99, true), (100, false), (0, true), (1000, false)] as [(Int64, Bool)])
    func itIsLowWhenLessThanATenthIsFree(_ free: Int64, _ isLow: Bool) {
        #expect(DiskSpace(free: free, total: 1000, readAt: readAt).isLow == isLow)
    }
}
