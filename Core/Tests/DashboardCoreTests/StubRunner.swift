import Foundation
@testable import DashboardCore

/// Gives the same answer to every command, and records each command it was asked to run.
final class StubRunner: CommandRunner, @unchecked Sendable {
    struct Call {
        var executable: String
        var arguments: [String]
        var timeout: TimeInterval
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    var answer: @Sendable () throws -> CommandResult = { CommandResult(exitCode: 0) }

    var calls: [Call] { lock.withLock { recorded } }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        lock.withLock { recorded.append(Call(executable: executable, arguments: arguments, timeout: timeout)) }
        return try answer()
    }
}
