import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Asks where to save, then exports notes in the background. The Notes window shows `isExporting`, `failure` and
/// `leftOut`.
@MainActor @Observable
public final class NoteExporter {
    /// Exports that still run.
    private var running = 0
    var failure: String?
    /// The attachments that an export is without, until the window has shown them.
    var leftOut: [Note.ID: [NoteStore.CopyFailure]] = [:]

    public init() {}

    var isExporting: Bool { running > 0 }

    /// The notes go in the order given, which is the order of the list.
    func export(_ notes: [Note], from store: NoteStore) {
        guard !notes.isEmpty else { return }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = NoteExport.suggestedName(for: notes, on: .now)
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let items = notes.map { note in NoteExport.Item(note: note, files: note.attachments.map { store.url(of: $0, in: note.id) }) }
        Task { await export(items, to: destination) }
    }

    func export(_ items: [NoteExport.Item], to destination: URL) async {
        running += 1
        defer { running -= 1 }
        do {
            leftOut.merge(try await NoteExport.export(items, to: destination)) { $1 }
        } catch {
            failure = error.localizedDescription
        }
    }
}
