import Foundation

/// Holds the commands that reach it until the test opens it. It gives up after a few
/// seconds, so that code which waits when it should not fails its test instead of hanging.
public actor Gate {
    private var isOpen = false
    public private(set) var arrivals = 0

    public init() {}

    public func pass() async {
        arrivals += 1
        await wait { isOpen }
    }

    public func open() { isOpen = true }

    public func waitForArrival() async {
        await wait { arrivals > 0 }
    }

    private func wait(until isDone: () -> Bool) async {
        let deadline = ContinuousClock.now + patience
        while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
    }
}
