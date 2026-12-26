import AppKit
import SwiftUI

/// The head of a step in a setup screen.
public struct StepHeader: View {
    let symbol: String
    let title: String
    let text: String

    public init(symbol: String, title: String, text: String) {
        self.symbol = symbol
        self.title = title
        self.text = text
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 44))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        VStack(spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A command to run in Terminal, with a button that copies it.
public struct CommandRow: View {
    let command: String
    @State private var isCopied = false

    public init(command: String) { self.command = command }

    public var body: some View {
        HStack {
            Text(command)
                .monospaced()
                .textSelection(.enabled)
            Spacer()
            Button(isCopied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                isCopied = true
            }
            .controlSize(.small)
            .accessibilityLabel("Copy \(command)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}
