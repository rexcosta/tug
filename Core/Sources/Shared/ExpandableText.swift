import SwiftUI

/// The first lines of a text, and the rest with a button.
public struct ExpandableText: View {
    private static let shortLines = 12

    let text: String
    @State private var isExpanded = false
    /// The height of the text as shown, and of the whole text at the same width: the second is
    /// greater when the line limit cuts the text, however its lines wrap.
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    private var isCut: Bool { fullHeight > shownHeight + 1 }

    public init(text: String) { self.text = text }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .lineLimit(isExpanded ? nil : Self.shortLines)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topLeading) {
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hidden()
                        .background(HeightReader(height: $fullHeight))
                }
                .background(HeightReader(height: $shownHeight))
            if isExpanded || isCut {
                Button(isExpanded ? "Show Less" : "Show More") { isExpanded.toggle() }
                    .buttonStyle(.link)
            }
        }
    }
}

/// Writes the height that its view gets.
private struct HeightReader: View {
    @Binding var height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Color.clear
                .onAppear { height = geometry.size.height }
                .onChange(of: geometry.size.height) { _, newHeight in height = newHeight }
        }
    }
}
