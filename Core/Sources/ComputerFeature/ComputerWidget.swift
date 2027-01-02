import Shared
import SwiftUI

/// "What makes my Mac slow?" How much memory is free, how busy the processor is, and what uses the most memory.
public struct ComputerWidget: DashboardWidget {
    let computer: ComputerStore

    public init(computer: ComputerStore) { self.computer = computer }

    public var id: String { "computer.mac" }
    public var title: String { "Computer" }
    public var symbol: String { "desktopcomputer" }
    public var windowID: String? { ComputerWindow.id }

    public var state: WidgetState { computer.glance == nil ? .loading : .ready }
    public var content: some View { ComputerCard(computer: computer) }

    public var problem: String? { computer.problem }
    public var readAt: Date? { computer.glance?.at }
    /// The window reads every 2 seconds. This one is there all day.
    public var refreshInterval: Duration? { .seconds(10) }
    public func refresh() async { await computer.look() }
    public var isQuick: Bool { true }
}

private struct ComputerCard: View {
    @Environment(\.widgetWindow) private var window
    let computer: ComputerStore

    var body: some View {
        if let glance = computer.glance {
            VStack(alignment: .leading, spacing: 8) {
                GlanceNumbers(numbers: glance.numbers)
                WidgetRows(glance.rows) { row in
                    WidgetRow {
                        computer.selection = .row(row.id)
                        window?.open()
                    } label: {
                        HStack(spacing: 6) {
                            RowPicture(kind: row.id, size: 16)
                            Text(computer.title(of: row.id)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(memoryText(row.memory)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .help(computer.help(for: row))
                }
            }
        }
    }
}

/// The memory and the processor, each with a bar.
private struct GlanceNumbers: View {
    let numbers: MacNumbers

    private static let labelWidth: CGFloat = 64, gap: CGFloat = 9

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("Memory", share: numbers.memoryShare, level: numbers.memoryLevel, free)
            if let alert = numbers.memoryAlert {
                Label(alert, systemImage: numbers.memoryLevel.symbol).padding(.leading, Self.labelWidth + Self.gap)
            }
            line("Processor", share: (numbers.processor ?? 0) / 100, level: .normal, numbers.busy.map { "\($0) busy" } ?? "–")
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var free: String { "\(memoryText(numbers.memoryFree, of: numbers.memory)) free" }

    private func line(_ label: String, share: Double, level: Meter.Level, _ text: String) -> some View {
        HStack(spacing: Self.gap) {
            Text(label).foregroundStyle(.secondary).frame(width: Self.labelWidth, alignment: .leading)
            Meter(share: share, level: level, height: 4)
            // As wide as the longer of the two texts, so that both bars have the same length.
            Text(free).hidden().overlay(alignment: .trailing) { Text(text) }
        }
        .monospacedDigit()
    }
}
