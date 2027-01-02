import SwiftUI

/// A bar that is filled to a share from 0 to 1. The number next to it says the same, so VoiceOver doesn't read the bar.
struct Meter: View {
    /// A bar is never the only sign of a level: a line with a symbol and words goes with it.
    enum Level: Sendable {
        case normal, warning, critical

        /// For the line with the words.
        var symbol: String { self == .critical ? "exclamationmark.octagon" : "exclamationmark.triangle" }
    }

    let share: Double
    let level: Level
    /// 8 points in a box, and 4 in the list.
    let height: CGFloat

    init(share: Double, level: Level = .normal, height: CGFloat = 8) {
        self.share = share
        self.level = level
        self.height = height
    }

    var body: some View {
        GeometryReader { space in
            let filled = min(max(share, 0), 1)
            ZStack(alignment: .leading) {
                // The track is a lighter step of the fill, so the whole bar says the level.
                Capsule().fill(color.opacity(0.2))
                if filled > 0 { Capsule().fill(color).frame(width: max(height, space.size.width * filled)) }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch level {
        case .normal: .accentColor
        case .warning: .yellow
        case .critical: .red
        }
    }
}

/// A label, one large number with a word, a bar, and small lines.
struct NumberBox: View {
    let label: String
    let symbol: String
    let value: String
    let word: String
    let share: Double
    let level: Meter.Level
    let lines: [String]
    /// What the level means, in words. It shows with a sign of its own.
    let alert: String?

    init(label: String, symbol: String, value: String, word: String, share: Double, level: Meter.Level = .normal, lines: [String], alert: String? = nil) {
        self.label = label
        self.symbol = symbol
        self.value = value
        self.word = word
        self.share = share
        self.level = level
        self.lines = lines
        self.alert = alert
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label { Text(label) } icon: { Image(systemName: symbol).accessibilityHidden(true) }
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(size: 26, weight: .semibold))
                if !word.isEmpty { Text(word).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .padding(.top, 2)
            Meter(share: share, level: level).padding(.top, 8)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(lines, id: \.self) { Text($0).foregroundStyle(.secondary) }
                if let alert {
                    Label(alert, systemImage: level.symbol)
                }
            }
            .font(.callout)
            .lineLimit(1)
            .padding(.top, 7)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
