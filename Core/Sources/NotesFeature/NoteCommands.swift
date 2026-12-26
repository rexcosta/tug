import SwiftUI

/// The Notes menu of the menu bar.
public struct NoteCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let notes: NoteStore
    let exporter: NoteExporter

    public init(notes: NoteStore, exporter: NoteExporter) {
        self.notes = notes
        self.exporter = exporter
    }

    public var body: some Commands {
        CommandMenu("Notes") {
            Button("Show Notes") { openWindow(id: NotesWindow.id) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Note") {
                notes.add()
                openWindow(id: NotesWindow.id)
            }
            .keyboardShortcut("n")
            Divider()
            Button("Export…") {
                openWindow(id: NotesWindow.id)
                exporter.export(notes.notes.filter { notes.selection.contains($0.id) }, from: notes)
            }
            .disabled(notes.selection.isEmpty)
            // Also the notes that the search hides.
            Button("Export All Notes…") {
                openWindow(id: NotesWindow.id)
                exporter.export(notes.notes, from: notes)
            }
            .disabled(notes.notes.isEmpty)
        }
    }
}
