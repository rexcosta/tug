import AppKit
import DashboardCore
import QuickLookThumbnailing
import SwiftUI

/// Copies files into a note in the background, for the drop on a note and for Add Files…, and keeps
/// what the view shows meanwhile.
@MainActor @Observable
final class AttachmentCopier {
    /// How many groups of files are still being copied.
    private(set) var running = 0
    var failures: [NoteStore.CopyFailure] = []

    func add(_ files: [URL], to id: Note.ID, in notes: NoteStore) {
        guard !files.isEmpty else { return }
        running += 1
        Task {
            failures += await notes.addAttachments(files, to: id)
            running -= 1
        }
    }
}

/// The attachments of one note, under its text: a picture of each, with its name and size.
struct NoteAttachmentsView: View {
    @Environment(NoteStore.self) private var notes
    let note: Note
    let copier: AttachmentCopier
    /// The attachment the person is asked about before it is removed.
    @State private var removing: NoteAttachment?

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Attachments").font(.headline)
                Spacer()
                if copier.running > 0 {
                    ProgressView().controlSize(.small)
                    Text("Copying files…").foregroundStyle(.secondary)
                }
                Button("Add Files…", action: chooseFiles)
            }
            if note.attachments.isEmpty {
                Text("Drag files onto the note, or click Add Files….")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(note.attachments) { attachment in
                            AttachmentTile(attachment: attachment, url: notes.url(of: attachment, in: note.id))
                                .contextMenu {
                                    Button("Open") { NSWorkspace.shared.open(notes.url(of: attachment, in: note.id)) }
                                    Button("Remove…", role: .destructive) { removing = attachment }
                                }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .confirmationDialog(
            "Remove “\(removing?.fileName ?? "")”?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { attachment in
            Button("Remove", role: .destructive) { notes.removeAttachment(attachment.id, from: note.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Tug deletes its copy in the note.")
        }
        .alert("Can’t attach some files", isPresented: Binding(get: { !copier.failures.isEmpty }, set: { if !$0 { copier.failures = [] } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(copier.failures.map { "\($0.fileName): \($0.reason)" }.joined(separator: "\n"))
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        copier.add(panel.urls, to: note.id, in: notes)
    }
}

/// One attachment: a picture of the file, its name and its size. A double-click opens it.
private struct AttachmentTile: View {
    let attachment: NoteAttachment
    let url: URL

    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(url: url)
            Text(attachment.fileName)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(ByteCountFormatter.string(fromByteCount: attachment.size, countStyle: .file))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(6)
        .contentShape(.rect)
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .help("Double-click to open \(attachment.fileName)")
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Open") { NSWorkspace.shared.open(url) }
    }
}

/// A picture of the file from Quick Look, and its icon until then or when there is none.
private struct Thumbnail: View {
    let url: URL
    @Environment(\.displayScale) private var scale
    @State private var picture: NSImage?

    var body: some View {
        Image(nsImage: picture ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 48, height: 48)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(
                    fileAt: url, size: CGSize(width: 48, height: 48), scale: scale, representationTypes: .thumbnail
                )
                picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            }
    }
}
