import AppKit
import Darwin
import GHWrapper

/// With the commands and the system calls of this Mac.
struct LiveSessions: SessionTools {
    private let runner: any CommandRunner
    private let path: String
    private let home: String
    private let facts: ProcessFacts
    private let isExecutable: @Sendable (String) -> Bool
    private let open: @Sendable (URL) async -> Void

    /// `path` is the PATH of Tug, and `open` brings an app to the front.
    init(
        runner: any CommandRunner, path: String, home: String, facts: ProcessFacts, isExecutable: @escaping @Sendable (String) -> Bool,
        open: @escaping @Sendable (URL) async -> Void
    ) {
        self.runner = runner
        self.path = path
        self.home = home
        self.facts = facts
        self.isExecutable = isExecutable
        self.open = open
    }

    /// This Mac.
    init() {
        self.init(
            runner: ProcessRunner(), path: ProcessInfo.processInfo.environment["PATH"] ?? "", home: NSHomeDirectory(), facts: .live,
            isExecutable: { FileManager.default.isExecutableFile(atPath: $0) },
            open: { _ = try? await NSWorkspace.shared.openApplication(at: $0, configuration: NSWorkspace.OpenConfiguration()) }
        )
    }

    func sessions(claude: String) async throws(SessionError) -> [ClaudeSession] {
        var found = try SessionsFeature.sessions(in: await output(of: claude, ["agents", "--json", "--all"], atMost: 10), home: home)
        // Claude Code itself started a background session, so what started that says nothing about a tab.
        for index in found.indices where !found[index].isBackground {
            found[index].place = found[index].pid.flatMap { place(of: $0, in: facts) }
        }
        return found
    }

    /// What `claude` writes. One from npm looks for `node` in the PATH, and an app from the Finder has neither its folder there nor those of other
    /// installers.
    private func output(of claude: String, _ arguments: [String], atMost seconds: TimeInterval) async throws(SessionError) -> Data {
        let folders = [URL(filePath: claude).deletingLastPathComponent().path, path, "/opt/homebrew/bin", "/usr/local/bin"]
            .filter { !$0.isEmpty }.joined(separator: ":")
        let result: CommandResult
        do {
            result = try await runner.run("/usr/bin/env", ["PATH=\(folders)", claude] + arguments, timeout: seconds)
        } catch {
            throw .failed("")
        }
        guard result.exitCode != 0 else { return result.stdout }
        // The number doesn't say whether `claude` is gone: `env` has the same one for a `node` that `claude` can't find.
        guard isExecutable(claude) else { throw .noCommand }
        throw .failed(result.stderr.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
    }

    func show(_ place: SessionPlace) async -> ShowAnswer {
        guard let tab = place.tab else {
            await open(place.url)
            return .shown
        }
        // The first time, macOS asks the person whether Tug may control Terminal, and the script waits for the answer.
        let answer = Self.answer(of: try? await runner.run("/usr/bin/osascript", ["-e", terminalScript, tab], timeout: 120))
        if answer != .shown { await open(place.url) }
        return answer
    }

    private static func answer(of result: CommandResult?) -> ShowAnswer {
        guard let result else { return .gone }
        if result.exitCode == 0 { return String(decoding: result.stdout, as: UTF8.self).hasPrefix("shown") ? .shown : .gone }
        return result.stderr.contains("(-1743)") ? .notAllowed : .gone
    }
}

/// Looks for the tab with a device, which it gets as an argument, and brings it to the front. Some windows of Terminal have no tabs, such as its
/// settings, so an error in one window doesn't end the search.
private let terminalScript = """
    on run argv
        set wanted to item 1 of argv
        tell application "Terminal"
            repeat with aWindow in windows
                try
                    repeat with aTab in tabs of aWindow
                        if tty of aTab is wanted then
                            set selected of aTab to true
                            set miniaturized of aWindow to false
                            set index of aWindow to 1
                            activate
                            return "shown"
                        end if
                    end repeat
                end try
            end repeat
        end tell
        return "missing"
    end run
    """

extension ProcessFacts {
    /// Of this Mac.
    static let live = ProcessFacts(
        parent: { pid in
            var facts = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            // macOS gives these few facts about the programs of other users too, such as `login` between Terminal and a shell.
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &facts, size) == size else { return nil }
            return Int32(bitPattern: facts.pbsi_ppid)
        },
        tty: { pid in
            var facts = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &facts, size) == size else { return nil }
            var name = [CChar](repeating: 0, count: 64)
            // Nil for a process without a terminal.
            guard devname_r(dev_t(bitPattern: facts.e_tdev), mode_t(S_IFCHR), &name, Int32(name.count)) != nil else { return nil }
            return "/dev/" + name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        },
        app: { pid in
            guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular, let url = app.bundleURL else { return nil }
            return HostApp(id: app.bundleIdentifier, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent, url: url)
        }
    )
}
