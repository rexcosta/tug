import AppKit
import QuickLookThumbnailing
import SwiftUI

/// A picture of the file from Quick Look, and its icon until then or when there is none.
struct Thumbnail: View {
    let url: URL
    let size: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var picture: NSImage?

    var body: some View {
        Image(nsImage: picture ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(
                    fileAt: url, size: CGSize(width: size, height: size), scale: scale, representationTypes: .thumbnail
                )
                picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            }
    }
}
