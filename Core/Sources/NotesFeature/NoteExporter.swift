import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Asks where to save, then exports notes in the background. The Notes window shows `isExporting` and
/// `failure`.
@MainActor @Observable
public final class NoteExporter {
    /// Exports that still run.
    private var running = 0
    var failure: String?

    public init() {}

    var isExporting: Bool { running > 0 }

    /// The notes go in the order given, which is the order of the list.
    func export(_ notes: [Note], from store: NoteStore) {
        guard !notes.isEmpty else { return }
        // The export copies each note.json from the disk.
        store.flush()

        let panel = NSSavePanel()
        panel.nameFieldStringValue = NoteExport.suggestedName(for: notes, on: .now)
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        running += 1
        let folder = store.folder
        Task {
            do {
                try await NoteExport.export(notes, from: folder, to: destination)
            } catch {
                failure = error.localizedDescription
            }
            running -= 1
        }
    }
}
