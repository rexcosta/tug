import Foundation
import GHWrapper

/// Runs `claude` for Tug.
struct ClaudeCommand: Sendable {
    let runner: any CommandRunner
    /// The PATH of Tug.
    let path: String
    let isExecutable: @Sendable (String) -> Bool

    /// On this Mac.
    static let live = ClaudeCommand(
        runner: ProcessRunner(), path: ProcessInfo.processInfo.environment["PATH"] ?? "",
        isExecutable: { FileManager.default.isExecutableFile(atPath: $0) }
    )

    /// What `claude` writes. One from npm looks for `node` in the PATH, and an app from the Finder has neither its folder there nor those of other
    /// installers. `settings` are more variables for this one command, such as "NAME=1".
    func output(of claude: String, _ arguments: [String], with settings: [String] = [], atMost seconds: TimeInterval) async throws(SessionError) -> Data {
        let folders = [URL(filePath: claude).deletingLastPathComponent().path, path, "/opt/homebrew/bin", "/usr/local/bin"]
            .filter { !$0.isEmpty }.joined(separator: ":")
        let result: CommandResult
        do {
            result = try await runner.run("/usr/bin/env", ["PATH=\(folders)"] + settings + [claude] + arguments, timeout: seconds)
        } catch {
            throw .failed("")
        }
        guard result.exitCode != 0 else { return result.stdout }
        // The number doesn't say whether `claude` is gone: `env` has the same one for a `node` that `claude` can't find.
        guard isExecutable(claude) else { throw .noCommand }
        // Its first line, without the cross that some commands write in front.
        throw .failed(result.stderr.split(whereSeparator: \.isNewline).first.map { String($0.trimmingPrefix("✘ ")) } ?? "")
    }
}
