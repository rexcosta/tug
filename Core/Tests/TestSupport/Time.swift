import Foundation

public func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

/// Waits until the main actor has done its part, for `patience` at most.
@MainActor public func until(_ isDone: () -> Bool) async {
    let deadline = ContinuousClock.now + patience
    while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
}

/// How long a test waits for something before it fails. Most tests share the main actor. So on a busy Mac, one can wait for seconds until
/// it is its turn. A test that passes never waits this long.
public let patience: Duration = .seconds(30)
