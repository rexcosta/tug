import SwiftUI

extension View {
    /// A color that gives way to the selection's own text color, where a colored text
    /// on the accent color could not be read.
    public func rowColor(_ style: some ShapeStyle) -> some View {
        modifier(RowColor(style: style))
    }
}

private struct RowColor<Style: ShapeStyle>: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence
    let style: Style

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(style))
    }
}
