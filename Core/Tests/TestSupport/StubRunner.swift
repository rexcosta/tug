import Foundation
import GHWrapper

/// Gives the same answer to every command, and records each command it was asked to run.
public final class StubRunner: CommandRunner, @unchecked Sendable {
    public struct Call {
        public var executable: String
        public var arguments: [String]
        public var timeout: TimeInterval
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    public var answer: @Sendable () throws -> CommandResult = { CommandResult(exitCode: 0) }

    public init() {}

    public var calls: [Call] { lock.withLock { recorded } }

    public func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        lock.withLock { recorded.append(Call(executable: executable, arguments: arguments, timeout: timeout)) }
        return try answer()
    }
}
