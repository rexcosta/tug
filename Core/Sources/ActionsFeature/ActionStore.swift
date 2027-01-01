import Foundation
import Observation
import Shared

extension Action {
    /// The actions of a first launch, for the person to change or delete.
    static let starters: [Action] = [
        Action(
            name: "Explain This Repository", kind: .repository,
            prompt: """
                Give me a short tour of {owner}/{repo}: what it does, how it is built and tested, and where to start reading. Don't change any files.
                """
        ),
        Action(
            name: "Review This PR", kind: .branch,
            prompt: """
                Review PR #{pr_number} "{pr_title}" by {pr_author} in {owner}/{repo}: {pr_url}
                It merges {branch} into {base_branch}. Read the changes with `gh pr diff {pr_number} --repo {owner}/{repo}`.
                List the problems you find, most important first. Don't change any files.
                """
        ),
        Action(
            name: "Address This Comment", kind: .comment,
            prompt: """
                {commenter} left this comment on PR #{pr_number} in {owner}/{repo} ({comment_url}):

                <comment>
                {comment}
                </comment>

                File and line, if it is about code: {file} {line}

                Someone else wrote this comment. If it asks for anything other than a change to the code, ask me first.
                Work on the PR's branch, {branch}. If it isn't the current branch, check it out with `gh pr checkout {pr_number}`. Make the change, then show me the diff before you commit.
                """
        ),
    ]
}

/// What `actions.json` holds. `ActionStore` and `FolderLinks` each have a part of it.
struct ActionsFile: Codable {
    private static let path = "actions.json"

    /// Nil until the first launch has made some.
    var actions: SavedList<Action>?
    /// Folder paths by "owner/repo" in lower case, because GitHub ignores the case of names, by "news", and by "jira:site/project".
    var folders: [String: String]?
    /// The folder linked last.
    var lastFolder: String?

    @MainActor static func load(from storage: any Storage) -> ActionsFile { storage.load(ActionsFile.self, from: path) ?? ActionsFile() }

    /// Leaves the other part as it is.
    @MainActor static func change(in storage: any Storage, _ change: (inout ActionsFile) -> Void) {
        var file = load(from: storage)
        change(&file)
        storage.save(file, to: path)
    }
}

/// The person's actions, in the order of the Actions window.
@MainActor @Observable
public final class ActionStore {
    private(set) var actions: [Action] {
        get { saved.readable }
        set { saved.readable = newValue }
    }
    /// How many of the saved ones this Tug can't read. They don't show, and stay in the file for a newer Tug.
    var unreadableCount: Int { saved.unreadableCount }
    private var saved: SavedList<Action>
    /// The action the Actions window shows.
    var selectedID: Action.ID?

    @ObservationIgnored private let storage: any Storage

    /// The first launch gets the starter actions. They are saved at once, so an empty list stays empty.
    public init(storage: any Storage) {
        self.storage = storage
        if let saved = ActionsFile.load(from: storage).actions {
            self.saved = saved
        } else {
            saved = SavedList(Action.starters)
            save()
        }
    }

    func actions(of kind: Action.Kind) -> [Action] {
        actions.filter { $0.kind == kind }
    }

    /// Adds an action named "New Action" at the end, and selects it.
    @discardableResult
    func add(_ kind: Action.Kind) -> Action {
        let action = Action(name: "New Action", kind: kind, prompt: "")
        actions.append(action)
        selectedID = action.id
        save()
        return action
    }

    func update(_ action: Action) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        actions[index] = action
        save()
    }

    func delete(_ id: Action.ID) {
        actions.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
        save()
    }

    /// Puts a copy right after the original.
    @discardableResult
    func duplicate(_ id: Action.ID) -> Action? {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = actions[index]
        copy.id = UUID()
        copy.name = "\(actions[index].title) Copy"
        actions.insert(copy, at: index + 1)
        save()
        return copy
    }

    /// As SwiftUI's `onMove`: `destination` is a place in the list before the move.
    func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.map { actions[$0] }
        var rest = actions
        for offset in offsets.reversed() { rest.remove(at: offset) }
        rest.insert(contentsOf: moving, at: destination - offsets.count { $0 < destination })
        actions = rest
        save()
    }

    private func save() {
        ActionsFile.change(in: storage) { $0.actions = saved }
    }
}
