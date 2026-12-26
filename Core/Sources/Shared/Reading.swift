/// Keeps the type of the error, which `async let` loses.
public func attempt<Value: Sendable, Failure: Error>(_ work: @Sendable () async throws(Failure) -> Value) async -> Result<Value, Failure> {
    do throws(Failure) { return .success(try await work()) } catch { return .failure(error) }
}

/// Reads the parts of something, at most `limit` at once. `take` gets each answer as soon as it is there, and says whether to go on.
/// When as many failed as run at once, the others would most likely fail too, as without a network: so it stops.
@MainActor
public func readParts<Part: Sendable, Value: Sendable, Failure: Error>(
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
