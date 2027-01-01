/// Holds the commands that reach it until the test opens it. It gives up in the end, as `until` does, so that code which waits when it should not
/// fails its test instead of hanging.
public actor Gate {
    private let limit: Duration
    private var isOpen = false
    public private(set) var arrivals = 0

    public init(within limit: Duration = patience) { self.limit = limit }

    public func pass() async {
        arrivals += 1
        await until(within: limit) { isOpen }
    }

    public func open() { isOpen = true }

    public func waitForArrival() async { await until(within: limit) { arrivals > 0 } }
}
