import StorageFeature
import SwiftUI

/// What every window has around it: the state of Tug's folder until it is open, and a bar when something can't be saved.
struct FolderWindow<Content: View>: View {
    let start: Start
    @ViewBuilder let content: (Features) -> Content

    var body: some View {
        Group {
            if let features = start.features {
                content(features).savingProblem(of: features.storage)
            } else {
                DataFolderView(folder: start.folder) { Task { await start.open() } }
            }
        }
        // Here, so that it also works while the folder isn't open.
        .attachesWindowOpener()
        .environment(start.windows)
    }
}
