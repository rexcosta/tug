import StorageFeature
import SwiftUI

/// What every window has around it: the state of Tug's folder until it is open, and after that a bar for each problem with it.
struct FolderWindow<Content: View>: View {
    let start: Start
    @ViewBuilder let content: (Features) -> Content

    var body: some View {
        Group {
            if let features = start.features {
                content(features).folderProblems(of: features.storage)
            } else {
                DataFolderView(folder: start.folder) {
                    Task { await start.open() }
                } use: {
                    Task { await start.open { await $0.use(isSure: true) } }
                }
            }
        }
        // Here, so that it also works while the folder isn't open.
        .attachesWindowOpener()
        .environment(start.windows)
    }
}
