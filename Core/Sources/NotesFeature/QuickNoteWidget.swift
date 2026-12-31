import Shared
import SwiftUI

/// "Where do I write this down now?" A field for a new note, and the notes that changed last.
public struct QuickNoteWidget: DashboardWidget {
    let notes: NoteStore
    let reminders: any Reminding

    public init(notes: NoteStore, reminders: any Reminding) {
        self.notes = notes
        self.reminders = reminders
    }

    public var id: String { "notes.quick" }
    public var title: String { "Quick Note" }
    public var symbol: String { "note.text" }
    public var windowID: String? { NotesWindow.id }

    /// Without notes too: there is always something to write in.
    public var state: WidgetState { .ready }

    public var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            QuickNoteField(notes: notes)
            LatestNotes(notes: notes, reminders: reminders)
        }
    }
}

private struct QuickNoteField: View {
    @Bindable var notes: NoteStore

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            PromptEditor(text: $notes.quickNote, label: "Quick Note", takesFirstCursor: false)
                .overlay(alignment: .topLeading) {
                    if notes.quickNote.isEmpty {
                        Text("Write a note")
                            .foregroundStyle(.placeholder)
                            // Where the text starts.
                            .padding(.leading, 10)
                            .padding(.top, 7)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                // Four lines, and nothing of the fifth.
                .frame(height: 75)
            Button("Save Note") { notes.saveQuickNote() }
                .keyboardShortcut(.return)
                .disabled(notes.quickNote.isBlank)
        }
    }
}

private struct LatestNotes: View {
    @Environment(\.widgetWindow) private var window
    let notes: NoteStore
    let reminders: any Reminding

    var body: some View {
        // "5 min ago" stays right while the dashboard is open.
        TimelineView(.everyMinute) { time in
            // Not `shown`, which follows the search in the Notes window.
            WidgetRows(notes.notes.filter { !$0.isEmpty }) { note in
                WidgetRow {
                    notes.reveal(note.id, name: note.title)
                    window?.open()
                } label: {
                    NoteRow(note: note, now: time.date, reminders: reminders)
                }
                .contextMenu { Menu("Remind Me") { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(note)) } }
            }
        }
    }
}
