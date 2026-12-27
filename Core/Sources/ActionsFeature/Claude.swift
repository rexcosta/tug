import Foundation
import GHWrapper
import Observation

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
        let usual = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin",
            "\(home)/.volta/bin", "\(home)/bin",
        ]
        let folders = path.split(separator: ":").map(String.init) + usual

        if let found = folders.map({ "\($0)/claude" }).first(where: isExecutable) {
            return found
        }
        return await askShell()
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
public final class ClaudeStatus {
    private(set) var path: String?
    private(set) var hasChecked = false

    private var checkTask: Task<Void, Never>?

    @ObservationIgnored private let locator: ClaudeLocator

    /// The `claude` of this Mac.
    public convenience init() { self.init(locator: .live) }

    init(locator: ClaudeLocator) {
        self.locator = locator
    }

    var isChecking: Bool { checkTask != nil }
    /// A check has run and found nothing.
    var isMissing: Bool { hasChecked && path == nil }

    /// Looks for `claude` again. A call during a check waits for that check.
    func check() async {
        await (checkTask ?? startCheck()).value
    }

    /// Looks only when no check has run yet, or the last one found nothing.
    func checkIfMissing() async {
        guard path == nil else { return }
        await check()
    }

    private func startCheck() -> Task<Void, Never> {
        let task = Task {
            path = await locator.find()
            hasChecked = true
            checkTask = nil
        }
        checkTask = task
        return task
    }
}
