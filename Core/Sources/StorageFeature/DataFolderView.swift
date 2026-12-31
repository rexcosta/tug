import Shared
import SwiftUI

/// What a window shows until Tug's folder is open: the question where it is, or what is wrong with it.
public struct DataFolderView: View {
    /// Something that can open the folder.
    public typealias Step = @MainActor (DataFolder) async -> FolderStorage?

    let folder: DataFolder
    let chooseFolder: () -> URL?
    let take: (@escaping Step) -> Void
    /// Normally it takes a moment too short to see. Something that only flashes would look like a mistake.
    @State private var isSlow = false
    @Environment(\.openURL) private var openURL

    public init(folder: DataFolder, take: @escaping (@escaping Step) -> Void) {
        self.init(folder: folder, chooseFolder: Self.askForFolder, take: take)
    }

    init(folder: DataFolder, chooseFolder: @escaping () -> URL?, take: @escaping (@escaping Step) -> Void) {
        (self.folder, self.chooseFolder, self.take) = (folder, chooseFolder, take)
    }

    public var body: some View {
        // No `Group`: while it is empty, SwiftUI wouldn't start the task.
        ZStack {
            if folder.isMoving {
                ProgressView("Moving your data…")
            } else if let screen = FolderScreen(of: folder) {
                ContentUnavailableView {
                    Label(screen.title, systemImage: screen.symbol)
                } description: {
                    Text(screen.text)
                } actions: {
                    HStack {
                        ForEach(screen.buttons, id: \.self) { button in
                            if button == screen.buttons.last {
                                Button(button.title) { press(button) }.buttonStyle(.borderedProminent)
                            } else {
                                Button(button.title) { press(button) }
                            }
                        }
                    }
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

    private func press(_ button: FolderScreen.Button) {
        switch button {
        case .choose:
            // Here, and not in a step: Tug would hang when a panel opens from a task.
            if let chosen = chooseFolder() { take { await $0.use(chosen) } }
        case .useUsual: take { await $0.use() }
        case .useData(let place), .startEmpty(let place): take { await $0.use(place, isSure: true) }
        case .useAsItIs: take { await $0.useAsItIs() }
        case .putBack: take { await $0.putBack() }
        case .openSettings: openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
        case .tryAgain: take { await $0.tryAgain() }
        }
    }

    private static func askForFolder() -> URL? {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.prompt = "Choose"
        panel.message = "Tug makes a folder of its own in it, unless it is empty or has data of Tug already."
        panel.directoryURL = .homeDirectory
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension View {
    /// Says under the content of a window that Tug can't save something, or couldn't understand a file. Tug goes on in both cases.
    public func folderProblems(of storage: FolderStorage, in folder: DataFolder) -> some View {
        // No `safeAreaInset`: a split view would go on under it.
        VStack(spacing: 0) {
            self.frame(maxHeight: .infinity)
            if let problem = storage.problem {
                ProblemBar(text: "Tug can’t save your data: \(problem)") {
                    Button("Try Again") { storage.save() }
                        .help("Tug also tries again by itself.")
                }
            }
            if let problem = folder.stepProblem {
                ProblemBar(text: "Tug couldn’t go back to the older version, and nothing has changed: \(problem)") {
                    Button("OK") { folder.stepProblem = nil }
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
