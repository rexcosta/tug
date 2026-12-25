import AppKit
import DashboardCore
import Observation

/// Runs an action: finds `claude` and the folder for the action, fills the prompt in, and opens
/// Terminal on a script that starts Claude Code with it.
@MainActor @Observable
final class ActionRunner {
    /// No `claude` was found: the install message shows.
    var needsClaude = false
    /// Why the last run stopped.
    var failure: String?
    /// Where the two above show: the window of the action that they are about.
    private(set) var window = AppWindow.dashboard

    @ObservationIgnored private let claude: ClaudeStatus
    @ObservationIgnored private let folders: FolderLinks
    @ObservationIgnored private let comments: CommentsStore
    @ObservationIgnored private let jira: JiraStore

    init(claude: ClaudeStatus, folders: FolderLinks, comments: CommentsStore, jira: JiraStore) {
        self.claude = claude
        self.folders = folders
        self.comments = comments
        self.jira = jira
    }

    /// Runs at once, with no confirmation: Terminal shows everything, and Claude asks before it
    /// changes anything.
    func run(_ action: Action, on target: ActionTarget) async {
        guard action.kind == target.kind else { return }

        await claude.checkIfMissing()
        guard let claudePath = claude.path else {
            window = target.window
            needsClaude = true
            return
        }

        var folder = folders.folder(for: target.folder)
        if folder == nil { folder = await chooseFolder(for: target.folder) }
        guard let folder else { return }

        // Read just before Terminal opens, so the prompt has the latest ones.
        var prComments: [PRComment] = []
        if Prompt.uses(.comments, in: action.prompt), let pr = target.pr {
            do {
                prComments = try await comments.fresh(pr)
            } catch {
                window = target.window
                failure = "Can’t read the comments of #\(pr.number): \((error as? GitHubError)?.message ?? error.localizedDescription)"
                return
            }
        }

        var jiraComments: [Tracker.Comment] = []
        if Prompt.uses(.jiraComments, in: action.prompt), case .jira(let item) = target {
            do throws(Tracker.Error) {
                jiraComments = try await jira.freshComments(of: item)
            } catch {
                window = target.window
                failure = "Can’t read the comments of \(item.key): \(error.message)"
                return
            }
        }

        let values = Prompt.values(for: target, comments: prComments, jiraComments: jiraComments)
        let prompt = Prompt.fill(action.prompt, kind: action.kind, values: values)
        do {
            let script = try TerminalScript.write(prompt: prompt, folder: folder, claude: claudePath, in: TerminalScript.parent)
            try await TerminalLauncher.open(script)
        } catch {
            window = target.window
            failure = "Can’t open Terminal: \(error.localizedDescription)"
        }
    }

    /// Asks for the person's copy of a repository, or for any folder for news or a Jira project, and links it.
    /// Nil when the person cancels.
    @discardableResult
    func chooseFolder(for place: ActionFolder) async -> URL? {
        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.message = question(for: place)
            panel.prompt = "Choose"
            panel.directoryURL = folders.startFolder
            guard panel.runModal() == .OK, let url = panel.url else { return nil }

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
