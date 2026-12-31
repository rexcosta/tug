/// Reads something again and again while it is on, and at once when someone asks. It never reads twice at the same time.
@MainActor public final class Poll {
    private let read: @MainActor () async -> Void
    private let pause: @MainActor () async -> Void
    private var reading: Task<Void, Never>?
    private var isAskedAgain = false
    private var loop: Task<Void, Never>?

    public init(pause: @escaping @MainActor () async -> Void, read: @escaping @MainActor () async -> Void) {
        self.pause = pause
        self.read = read
    }

    public var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            loop?.cancel()
            loop = isOn ? Task { while !Task.isCancelled { await now(); await pause() } } : nil
        }
    }

    /// Returns after a reading that began after the call: the one that goes on may have asked too early.
    public func now() async {
        isAskedAgain = true
        let reading = reading ?? Task {
            while isAskedAgain {
                isAskedAgain = false
                await read()
            }
            reading = nil
        }
        self.reading = reading
        await reading.value
    }
}
