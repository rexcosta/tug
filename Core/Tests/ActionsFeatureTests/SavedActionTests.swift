import Foundation
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import ActionsFeature

/// What a Tug from before has saved. If this changes, people lose their actions, or have to choose the folders again.
@MainActor @Suite struct SavedActionTests {
    @Test func actionsAndFoldersMoveIntoTheFolder() async throws {
        let place = try Place(), kinds = ["repository", "branch", "comment", "news", "jira"]
        let saved = kinds.map { #"{"id":"\#(UUID().uuidString)","name":"N","kind":"\#($0)","prompt":"P"}"# }
        place.preferences.set(Data("[\(saved.joined(separator: ","))]".utf8), forKey: "actions")
        place.preferences.set(["your-org/app-ios": "/a", "news": "/b", "jira:mysite.atlassian.net/team": "/c"], forKey: "actionFolders")
        place.preferences.set("/x/y", forKey: "lastActionFolder")
        let storage = try await place.open()
        let actions = ActionStore(storage: storage).actions
        #expect(actions.map(\.kind) == [.repository, .branch, .comment, .news, .jira] && actions.allSatisfy { $0.name == "N" && $0.prompt == "P" })
        let folders = FolderLinks(storage: storage, folderExists: { _ in true })
        #expect(folders.folder(for: .repository(owner: "Your-Org", name: "App-iOS", url: URL(filePath: "/")))?.path == "/a")
        #expect(folders.folder(for: .news)?.path == "/b")
        #expect(folders.folder(for: .jira(site: "mysite.atlassian.net", project: "TEAM"))?.path == "/c")
        #expect(folders.startFolder?.path == "/x")
    }

    /// Someone can delete all actions, and link a folder before they make one.
    @Test func theFormatOfTheFileStays() {
        let storage = MemoryStorage(), store = ActionStore(storage: storage)
        for action in store.actions { store.delete(action.id) }
        FolderLinks(storage: storage).link(URL(filePath: "/Users/alice/News"), for: .news)
        var action = store.add(.branch)
        action.name = "Review"
        action.prompt = "Read {pr_url}."
        store.update(action)
        #expect(storage.files["actions.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "actions" : [
                {
                  "id" : "\(action.id.uuidString)",
                  "kind" : "branch",
                  "name" : "Review",
                  "prompt" : "Read {pr_url}."
                }
              ],
              "folders" : {
                "news" : "/Users/alice/News"
              },
              "lastFolder" : "/Users/alice/News"
            }
            """)
        #expect(ActionStore(storage: storage).actions == [action])
    }

    @Test func thoseOfEventsAreInTheFile() throws {
        let storage = MemoryStorage(), store = ActionStore(storage: storage)
        for action in store.actions { store.delete(action.id) }
        FolderLinks(storage: storage).link(URL(filePath: "/Users/alice/Events"), for: .events)
        let action = store.add(.event), text = String(decoding: try #require(storage.files["actions.json"]), as: UTF8.self)
        #expect(text.contains(#""kind" : "event""#) && text.contains(#""event" : "/Users/alice/Events""#))
        #expect(ActionStore(storage: storage).actions == [action] && Action.Kind.event.title == "Event")
    }

    nonisolated private static let readable = [
        #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"comment","name":"Reply","prompt":"Draft a reply to {commenter}."}"#,
        #"{"id":"0F8FAD5B-D9CB-469F-A165-70867728950E","kind":"branch","name":"Review","prompt":"Read {pr_url}."}"#,
    ]
    /// A newer Tug can have actions of another kind, and people can change the file.
    nonisolated private static let unreadable = [
        #"{"id":"33333333-8B86-D011-B42D-00C04FC964FF","kind":"pipeline","name":"Retry","prompt":"Look at {run_url}."}"#,
        #"{"id":"4","kind":"branch","name":"Check","prompt":""}"#, #"{"id":"55555555-8B86-D011-B42D-00C04FC964FF","kind":"branch","name":"Check"}"#,
        #""Check""#, "null",
    ]

    /// Nor the folders, which are in the same file.
    @Test(arguments: unreadable) func oneThatCanNotBeReadHidesNoOther(_ unreadable: String) {
        let actions = [Self.readable[0], unreadable, Self.readable[1]].joined(separator: ",")
        let storage = MemoryStorage(["actions.json": Data(#"{"actions":[\#(actions)],"folders":{"news":"/b"},"lastFolder":"/x/y"}"#.utf8)])
        let store = ActionStore(storage: storage), folders = FolderLinks(storage: storage, folderExists: { _ in true })
        #expect(store.actions.map(\.name) == ["Reply", "Review"] && store.unreadableCount == 1 && storage.setAside.isEmpty)
        #expect(folders.folder(for: .news)?.path == "/b" && folders.startFolder?.path == "/x")
    }

    /// So a newer Tug has all of them again. Two stores write this file.
    @Test func whatCanNotBeReadStaysInTheFile() {
        let storage = MemoryStorage()
        func entries() -> [String] { storage.entries(of: "actions", in: "actions.json") }
        storage.write(Self.readable + Self.unreadable, as: "actions", to: "actions.json")
        let store = ActionStore(storage: storage)
        FolderLinks(storage: storage).link(URL(filePath: "/Users/alice/News"), for: .news)
        #expect(entries() == Self.readable + Self.unreadable)
        store.move(from: [1], to: 0)
        #expect(entries() == Self.readable.reversed() + Self.unreadable)
        #expect(ActionStore(storage: storage).unreadableCount == Self.unreadable.count)
    }

    /// The starters come only once.
    @Test func withNoneThatCanBeReadTheListIsEmpty() {
        let storage = MemoryStorage()
        storage.write(Self.unreadable, as: "actions", to: "actions.json")
        let store = ActionStore(storage: storage)
        #expect(store.actions.isEmpty && store.unreadableCount == Self.unreadable.count)
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() {
        let storage = MemoryStorage(["actions.json": Data("{ not json".utf8)])
        #expect(ActionStore(storage: storage).actions.count == 3 && FolderLinks(storage: storage).startFolder == nil)
        #expect(storage.setAside == ["actions.json"])
    }
}
