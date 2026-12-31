import Shared
import SwiftUI

/// The person's notes: a list with a search field, and the selected note. It needs no GitHub, so it
/// works while the dashboard shows the setup steps.
public struct NotesWindow: View {
    public static let id = "notes"

    let notes: NoteStore
    let exporter: NoteExporter
    let reminders: any Reminding

    public init(notes: NoteStore, exporter: NoteExporter, reminders: any Reminding) {
        self.notes = notes
        self.exporter = exporter
        self.reminders = reminders
    }

    public var body: some View {
        NavigationSplitView {
            NoteList(reminders: reminders)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 340)
        } detail: {
            NoteDetail(reminders: reminders)
        }
        .onAppear { notes.enter() }
        .onDisappear { notes.leave() }
        .noteNotFoundAlert(notes)
        .alert("Can’t export the notes", isPresented: Binding(get: { exporter.failure != nil }, set: { if !$0 { exporter.failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exporter.failure ?? "")
        }
        .alert("The export is without some files", isPresented: Binding(get: { !exporter.leftOut.isEmpty }, set: { if !$0 { exporter.leftOut = [:] } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(text(of: exporter.leftOut))
        }
        // Here and not under a note: the person may have selected another note while the files copied.
        .alert("Can’t attach some files", isPresented: Binding(get: { !notes.copyFailures.isEmpty }, set: { if !$0 { notes.copyFailures = [:] } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(text(of: notes.copyFailures))
        }
        .environment(notes)
        .environment(exporter)
    }

    /// For each note, its title, then one line for each file: its name and why it could not be copied.
    private func text(of failures: [Note.ID: [NoteStore.CopyFailure]]) -> String {
        failures
            .map { id, failures in
                let title = notes.note(id).map { "“\($0.title)”" } ?? "A deleted note"
                return ([title] + failures.map { "\($0.fileName): \($0.reason)" }).joined(separator: "\n")
            }
            .joined(separator: "\n\n")
    }
}

private struct NoteList: View {
    @Environment(NoteStore.self) private var notes
    @Environment(NoteExporter.self) private var exporter
    let reminders: any Reminding
    /// The notes the person is asked about before they are deleted.
    @State private var deleting: Set<Note.ID> = []

    var body: some View {
        @Bindable var notes = notes

        List(selection: Binding(get: { notes.selection }, set: { notes.select($0) })) {
            ForEach(notes.shown) { note in
                NoteRow(note: note, reminders: reminders)
            }
        }
        .searchable(text: $notes.search, placement: .sidebar)
        .contextMenu(forSelectionType: Note.ID.self) { ids in
            if ids.count == 1, let id = ids.first, let note = notes.note(id) {
                Menu("Remind Me") { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(note)) }
            }
            if !ids.isEmpty {
                // In the order of the list.
                Button("Export…") { exporter.export(notes.shown.filter { ids.contains($0.id) }, from: notes) }
                Button("Delete…", role: .destructive) { deleting = ids }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if exporter.isExporting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Exporting…").font(.callout).foregroundStyle(.secondary)
                    }
                }
                if notes.unreadableCount > 0 { unreadable }
                HStack(spacing: 4) {
                    Button { notes.add() } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("New note (⌘N)")
                    .accessibilityLabel("New Note")
                    Button { deleting = notes.selection } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(notes.selection.isEmpty)
                    .help("Delete the selected notes")
                    .accessibilityLabel("Delete Notes")
                    Spacer()
                }
            }
            .padding(8)
        }
        .confirmationDialog(question, isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } })) {
            Button("Delete", role: .destructive) { notes.delete(deleting) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                deleting.count == 1
                    ? "It goes, with its attachments, to the older versions of your data, or to the Trash if there are none. Its reminder is deleted."
                    : "They go, with their attachments, to the older versions of your data, or to the Trash if there are none. Their reminders are deleted."
            )
        }
    }

    private var question: String {
        if deleting.count == 1, let id = deleting.first, let note = notes.note(id) { return "Delete “\(note.title)”?" }
        return "Delete \(deleting.count) notes?"
    }

    @ViewBuilder private var unreadable: some View {
        let count = notes.unreadableCount
        Label(count == 1 ? "1 note can’t be read" : "\(count) notes can’t be read", systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("Tug leaves them unchanged in its folder.")
    }
}

private struct NoteRow: View {
    let note: Note
    let reminders: any Reminding

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title).lineLimit(1)
                Text(ago(note.changedAt, now: .now)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !note.attachments.isEmpty {
                let count = note.attachments.count
                Image(systemName: "paperclip")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .help(count == 1 ? "1 attachment" : "\(count) attachments")
                    .accessibilityLabel(count == 1 ? "1 attachment" : "\(count) attachments")
            }
            ReminderMark(reminders: reminders, id: ReminderSubject.id(ofNote: note.id))
        }
    }
}

/// The right side: the selected note, or what to do.
private struct NoteDetail: View {
    @Environment(NoteStore.self) private var notes
    @Environment(NoteExporter.self) private var exporter
    let reminders: any Reminding

    var body: some View {
        let selected = notes.notes.filter { notes.selection.contains($0.id) }
        if notes.notes.isEmpty {
            ContentUnavailableView("No Notes", systemImage: "note.text", description: Text("Click + to make a note."))
        } else if selected.count == 1, let note = selected.first {
            NoteEditor(note: note, reminders: reminders)
                .id(note.id)
        } else if selected.count > 1 {
            ContentUnavailableView {
                Label("\(selected.count) Notes Selected", systemImage: "note.text")
            } actions: {
                Button("Export…") { exporter.export(selected, from: notes) }
            }
        } else {
            ContentUnavailableView("No Note Selected", systemImage: "note.text", description: Text("Select a note, or click + to make one."))
        }
    }
}

/// The text of one note, with its attachments under it. Files dropped anywhere on it are attached.
private struct NoteEditor: View {
    @Environment(NoteStore.self) private var notes
    let note: Note
    let reminders: any Reminding
    @State private var inserter = PromptInserter()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Spacer()
                if let status = reminderStatus(of: ReminderSubject.id(ofNote: note.id), in: reminders) {
                    Text(status).foregroundStyle(.secondary)
                }
                RemindMenu(reminders: reminders, subject: ReminderSubject(note))
                    .fixedSize()
            }
            PromptEditor(
                text: Binding(get: { notes.note(note.id)?.text ?? "" }, set: { notes.setText($0, of: note.id) }),
                inserter: inserter,
                focusOnAppear: note.isEmpty,
                acceptsDrops: false
            )
            NoteAttachmentsView(note: note)
        }
        .padding(20)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            Task { await notes.addAttachments(files, to: note.id) }
            return true
        }
    }
}

extension View {
    /// The message for a note that a reminder asked for, and that is gone.
    func noteNotFoundAlert(_ notes: NoteStore) -> some View {
        modifier(NoteNotFoundAlert(notes: notes))
    }
}

private struct NoteNotFoundAlert: ViewModifier {
    @Bindable var notes: NoteStore

    func body(content: Content) -> some View {
        content
            .alert(
                "Can’t find the note",
                isPresented: Binding(get: { notes.notFound != nil }, set: { if !$0 { notes.notFound = nil } }),
                presenting: notes.notFound
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { name in
                Text("“\(name)” may have been deleted.")
            }
    }
}
