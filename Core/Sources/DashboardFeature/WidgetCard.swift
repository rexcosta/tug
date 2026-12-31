import Shared
import SwiftUI

/// What is the same for all widgets: the title, and what shows when there is no content, or only an old one.
struct WidgetCard<Widget: DashboardWidget>: View {
    let widget: Widget
    /// Nil when the feature has none.
    let window: WidgetWindow?
    let isRefreshing: Bool
    let refresh: () -> Void

    var body: some View {
        let state = widget.state

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let window { Button(action: window.open) { title }.buttonStyle(.plain) } else { title }
                Spacer(minLength: 0)
                // The first reading has a spinner in the middle.
                if isRefreshing, state != .loading || widget.problem != nil { ProgressView().controlSize(.mini) }
            }
            .frame(height: 18)
            Group {
                switch state {
                case .needsSetup(let text, let button):
                    CardMessage(text) { Button(button) { widget.setUp(); window?.open() } }
                case .loading:
                    if let problem = widget.problem {
                        CardMessage(problem, symbol: "exclamationmark.triangle") { Button("Try Again", action: refresh).disabled(isRefreshing) }
                    } else {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .empty(let text):
                    CardMessage(text)
                case .ready:
                    widget.content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            if let problem = widget.problem, state.isAnswer { OldDataNote(problem: problem, readAt: widget.readAt) }
        }
        .padding(14)
        // Room for five rows of two lines, and the line that counts the others. Of content that is too high, the end is cut.
        .frame(height: 280, alignment: .top)
        .background(.quaternary.opacity(0.4))
        .clipShape(.rect(cornerRadius: 10))
        .environment(\.widgetWindow, window)
    }

    private var title: some View {
        HStack(spacing: 6) {
            Image(systemName: widget.symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            Text(widget.title).font(.headline).lineLimit(1)
            if window != nil { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary).accessibilityHidden(true) }
        }
        .contentShape(.rect)
    }
}

extension WidgetState {
    /// Something was read, so it can be old.
    fileprivate var isAnswer: Bool {
        switch self {
        case .empty, .ready: true
        case .needsSetup, .loading: false
        }
    }
}

/// Words in the middle of the card, and what the person can do about it.
private struct CardMessage<Actions: View>: View {
    let text: String
    let symbol: String?
    let actions: Actions

    init(_ text: String, symbol: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.text = text
        self.symbol = symbol
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).accessibilityHidden(true) }
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(5)
            actions
        }
        .frame(maxWidth: 260, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}

/// Under what an earlier reading found.
private struct OldDataNote: View {
    let problem: String
    let readAt: Date?

    var body: some View {
        let text = readAt.map { "\(problem) Last good refresh \(clockTime($0))." } ?? problem

        Label { Text(text).lineLimit(2) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow) }
            .font(.callout)
            .foregroundStyle(.secondary)
            .help(text)
    }
}
