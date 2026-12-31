import AppKit
import GHWrapper
import Observation
import Shared

/// Runs an action: finds `claude` and the folder for the action, fills the prompt in, and opens
/// Terminal on a script that starts Claude Code with it.
@MainActor @Observable
public final class ActionRunner: ActionRunning {
    /// No `claude` was found: the install message shows.
    var needsClaude = false
    /// Why the last run stopped.
    var failure: String?
    /// What the two above are about, so that they show in the right window.
    private(set) var kind: Action.Kind?

    @ObservationIgnored private let actions: ActionStore
    @ObservationIgnored let claude: ClaudeStatus
    @ObservationIgnored private let folders: FolderLinks
    @ObservationIgnored private let scripts: URL
    @ObservationIgnored private let open: (URL) async throws -> Void
    @ObservationIgnored private let showWindow: () -> Void
    @ObservationIgnored private let showMessage: (Action.Kind) -> Void

    /// `showWindow` opens the Actions window, for a new action. `showMessage` opens the window with the messages about actions of a kind: the
    /// person can run one from somewhere else.
    public convenience init(
        actions: ActionStore, claude: ClaudeStatus, storage: any Storage, showWindow: @escaping () -> Void,
        showMessage: @escaping (Action.Kind) -> Void
    ) {
        self.init(
            actions: actions, claude: claude, folders: FolderLinks(storage: storage), scripts: TerminalScript.parent, open: TerminalLauncher.open,
            showWindow: showWindow, showMessage: showMessage
        )
    }

    /// The scripts go into a folder of their own in `scripts`, and `open` runs one.
    init(
        actions: ActionStore, claude: ClaudeStatus, folders: FolderLinks, scripts: URL, open: @escaping (URL) async throws -> Void,
        showWindow: @escaping () -> Void, showMessage: @escaping (Action.Kind) -> Void
    ) {
        self.actions = actions
        self.claude = claude
        self.folders = folders
        self.scripts = scripts
        self.open = open
        self.showWindow = showWindow
        self.showMessage = showMessage
    }

    public func actions(of kind: Action.Kind) -> [Action] { actions.actions(of: kind) }

    public func newAction(of kind: Action.Kind) {
        actions.add(kind)
        showWindow()
    }

    /// Runs at once, with no confirmation: Terminal shows everything, and Claude asks before it
    /// changes anything.
    public func run(_ action: Action, on target: ActionTarget) async {
        guard action.kind == target.kind else { return }

        await claude.checkIfMissing()
        guard let claudePath = claude.path else {
            needsClaude = true
            return show(for: target.kind)
        }

        var folder = folders.folder(for: target.folder)
        if folder == nil { folder = await chooseFolder(for: target.folder) }
        guard let folder else { return }

        let values: [Variable: String]
        do {
            values = try await target.values(Prompt.variables(in: action.prompt))
        } catch {
            failure = error.localizedDescription
            return show(for: target.kind)
        }

        let prompt = Prompt.fill(action.prompt, kind: action.kind, values: values)
        do {
            let script = try TerminalScript.write(prompt: prompt, folder: folder, claude: claudePath, in: scripts)
            try await open(script)
        } catch {
            failure = "Can’t open Terminal: \(error.localizedDescription)"
            show(for: target.kind)
        }
    }

    private func show(for kind: Action.Kind) {
        self.kind = kind
        showMessage(kind)
    }

    /// Asks for the person's copy of a repository, or for any folder for news, a Jira project or events, and links it.
    /// Nil when the person cancels.
    @discardableResult
    public func chooseFolder(for place: ActionFolder) async -> URL? {
        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.message = question(for: place)
            panel.prompt = "Choose"
            panel.directoryURL = folders.startFolder
            // From the run loop, and not from this task, which would hold up all others. Tug couldn't save then when the Mac shuts down: an
            // open panel doesn't stop that.
            let answer = await withCheckedContinuation { done in
                RunLoop.main.perform { MainActor.assumeIsolated { done.resume(returning: panel.runModal()) } }
            }
            guard answer == .OK, let url = panel.url else { return nil }

            guard case .repository(let owner, let name, let repositoryURL) = place, await !isCopy(url, of: repositoryURL) else {
                folders.link(url, for: place)
                return url
            }

            let alert = NSAlert()
            alert.messageText = "This folder doesn’t look like a copy of \(owner)/\(name)"
            alert.informativeText = "None of its git remotes points to \(repositoryURL.absoluteString)."
            alert.addButton(withTitle: "Choose Another")
            alert.addButton(withTitle: "Use Anyway")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                continue
            case .alertSecondButtonReturn:
                folders.link(url, for: place)
                return url
            default:
                return nil
            }
        }
    }

    private func question(for place: ActionFolder) -> String {
        switch place {
        case .repository(let owner, let name, _): "Choose your copy of \(owner)/\(name)"
        case .news: "Choose a folder for your news actions"
        case .jira(_, let project): "Choose a folder for your actions on \(project)"
        case .events: "Choose a folder for your actions on events"
        }
    }

    private func isCopy(_ folder: URL, of repositoryURL: URL) async -> Bool {
        let git = GitRemotes.locateGit(
            path: ProcessInfo.processInfo.environment["PATH"] ?? "", isExecutable: FileManager.default.isExecutableFile(atPath:)
        )
        guard let remotes = await GitRemotes.read(folder, runner: ProcessRunner(), git: git) else { return false }
        return GitRemotes.matches(remotes, repositoryURL: repositoryURL)
    }
}

/// Opens a script in Terminal, which runs it in a new window.
enum TerminalLauncher {
    private struct Missing: LocalizedError {
        var errorDescription: String? { "Terminal isn’t on this Mac" }
    }

    static func open(_ script: URL) async throws {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { throw Missing() }
        _ = try await NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
