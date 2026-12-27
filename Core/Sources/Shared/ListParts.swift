import SwiftUI

/// The header of a section, with a number or a word at its end.
public struct SectionTitle: View {
    let title: String
    let detail: String?

    public init(_ title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }

    public var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let detail { Text(detail).monospacedDigit() }
        }
        .padding(.trailing, 10)
    }
}

/// A line that is no row.
public struct ListNote: View {
    let text: String
    let isProblem: Bool

    public init(_ text: String, isProblem: Bool = false) {
        self.text = text
        self.isProblem = isProblem
    }

    public var body: some View {
        Group {
            if isProblem { Label(text, systemImage: "exclamationmark.triangle") } else { Text(text) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        // A list like this one cuts the text of a label after its first line.
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .selectionDisabled()
    }
}
