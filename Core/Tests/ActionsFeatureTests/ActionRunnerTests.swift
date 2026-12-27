import Foundation
import GHWrapper
import Shared
import Testing
import TestSupport
@testable import ActionsFeature

@MainActor @Suite struct ActionRunnerTests {
    private final class Mac: @unchecked Sendable { var hasClaude = true }
    private final class Seen {
        var scripts: [URL] = [], used: [Set<Variable>] = [], windows = 0
        var terminal: (any Error)?
    }
    private let mac = Mac(), seen = Seen(), defaults = MemoryDefaults(), parent: URL
    private let summary = Action(name: "Sum Up", kind: .news, prompt: "Read {news_title} and {repo}")

    init() throws { parent = try temporaryFolder() }

    private func makeRunner(linked: Bool = true) -> ActionRunner {
        let folders = FolderLinks(defaults: defaults, folderExists: { _ in true })
        if linked { folders.link(URL(filePath: "/Users/alice/News"), for: .news) }
        let claude = ClaudeStatus(locator: ClaudeLocator(
            runner: StubRunner(), path: "/bin", home: "/Users/alice", shell: nil, isExecutable: { [mac] in mac.hasClaude && $0 == "/bin/claude" }
        ))
        return ActionRunner(actions: ActionStore(defaults: defaults), claude: claude, folders: folders, scripts: parent, open: { [seen] in
            if let error = seen.terminal { throw error }
            seen.scripts.append($0)
        }, showWindow: { [seen] in seen.windows += 1 })
    }

    private func target(_ problem: ActionProblem? = nil) -> ActionTarget {
        ActionTarget(kind: .news, folder: .news) { [seen] used in
            seen.used.append(used)
            if let problem { throw problem }
            return [.newsTitle: "Item 7", .repo: "never"]
        }
    }

    @Test func aRunOpensTerminalInTheFolderWithTheFilledPrompt() async throws {
        let runner = makeRunner()
        await runner.run(summary, on: target())
        let script = try #require(seen.scripts.first)
        #expect(try String(contentsOf: script, encoding: .utf8).contains("cd '/Users/alice/News'"))
        let prompt = script.deletingLastPathComponent().appending(path: "prompt.txt")
        #expect(try String(contentsOf: prompt, encoding: .utf8) == "Read Item 7 and {repo}")
        #expect(seen.used == [[.newsTitle, .repo]] && seen.scripts.count == 1)
        #expect(runner.failure == nil && !runner.needsClaude)
    }

    @Test func withoutClaudeNothingIsReadAndTheInstallMessageShows() async {
        mac.hasClaude = false
        let runner = makeRunner()
        await runner.run(summary, on: target())
        #expect(runner.needsClaude && runner.kind == .news && seen.used.isEmpty && seen.scripts.isEmpty)
    }

    /// The windows of the items don't have the store of the sheet, so it brings its own.
    @Test func theInstallMessageGoesAwayOnceClaudeIsThere() async {
        mac.hasClaude = false
        let runner = makeRunner()
        await runner.run(summary, on: target())
        let window = draw(ActionDialogs(runner: runner) { _ in true }.installSheet)
        mac.hasClaude = true
        #expect(runner.needsClaude && press("Check Again", in: window))
        await until { !runner.needsClaude }
        #expect(!runner.needsClaude)
    }

    @Test func aTargetThatCantReadItsValuesSaysWhy() async {
        let runner = makeRunner()
        await runner.run(summary, on: target(ActionProblem("Can’t read the comments of #12: no network")))
        #expect(runner.failure == "Can’t read the comments of #12: no network" && runner.kind == .news && seen.scripts.isEmpty)
    }

    @Test func aTerminalThatDoesntOpenSaysWhy() async {
        seen.terminal = ActionProblem("Terminal isn’t on this Mac")
        let runner = makeRunner()
        await runner.run(summary, on: target())
        #expect(runner.failure == "Can’t open Terminal: Terminal isn’t on this Mac" && runner.kind == .news)
    }

    @Test func anActionOfAnotherKindDoesntRun() async {
        await makeRunner().run(Action(name: "Review", kind: .branch, prompt: ""), on: target())
        #expect(seen.used.isEmpty && seen.scripts.isEmpty)
    }

    @Test func aNewActionShowsInTheActionsWindow() {
        let runner = makeRunner()
        runner.newAction(of: .jira)
        #expect(runner.actions(of: .jira).map(\.name) == ["New Action"] && seen.windows == 1)
    }

    /// A failure belongs to one window, or it would show in all of them.
    @Test func onlyTheWindowOfTheKindHasTheMessages() async {
        let runner = makeRunner()
        let here = ActionDialogs(runner: runner) { $0 == .news }, elsewhere = ActionDialogs(runner: runner) { $0 != .news }
        #expect(!here.hasFailure.wrappedValue && !here.needsClaude.wrappedValue)
        await runner.run(summary, on: target(ActionProblem("x")))
        #expect(here.hasFailure.wrappedValue && !elsewhere.hasFailure.wrappedValue)
        here.hasFailure.wrappedValue = false
        #expect(runner.failure == nil)
        runner.needsClaude = true
        #expect(here.needsClaude.wrappedValue && !elsewhere.needsClaude.wrappedValue)
    }
}

/// What a Tug from before has saved.
@MainActor @Suite struct SavedActionTests {
    private let defaults = MemoryDefaults()

    @Test func savedActionsStillLoad() {
        let saved = ["repository", "branch", "comment", "news", "jira"].map {
            #"{"id":"\#(UUID().uuidString)","name":"N","kind":"\#($0)","prompt":"P"}"#
        }
        defaults.set(Data("[\(saved.joined(separator: ","))]".utf8), forKey: "actions")
        let actions = ActionStore(defaults: defaults).actions
        #expect(actions.map(\.kind) == [.repository, .branch, .comment, .news, .jira])
        #expect(actions.allSatisfy { $0.name == "N" && $0.prompt == "P" })
    }

    @Test func savedFoldersStillLoad() {
        defaults.set(["your-org/app-ios": "/a", "news": "/b", "jira:mysite.atlassian.net/team": "/c"], forKey: "actionFolders")
        defaults.set("/x/y", forKey: "lastActionFolder")
        let folders = FolderLinks(defaults: defaults, folderExists: { _ in true })
        #expect(folders.folder(for: .repository(owner: "Your-Org", name: "App-iOS", url: URL(filePath: "/")))?.path == "/a")
        #expect(folders.folder(for: .news)?.path == "/b")
        #expect(folders.folder(for: .jira(site: "mysite.atlassian.net", project: "TEAM"))?.path == "/c")
        #expect(folders.startFolder?.path == "/x")
    }
}
