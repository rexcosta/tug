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

/// Says how many entries of a file Tug can't read. Nothing shows when it can read all.
public struct UnreadableLine: View {
    let count: Int
    let name: String
    let file: String?

    /// `name`: what one of them is, such as "reminder". `file`: where the name alone could also mean something else.
    public init(_ count: Int, _ name: String, in file: String? = nil) {
        self.count = count
        self.name = name
        self.file = file
    }

    public var body: some View {
        if count > 0 {
            let names = count == 1 ? name : "\(name)s", place = file.map { " in \($0)" } ?? ""
            Label("\(count) \(names)\(place) can’t be read", systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .help("Tug leaves \(count == 1 ? "it" : "them") unchanged in its folder.")
        }
    }
}
