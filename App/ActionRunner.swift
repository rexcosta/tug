import AppKit
import DashboardCore
import Observation

/// Runs an action: finds `claude` and the person's copy of the repository, fills the prompt in,
/// and opens Terminal on a script that starts Claude Code with it.
@MainActor @Observable
final class ActionRunner {
    /// No `claude` was found: the install message shows.
    var needsClaude = false
    /// Why the last run stopped.
    var failure: String?

    @ObservationIgnored private let claude: ClaudeStatus
    @ObservationIgnored private let folders: FolderLinks
    @ObservationIgnored private let comments: CommentsStore

    init(claude: ClaudeStatus, folders: FolderLinks, comments: CommentsStore) {
        self.claude = claude
        self.folders = folders
        self.comments = comments
    }

    /// Runs at once, with no confirmation: Terminal shows everything, and Claude asks before it
    /// changes anything.
    func run(_ action: Action, on target: ActionTarget) async {
        guard action.kind == target.kind else { return }

        await claude.checkIfMissing()
        guard let claudePath = claude.path else {
            needsClaude = true
            return
        }

        var folder = folders.folder(owner: target.owner, repo: target.repo)
        if folder == nil { folder = await chooseFolder(for: target) }
        guard let folder else { return }

        // Read just before Terminal opens, so the prompt has the latest ones.
        var prComments: [PRComment] = []
        if Prompt.uses(.comments, in: action.prompt), let pr = target.pr {
            do {
                prComments = try await comments.fresh(pr)
            } catch {
                failure = "Can’t read the comments of #\(pr.number): \((error as? GitHubError)?.message ?? error.localizedDescription)"
                return
            }
        }

        let prompt = Prompt.fill(action.prompt, kind: action.kind, values: Prompt.values(for: target, comments: prComments))
        do {
            let script = try TerminalScript.write(prompt: prompt, folder: folder, claude: claudePath, in: TerminalScript.parent)
            try await TerminalLauncher.open(script)
        } catch {
            failure = "Can’t open Terminal: \(error.localizedDescription)"
        }
    }

    /// Asks for the person's copy of the repository and links it. Nil when the person cancels.
    @discardableResult
    func chooseFolder(for target: ActionTarget) async -> URL? {
        let name = "\(target.owner)/\(target.repo)"

        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.message = "Choose your copy of \(name)"
            panel.prompt = "Choose"
            panel.directoryURL = folders.startFolder
            guard panel.runModal() == .OK, let url = panel.url else { return nil }

            if await isCopy(url, of: target) {
                folders.link(url, owner: target.owner, repo: target.repo)
                return url
            }

            let alert = NSAlert()
            alert.messageText = "This folder doesn’t look like a copy of \(name)"
            alert.informativeText = "None of its git remotes points to \(target.repositoryURL.absoluteString)."
            alert.addButton(withTitle: "Choose Another")
            alert.addButton(withTitle: "Use Anyway")
            alert.addButton(withTitle: "Cancel")

            switch alert.runModal() {
            case .alertFirstButtonReturn:
                continue
            case .alertSecondButtonReturn:
                folders.link(url, owner: target.owner, repo: target.repo)
                return url
            default:
                return nil
            }
        }
    }

    private func isCopy(_ folder: URL, of target: ActionTarget) async -> Bool {
        let git = GitRemotes.locateGit(
            path: ProcessInfo.processInfo.environment["PATH"] ?? "", isExecutable: FileManager.default.isExecutableFile(atPath:)
        )
        guard let remotes = await GitRemotes.read(folder, runner: ProcessRunner(), git: git) else { return false }
        return GitRemotes.matches(remotes, repositoryURL: target.repositoryURL)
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
