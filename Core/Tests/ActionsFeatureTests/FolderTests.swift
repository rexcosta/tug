import Foundation
import GHWrapper
import Testing
import Shared
import TestSupport
@testable import ActionsFeature

@MainActor @Suite struct FolderLinkTests {
    private final class Disk: @unchecked Sendable {
        var folders: Set<String> = ["/Users/alice/Developer/app-ios", "/Users/alice/Developer/app-android", "/Users/alice/Old/app-ios"]
    }

    private let storage = MemoryStorage()
    private let disk = Disk()

    private func makeLinks() -> FolderLinks {
        FolderLinks(storage: storage, folderExists: { [disk] in disk.folders.contains($0) })
    }

    private func place(_ owner: String = "your-org", _ name: String = "app-ios") -> ActionFolder {
        .repository(owner: owner, name: name, url: URL(string: "https://github.com/\(owner)/\(name)")!)
    }

    @Test func aLinkIsKeptForEachRepositoryWithoutRegardToCase() {
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-ios"), for: place("Your-Org", "App-iOS"))
        #expect(makeLinks().folder(for: place())?.path == "/Users/alice/Developer/app-ios")
        #expect(makeLinks().folder(for: place("your-org", "app-android")) == nil)
    }

    @Test func aFolderThatIsGoneIsAskedForAgain() {
        let links = makeLinks()
        links.link(URL(filePath: "/Users/alice/Developer/app-ios"), for: place())
        disk.folders = []
        #expect(links.folder(for: place()) == nil)
    }

    @Test func aNewLinkReplacesTheOldAndForgetRemovesIt() {
        let links = makeLinks()
        links.link(URL(filePath: "/Users/alice/Old/app-ios"), for: place())
        links.link(URL(filePath: "/Users/alice/Developer/app-ios"), for: place())
        #expect(links.folder(for: place())?.path == "/Users/alice/Developer/app-ios")
        links.forget(place())
        #expect(links.folder(for: place()) == nil)
    }

    @Test func newsHasAFolderOfItsOwn() {
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-ios"), for: .news)
        #expect(makeLinks().folder(for: .news)?.path == "/Users/alice/Developer/app-ios" && makeLinks().folder(for: place()) == nil)
    }

    @Test func eachJiraProjectHasAFolder() {
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-ios"), for: .jira(site: "mysite.atlassian.net", project: "TEAM"))
        let links = makeLinks()
        #expect(links.folder(for: .jira(site: "mysite.atlassian.net", project: "team"))?.path == "/Users/alice/Developer/app-ios")
        #expect(links.folder(for: .jira(site: "mysite.atlassian.net", project: "OPS")) == nil)
        #expect(links.folder(for: .jira(site: "other.atlassian.net", project: "TEAM")) == nil && links.folder(for: .news) == nil)
    }

    @Test func allEventsHaveOneFolder() {
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-ios"), for: .events)
        let links = makeLinks()
        #expect(links.folder(for: .events)?.path == "/Users/alice/Developer/app-ios" && links.folder(for: .news) == nil)
    }

    @Test func thePanelOpensNextToTheFolderChosenLast() {
        #expect(makeLinks().startFolder == nil)
        makeLinks().link(URL(filePath: "/Users/alice/Developer/app-android"), for: place("your-org", "app-android"))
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
