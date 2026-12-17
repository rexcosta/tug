import Foundation
import Testing
@testable import DashboardCore

@MainActor @Suite struct FolderLinkTests {
    private final class Disk: @unchecked Sendable {
        var folders: Set<String> = ["/Users/alice/Developer/app-ios", "/Users/alice/Developer/app-android", "/Users/alice/Old/app-ios"]
    }

    private let defaults = MemoryDefaults()
    private let disk = Disk()

    private func makeLinks() -> FolderLinks {
        FolderLinks(defaults: defaults, folderExists: { [disk] in disk.folders.contains($0) })
    }

    @Test func aLinkIsKeptForEachRepositoryWithoutRegardToCase() {
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-ios"), owner: "Your-Org", repo: "App-iOS")
        #expect(makeLinks().folder(owner: "your-org", repo: "app-ios")?.path == "/Users/alice/Developer/app-ios")
        #expect(makeLinks().folder(owner: "your-org", repo: "app-android") == nil)
    }

    @Test func aFolderThatIsGoneIsAskedForAgain() {
        let links = makeLinks()
        links.link(URL(filePath: "/Users/alice/Developer/app-ios"), owner: "your-org", repo: "app-ios")
        disk.folders = []
        #expect(links.folder(owner: "your-org", repo: "app-ios") == nil)
    }

    @Test func aNewLinkReplacesTheOldAndForgetRemovesIt() {
        let links = makeLinks()
        links.link(URL(filePath: "/Users/alice/Old/app-ios"), owner: "your-org", repo: "app-ios")
        links.link(URL(filePath: "/Users/alice/Developer/app-ios"), owner: "your-org", repo: "app-ios")
        #expect(links.folder(owner: "your-org", repo: "app-ios")?.path == "/Users/alice/Developer/app-ios")
        links.forget(owner: "your-org", repo: "app-ios")
        #expect(links.folder(owner: "your-org", repo: "app-ios") == nil)
    }

    @Test func thePanelOpensNextToTheFolderChosenLast() {
        #expect(makeLinks().startFolder == nil)
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-android"), owner: "your-org", repo: "app-android")
        #expect(makeLinks().startFolder?.path == "/Users/alice/Developer")
    }
}

@Suite struct GitRemoteTests {
    private let repository = URL(string: "https://github.com/your-org/app-ios")!

    @Test(arguments: [
        "origin\tgit@github.com:your-org/app-ios.git (fetch)",
        "origin\thttps://github.com/your-org/app-ios (fetch)",
        "upstream\thttps://github.com/Your-Org/App-iOS.git (fetch)",
        "origin\tssh://git@github.com/your-org/app-ios.git (push)",
        "origin\thttps://alice@github.com/your-org/app-ios/ (fetch)",
    ])
    func aCopyOfTheRepositoryMatches(line: String) {
        #expect(GitRemotes.matches("fork\tgit@github.com:alice/app-ios.git (fetch)\n\(line)\n", repositoryURL: repository))
    }

    @Test(arguments: [
        "", "origin\tgit@github.com:your-org/app-android.git (fetch)", "origin\thttps://gitlab.com/your-org/app-ios.git (fetch)",
        "origin\thttps://github.com/alice/app-ios (fetch)", "origin\t/Users/alice/backup/app-ios (fetch)",
    ])
    func anythingElseDoesNotMatch(remotes: String) {
        #expect(!GitRemotes.matches(remotes, repositoryURL: repository))
    }

    @Test func gitIsAskedForTheRemotesOfTheFolder() async throws {
        let runner = StubRunner()
        runner.answer = { CommandResult(exitCode: 0, stdout: Data("origin\tgit@github.com:your-org/app-ios.git (fetch)\n".utf8)) }
        let remotes = await GitRemotes.read(URL(filePath: "/Users/alice/My Code/app-ios"), runner: runner, git: "/usr/bin/git")
        #expect(remotes == "origin\tgit@github.com:your-org/app-ios.git (fetch)\n")
        let call = try #require(runner.calls.first)
        #expect(call.executable == "/usr/bin/git")
        #expect(call.arguments == ["-C", "/Users/alice/My Code/app-ios", "remote", "-v"])
    }

    @Test func aFolderGitCannotReadIsNothing() async {
        let runner = StubRunner()
        runner.answer = { CommandResult(exitCode: 128, stderr: "fatal: not a git repository\n") }
        #expect(await GitRemotes.read(URL(filePath: "/Users/alice/Downloads"), runner: runner, git: "/usr/bin/git") == nil)
        runner.answer = { throw CommandError.timedOut }
        #expect(await GitRemotes.read(URL(filePath: "/Users/alice/Downloads"), runner: runner, git: "/usr/bin/git") == nil)
    }

    @Test func gitIsFoundOnThePathFirst() {
        #expect(GitRemotes.locateGit(path: "/custom/bin:/usr/bin", isExecutable: { $0 == "/custom/bin/git" }) == "/custom/bin/git")
        #expect(GitRemotes.locateGit(path: "", isExecutable: { _ in false }) == "/usr/bin/git")
    }
}
