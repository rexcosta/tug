import AppKit
import DashboardCore
import SwiftUI

/// The person's actions: a list, and the editor of the selected one. Without Claude Code, it says
/// how to install it instead.
struct ActionsWindow: View {
    @Environment(ClaudeStatus.self) private var claude

    var body: some View {
        Group {
            if claude.isMissing {
                ClaudeInstallView()
            } else if claude.hasChecked {
                ActionsEditor()
            } else {
                ProgressView("Looking for Claude Code…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .attachesWindowOpener()
        .task { await claude.check() }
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

/// Puts a variable where the cursor is in the prompt.
@MainActor
final class PromptInserter {
    weak var textView: NSTextView?

    func insert(_ token: String) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.insertText(token, replacementRange: textView.selectedRange())
    }
}

/// A plain text field for prompts, with the cursor that `PromptInserter` needs: SwiftUI's
/// `TextEditor` has none before macOS 15. macOS would also turn `"` and `--` into other
/// characters, which a prompt must keep.
struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    let inserter: PromptInserter
    /// Puts the cursor in the text once the view is in a window, as for a new note.
    var focusOnAppear = false
    /// False lets dropped files reach the view around it: a text view would type their paths instead.
    var acceptsDrops = true

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = PlainTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        let textView = scrollView.documentView as! PlainTextView
        textView.acceptsDrops = acceptsDrops
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.string = text
        textView.delegate = context.coordinator
        inserter.textView = textView
        if focusOnAppear {
            // SwiftUI puts the view in its window after this returns.
            Task { @MainActor in textView.window?.makeFirstResponder(textView) }
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView else { return }
        // Setting the same text again would move the cursor to the end.
        if textView.string != text { textView.string = text }
        inserter.textView = textView
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
