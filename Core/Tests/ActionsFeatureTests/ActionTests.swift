import Foundation
import Testing
import Shared
import TestSupport
@testable import ActionsFeature

@MainActor @Suite struct ActionStoreTests {
    private let storage = MemoryStorage()

    @Test func theFirstLaunchHasTheThreeStarterActions() {
        let store = ActionStore(storage: storage)
        #expect(store.actions.map(\.name) == ["Explain This Repository", "Review This PR", "Address This Comment"])
        #expect(store.actions.map(\.kind) == [.repository, .branch, .comment])
        #expect(store.actions.allSatisfy { Prompt.warnings(in: $0.prompt, kind: $0.kind).isEmpty })
        #expect(store.actions[2].prompt.contains("Someone else wrote this comment."))
        #expect(store.actions[2].prompt.contains("`gh pr checkout {pr_number}`"))
    }

    @Test func theStarterActionsAreSavedAtOnce() {
        #expect(ActionStore(storage: storage).actions == ActionsFile.load(from: storage).actions?.readable)
    }

    @Test func theStarterActionsComeOnlyOnce() {
        let first = ActionStore(storage: storage)
        for action in first.actions { first.delete(action.id) }
        #expect(ActionStore(storage: storage).actions.isEmpty)
    }

    @Test func actionsAreKeptAcrossLaunchesInTheirOrder() {
        let store = ActionStore(storage: storage)
        var reply = store.add(.comment)
        reply.name = "Reply"
        reply.prompt = "Draft a reply to {commenter}."
        store.update(reply)
        store.move(from: [3], to: 0)

        let again = ActionStore(storage: storage)
        #expect(again.actions.map(\.name) == ["Reply", "Explain This Repository", "Review This PR", "Address This Comment"])
        #expect(again.actions[0].prompt == "Draft a reply to {commenter}.")
        #expect(again.actions[0].kind == .comment)
    }

    @Test func aNewsActionIsKept() {
        ActionStore(storage: storage).add(.news)
        #expect(ActionStore(storage: storage).actions.last?.kind == .news && Action.Kind.news.title == "News")
    }

    @Test func aJiraActionIsKept() {
        ActionStore(storage: storage).add(.jira)
        #expect(ActionStore(storage: storage).actions.last?.kind == .jira && Action.Kind.jira.title == "Jira")
    }

    @Test func aNewActionIsNamedNewActionAndSelected() {
        let store = ActionStore(storage: storage)
        let added = store.add(.branch)
        #expect(added.name == "New Action")
        #expect(added.kind == .branch)
        #expect(added.prompt.isEmpty)
        #expect(store.selectedID == added.id)
        #expect(store.actions.last == added)
    }

    @Test func aBlankNameShowsAsUntitledAction() {
        #expect(Action(name: "  ", kind: .repository, prompt: "").title == "Untitled Action")
        #expect(Action(name: "Review", kind: .repository, prompt: "").title == "Review")
    }

    @Test func eachKindListsItsActionsInTheListsOrder() {
        let store = ActionStore(storage: storage)
        let second = store.add(.branch)
        #expect(store.actions(of: .branch).map(\.name) == ["Review This PR", "New Action"])
        #expect(store.actions(of: .branch).last?.id == second.id)
    }

    @Test func aDuplicateComesRightAfterItsOriginal() throws {
        let store = ActionStore(storage: storage)
        let original = store.actions[0]
        let copy = try #require(store.duplicate(original.id))
        #expect(store.actions.map(\.name) == ["Explain This Repository", "Explain This Repository Copy", "Review This PR", "Address This Comment"])
        #expect(copy.prompt == original.prompt)
        #expect(copy.kind == original.kind)
        #expect(copy.id != original.id)
    }

    @Test func deletingTheSelectedActionClearsTheSelection() {
        let store = ActionStore(storage: storage)
        let added = store.add(.comment)
        store.delete(added.id)
        #expect(store.selectedID == nil)
        #expect(!store.actions.contains { $0.id == added.id })
    }
}
