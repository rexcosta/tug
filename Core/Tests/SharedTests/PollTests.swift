import Testing
import TestSupport
@testable import Shared

@MainActor private final class Counter { var count = 0; var running = 0; var most = 0 }

@MainActor @Suite(.timeLimit(.minutes(1))) struct PollTests {
    private let pauses = Pauses()
    private let counter = Counter()

    @Test func itReadsAtOnceWhenItGoesOnAndAgainAfterEachPause() async {
        let poll = Poll { [pauses] in await pauses.wait(.seconds(2)) } read: { [counter] in counter.count += 1 }
        poll.isOn = true
        await until { counter.count == 1 && pauses.lengths == [.seconds(2)] }
        pauses.end(.seconds(2))
        await until { counter.count == 2 }
        #expect(counter.count == 2)
        poll.isOn = false
    }

    @Test func itReadsNoMoreWhenItGoesOff() async {
        let poll = Poll { [pauses] in await pauses.wait(.seconds(2)) } read: { [counter] in counter.count += 1 }
        poll.isOn = true
        await until { pauses.lengths == [.seconds(2)] }
        poll.isOn = false
        await until { pauses.lengths.isEmpty }
        #expect(pauses.lengths.isEmpty && counter.count == 1)
    }

    @Test func itNeverReadsTwiceAtTheSameTime() async {
        let gate = Gate()
        let poll = Poll(pause: {}) { [counter] in
            counter.running += 1
            counter.most = max(counter.most, counter.running)
            await gate.pass()
            counter.running -= 1
        }
        async let first: Void = poll.now()
        async let second: Void = poll.now()
        await gate.waitForArrival()
        await gate.open()
        _ = await (first, second)
        #expect(counter.most == 1)
    }

    /// The reading that goes on may have looked too early.
    @Test func nowReturnsAfterAReadingThatBeganAfterTheCall() async {
        let gate = Gate()
        let poll = Poll(pause: {}) { [counter] in
            counter.count += 1
            await gate.pass()
        }
        async let first: Void = poll.now()
        await gate.waitForArrival()
        async let second: Void = poll.now()
        await gate.open()
        _ = await (first, second)
        #expect(counter.count == 2)
    }
}
