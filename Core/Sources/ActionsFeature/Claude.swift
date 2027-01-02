import Foundation
import GHWrapper
import Observation
import Shared

/// Finds the `claude` command of Claude Code. An app started from the Finder does not get the
/// shell's PATH, so the folders that installers use come next, and then the person's login
/// shell, which also knows the installs that only its setup puts on the PATH, such as nvm's.
struct ClaudeLocator: Sendable {
    /// Marks the shell's answer, because an interactive shell can print other text first.
    static let marker = "TUG_CLAUDE="

    private let runner: any CommandRunner
    private let path: String
    private let home: String
    private let shell: String?
    private let isExecutable: @Sendable (String) -> Bool

    init(runner: any CommandRunner, path: String, home: String, shell: String?, isExecutable: @escaping @Sendable (String) -> Bool) {
        self.runner = runner
        self.path = path
        self.home = home
        self.shell = shell
        self.isExecutable = isExecutable
    }

    /// The `claude` of this Mac.
    static let live = ClaudeLocator(
        runner: ProcessRunner(), path: ProcessInfo.processInfo.environment["PATH"] ?? "", home: NSHomeDirectory(),
        shell: loginShell(), isExecutable: { FileManager.default.isExecutableFile(atPath: $0) }
    )

    func find() async -> String? {
        if let found = findInFolders() { return found }
        return await askShell()
    }

    /// Without the login shell. `known` is where it was before, and comes first.
    func findInFolders(known: String? = nil) -> String? {
        let usual = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin",
            "\(home)/.volta/bin", "\(home)/bin",
        ]
        let folders = path.split(separator: ":").map(String.init) + usual
        return ([known].compactMap(\.self) + folders.map { "\($0)/claude" }).first(where: isExecutable)
    }

    private func askShell() async -> String? {
        guard let shell else { return nil }

        let command = "printf '\\n\(Self.marker)%s\\n' \"$(command -v claude)\""
        guard let result = try? await runner.run(shell, ["-l", "-i", "-c", command], timeout: 5) else { return nil }

        let answer = String(decoding: result.stdout, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .last { $0.hasPrefix(Self.marker) }
            .map { String($0.dropFirst(Self.marker.count)) }
        // An alias, or nothing, is no path.
        guard let answer, answer.hasPrefix("/"), isExecutable(answer) else { return nil }
        return answer
    }
}

/// The shell of the person's account, which Terminal also starts.
private func loginShell() -> String? {
    guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return nil }
    let path = String(cString: shell)
    return path.isEmpty ? nil : path
}

/// Whether this Mac has `claude`, as the last check found.
@MainActor @Observable
public final class ClaudeStatus: ClaudeFinding {
    public private(set) var path: String?
    public private(set) var hasChecked = false

    private var checkTask: Task<Void, Never>?

    /// Where the last one was that a check found.
    @ObservationIgnored private var known: String?
    @ObservationIgnored private let locator: ClaudeLocator

    /// The `claude` of this Mac.
    public convenience init() { self.init(locator: .live) }

    init(locator: ClaudeLocator) {
        self.locator = locator
    }

    public var isChecking: Bool { checkTask != nil }

    public func check() async {
        await (checkTask ?? startCheck()).value
    }

    public func checkFolders() -> Bool {
        guard let found = locator.findInFolders(known: known) else { return false }
        path = found
        return true
    }

    private func startCheck() -> Task<Void, Never> {
        let task = Task {
            path = await locator.find()
            known = path ?? known
            hasChecked = true
            checkTask = nil
        }
        checkTask = task
        return task
    }
}
