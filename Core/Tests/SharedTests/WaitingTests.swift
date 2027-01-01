import Foundation
import Testing
import TestSupport

/// What the tests of all features wait with. One at a time, because each of them keeps the main actor.
@MainActor @Suite(.serialized) struct WaitingTests {
    /// As tests that draw a window do on a busy Mac. What the others wait for has no turn meanwhile.
    private func keepMainActor() -> Task<Void, Never> {
        Task { while !Task.isCancelled { usleep(100_000); await Task.yield() } }
    }

    @Test func theTimeThatOtherTestsTakeDoesNotCount() async {
        let other = keepMainActor()
        var looks = 0
        await until(within: .milliseconds(250)) { looks += 1; return looks == 5 }
        other.cancel()
        #expect(looks == 5)
    }

    /// Though a gate itself doesn't need the main actor.
    @Test func forAGateItDoesNotCountEither() async {
        let gate = Gate(within: .milliseconds(250)), other = keepMainActor()
        let arrival = Task { for _ in 1...3 { await Task.yield() }; await gate.pass() }
        await gate.waitForArrival()
        #expect(await gate.arrivals == 1)
        other.cancel()
        await gate.open()
        await arrival.value
    }

    /// Otherwise a test that fails would never end. A look counts too, because some run git. Of these, each one counts as 50 milliseconds.
    @Test func itGivesUpInTheEnd() async {
        var looks = 0
        await until(within: .milliseconds(200)) { usleep(100_000); looks += 1; return looks == 50 }
        #expect(looks == 5)
    }
}
