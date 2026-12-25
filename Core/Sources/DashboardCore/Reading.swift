/// Keeps the type of the error, which `async let` loses.
func attempt<Value: Sendable, Failure: Error>(_ work: @Sendable () async throws(Failure) -> Value) async -> Result<Value, Failure> {
    do throws(Failure) { return .success(try await work()) } catch { return .failure(error) }
}

/// Reads the parts of something, at most `limit` at once. `take` gets each answer as soon as it is there, and says whether to go on.
/// When as many failed as run at once, the others would most likely fail too, as without a network: so it stops.
@MainActor
func readParts<Part: Sendable, Value: Sendable, Failure: Error>(
    _ parts: [Part], atOnce limit: Int, read: @escaping @Sendable (Part) async throws(Failure) -> Value,
    take: (Part, Result<Value, Failure>) -> Bool
) async {
    await withTaskGroup(of: (Part, Result<Value, Failure>).self) { group in
        let answer: @Sendable (Part) async -> (Part, Result<Value, Failure>) = { part in
            (part, await attempt { () async throws(Failure) in try await read(part) })
        }
        for part in parts.prefix(limit) { group.addTask { await answer(part) } }
        var waiting = parts.dropFirst(limit)
        var failures = 0
        for await (part, result) in group {
            // Answers that already wait still come after the person selected something else.
            guard !Task.isCancelled else { return }
            let goesOn = take(part, result)
            if case .failure = result { failures += 1 }
            if goesOn, failures < limit, let next = waiting.popFirst() { group.addTask { await answer(next) } }
        }
    }
}

/// Reads something again and again while it is on, and at once when someone asks. It never reads twice at the same time.
@MainActor final class Poll {
    private let read: @MainActor () async -> Void
    private let pause: @MainActor () async -> Void
    private var reading: Task<Void, Never>?
    private var isAskedAgain = false
    private var loop: Task<Void, Never>?

    init(pause: @escaping @MainActor () async -> Void, read: @escaping @MainActor () async -> Void) {
        self.pause = pause
        self.read = read
    }

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            loop?.cancel()
            loop = isOn ? Task { while !Task.isCancelled { await now(); await pause() } } : nil
        }
    }

    /// Returns after a reading that began after the call: the one that goes on may have asked too early.
    func now() async {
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
