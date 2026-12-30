import Shared
import SwiftUI

/// What a window shows until Tug's folder is open.
public struct DataFolderView: View {
    let folder: DataFolder
    let open: () -> Void
    /// Normally it takes a moment too short to see. Something that only flashes would look like a mistake.
    @State private var isSlow = false

    public init(folder: DataFolder, open: @escaping () -> Void) { (self.folder, self.open) = (folder, open) }

    public var body: some View {
        // No `Group`: while it is empty, SwiftUI wouldn't start the task.
        ZStack {
            if let problem = folder.problem {
                ContentUnavailableView {
                    Label(problem.title, systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(problem.text(of: folder.place))
                } actions: {
                    Button("Try Again", action: open)
                        .buttonStyle(.borderedProminent)
                        .disabled(folder.isOpening)
                }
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
        case .failed: "Can’t Open Your Data"
        }
    }

    func text(of place: URL) -> String {
        switch self {
        case .inUse: "Only one can use your data at a time. Quit the other one, then try again."
        case .newer: "A newer version of Tug has changed it. This one leaves it as it is."
        case .failed(let reason): "\(reason)\nTug keeps your data in \((place.path as NSString).abbreviatingWithTildeInPath)."
        }
    }
}

extension View {
    /// Says under the content of a window that Tug can't save something. Tug goes on, and has it in memory.
    public func savingProblem(of storage: FolderStorage) -> some View {
        // No `safeAreaInset`: a split view would go on under it.
        VStack(spacing: 0) {
            self.frame(maxHeight: .infinity)
            if let problem = storage.problem {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)
                    Text("Tug can’t save your data: \(problem)").lineLimit(2)
                    Spacer()
                    Button("Try Again") { storage.save() }
                        .help("Tug also tries again by itself.")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
    }
}
