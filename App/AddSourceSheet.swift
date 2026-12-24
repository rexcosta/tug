import DashboardCore
import SwiftUI

/// Asks for the address of a website or of its feed, and then for one of its feeds when the website has several.
struct AddSourceSheet: View {
    @Environment(NewsStore.self) private var news
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    /// The feeds of the website, when it has several.
    @State private var feeds: [FoundFeed] = []
    @State private var chosen: FoundFeed.ID?
    @State private var error: String?
    /// Reads the website. Nothing is added once it is cancelled.
    @State private var reading: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Source").font(.headline)
            Text(feeds.isEmpty
                ? "Paste the address of a website or of its feed, such as swift.org/blog."
                : "This website has several feeds. Choose one.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if feeds.isEmpty {
                TextField("Address", text: $address)
                    .onSubmit(add)
            } else {
                List(feeds, selection: $chosen) { feed in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feed.title ?? "Feed").lineLimit(1)
                        Text(feed.url.absoluteString).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .frame(height: 180)
            }
            if let error {
                Text(error)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if reading != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) {
                    // Not only when the sheet is gone: an answer that comes while it closes must add nothing.
                    reading?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onDisappear { reading?.cancel() }
    }

    private var canAdd: Bool {
        reading == nil && (feeds.isEmpty ? !address.trimmingCharacters(in: .whitespaces).isEmpty : chosen != nil)
    }

    private func add() {
        guard canAdd else { return }
        let feed = feeds.first { $0.id == chosen }
        error = nil
        reading = Task {
            let added = if let feed { await news.add(feed) } else { await news.add(address) }
            guard !Task.isCancelled else { return }
            reading = nil
            switch added {
            case .source: dismiss()
            case .choices(let found): feeds = found
            case .failed(let reason): error = reason
            }
        }
    }
}
