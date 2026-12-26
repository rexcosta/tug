import SwiftUI

/// The header of a section, with a number or a word at its end.
struct SectionTitle: View {
    let title: String
    let detail: String?

    init(_ title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let detail { Text(detail).monospacedDigit() }
        }
        .padding(.trailing, 10)
    }
}

/// A line that is no row.
struct ListNote: View {
    let text: String
    let isProblem: Bool

    init(_ text: String, isProblem: Bool = false) {
        self.text = text
        self.isProblem = isProblem
    }

    var body: some View {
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
