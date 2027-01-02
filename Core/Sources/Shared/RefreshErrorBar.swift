import SwiftUI

/// Why the last refresh failed, under what an earlier one read.
public struct RefreshErrorBar: View {
    let message: String
    let detail: String?
    let lastGood: Date?

    /// `detail` is what a tool said about it. Only the pointer shows it.
    public init(message: String, detail: String? = nil, lastGood: Date?) {
        self.message = message
        self.detail = detail
        self.lastGood = lastGood
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Refresh failed", systemImage: "exclamationmark.triangle.fill")
                .fontWeight(.medium)
            Text(message).lineLimit(3)
            if let lastGood {
                Text("Last good refresh \(clockTime(lastGood))").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.red.opacity(0.12))
        .help([message, detail].compactMap(\.self).joined(separator: "\n\n"))
    }
}
