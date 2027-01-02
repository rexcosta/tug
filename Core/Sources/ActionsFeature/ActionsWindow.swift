import Shared
import SwiftUI

/// The person's actions: a list, and the editor of the selected one. Without Claude Code, it says
/// how to install it instead.
public struct ActionsWindow: View {
    public static let id = "actions"

    let actions: ActionStore
    let claude: ClaudeStatus

    public init(actions: ActionStore, claude: ClaudeStatus) {
        self.actions = actions
        self.claude = claude
    }

    public var body: some View {
        Group {
            if claude.isMissing {
                ClaudeInstallView(claude: claude, text: actionsNeedClaude)
            } else if claude.hasChecked {
                ActionsEditor()
            } else {
                ProgressView("Looking for Claude Code…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await claude.check() }
        .environment(actions)
    }
}

private struct ActionsEditor: View {
    @Environment(ActionStore.self) private var actions

    var body: some View {
        NavigationSplitView {
            ActionList()
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        } detail: {
            if let id = actions.selectedID, let action = actions.actions.first(where: { $0.id == id }) {
                ActionEditor(action: action)
                    .id(action.id)
            } else {
                ContentUnavailableView("No Action Selected", systemImage: "terminal", description: Text("Select an action, or click + to make one."))
            }
        }
    }
}

private struct ActionList: View {
    @Environment(ActionStore.self) private var actions
    /// The action the person is asked about before it is deleted.
    @State private var deleting: Action?

    var body: some View {
        @Bindable var actions = actions

        List(selection: $actions.selectedID) {
            ForEach(actions.actions) { action in
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title).lineLimit(1)
                    Text(action.kind.title).font(.callout).foregroundStyle(.secondary)
                }
                .contextMenu {
                    Button("Duplicate") { actions.duplicate(action.id) }
                    Button("Delete…", role: .destructive) { deleting = action }
                }
            }
            .onMove { actions.move(from: $0, to: $1) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                UnreadableLine(actions.unreadableCount, "action")
                HStack(spacing: 4) {
                    Menu {
                        ForEach(Action.Kind.allCases, id: \.self) { kind in
                            Button("\(kind.title) Action") { actions.add(kind) }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("New action")
                    .accessibilityLabel("New Action")
                    Button { deleting = selected } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(selected == nil)
                    .help("Delete the selected action")
                    .accessibilityLabel("Delete Action")
                    Spacer()
                }
            }
            .padding(8)
        }
        .confirmationDialog(
            "Delete “\(deleting?.title ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { action in
            Button("Delete", role: .destructive) { actions.delete(action.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var selected: Action? { actions.actions.first { $0.id == actions.selectedID } }
}

private struct ActionEditor: View {
    @Environment(ActionStore.self) private var actions
    @State private var draft: Action
    @State private var inserter = PromptInserter()

    init(action: Action) {
        _draft = State(initialValue: action)
    }

    var body: some View {
        Form {
            TextField("Name", text: $draft.name)
            Picker("Runs on", selection: $draft.kind) {
                ForEach(Action.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .horizontalRadioGroupLayout()
            LabeledContent("Prompt") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Spacer()
                        Menu("Insert") {
                            ForEach(Variable.available(for: draft.kind), id: \.self) { variable in
                                Button("\(variable.token) – \(variable.summary)") { inserter.insert(variable.token) }
                            }
                        }
                        .fixedSize()
                        .help("Put a variable at the cursor. The app fills it in when the action runs.")
                    }
                    PromptEditor(text: $draft.prompt, inserter: inserter)
                        .frame(minHeight: 220)
                    ForEach(Prompt.warnings(in: draft.prompt, kind: draft.kind), id: \.self) { warning in
                        Label(warning.message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(20)
        .onChange(of: draft) { _, changed in actions.update(changed) }
    }
}
