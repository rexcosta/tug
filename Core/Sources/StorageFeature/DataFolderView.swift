import Shared
import SwiftUI

/// What a window shows until Tug's folder is open.
public struct DataFolderView: View {
    let folder: DataFolder
    let open: () -> Void
    let use: () -> Void
    /// Normally it takes a moment too short to see. Something that only flashes would look like a mistake.
    @State private var isSlow = false

    public init(folder: DataFolder, open: @escaping () -> Void, use: @escaping () -> Void) {
        (self.folder, self.open, self.use) = (folder, open, use)
    }

    public var body: some View {
        // No `Group`: while it is empty, SwiftUI wouldn't start the task.
        ZStack {
            if let problem = folder.problem {
                ContentUnavailableView {
                    Label(problem.title, systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(problem.text(of: folder.place ?? folder.home))
                } actions: {
                    Button("Try Again", action: open)
                        .buttonStyle(.borderedProminent)
                        .disabled(folder.isOpening)
                }
            } else if folder.question != nil {
                Button("Use This Folder", action: use).disabled(folder.isOpening)
            } else if isSlow {
                ProgressView("Opening your data…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(1))
            isSlow = true
        }
    }
}

extension DataFolder.Problem {
    var title: String {
        switch self {
        case .inUse: "Another Tug Is Open"
        case .newer: "Your Data Needs a Newer Tug"
        case .notFound: "Tug Can’t Find Your Data"
        case .noAccess: "Tug Can’t Use Your Folder"
        case .failed: "Can’t Open Your Data"
        }
    }

    func text(of place: URL) -> String {
        let place = (place.path as NSString).abbreviatingWithTildeInPath
        return switch self {
        case .inUse: "Only one can use your data at a time. Quit the other one, then try again."
        case .newer: "A newer version of Tug has changed it. This one leaves it as it is."
        case .notFound: "It isn’t in \(place). The folder was moved or deleted, or its disk isn’t connected."
        case .noAccess: "macOS doesn’t let Tug use \(place)."
        case .failed(let reason): "\(reason)\nTug keeps your data in \(place)."
        }
    }
}

extension View {
    /// Says under the content of a window that Tug can't save something, or couldn't understand a file. Tug goes on in both cases.
    public func folderProblems(of storage: FolderStorage) -> some View {
        // No `safeAreaInset`: a split view would go on under it.
        VStack(spacing: 0) {
            self.frame(maxHeight: .infinity)
            if let problem = storage.problem {
                ProblemBar(text: "Tug can’t save your data: \(problem)") {
                    Button("Try Again") { storage.save() }
                        .help("Tug also tries again by itself.")
                }
            }
            ForEach(storage.unreadable, id: \.self) { name in
                ProblemBar(text: "Tug can’t read “\(name)”, and started without it.") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([storage.url(of: name)]) }
                    Button("OK") { storage.unreadable.removeAll { $0 == name } }
                }
            }
        }
    }
}

private struct ProblemBar<Buttons: View>: View {
    let text: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                Text(text).lineLimit(2).help(text)
                Spacer()
                buttons
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}
