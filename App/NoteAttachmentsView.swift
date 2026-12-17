import AppKit
import DashboardCore
import QuickLookThumbnailing
import SwiftUI

/// The attachments of one note, under its text: a picture of each, with its name and size. The Notes
/// window says which files could not be attached.
struct NoteAttachmentsView: View {
    @Environment(NoteStore.self) private var notes
    let note: Note
    /// The attachment the person is asked about before it is removed.
    @State private var removing: NoteAttachment?

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Attachments").font(.headline)
                Spacer()
                if notes.copying[note.id] != nil {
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
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        let files = panel.urls
        Task { await notes.addAttachments(files, to: note.id) }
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
