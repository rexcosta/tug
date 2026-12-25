import Charts
import DashboardCore
import SwiftUI

/// A bar for each part of the time. The last one is lighter, because its part isn't over. One that couldn't be read is a question
/// mark, so that it doesn't look like a day without crashes.
struct CrashChart: View {
    let bars: [CrashBar]
    let period: CrashPeriod
    let kind: CrashKind
    let isReading: Bool
    /// Of the plot, without the numbers at its side.
    @State private var width: CGFloat = 0
    @State private var hovered: Int?

    var body: some View {
        let ticks = axisTicks(upTo: bars.compactMap(\.events).max() ?? 0), highest = ticks.last ?? 1
        // Without a format of its own, the axis would say "1.5E8" for 150 million. Two digits are enough for every tick.
        let format: IntegerFormatStyle<Int> = highest < 10_000 ? .number : .number.notation(.compactName)

        Chart {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                if let events = bar.events {
                    BarMark(x: .value("Time", Double(index)), y: .value(kind.eventsTitle, events), width: .fixed(barWidth))
                        .foregroundStyle(.tint)
                        .opacity((index == bars.count - 1 ? 0.5 : 1) * (index == hovered ? 0.8 : 1))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                        .accessibilityLabel(time(of: bar))
                        .accessibilityValue(kind.text(events))
                } else if !isReading {
                    PointMark(x: .value("Time", Double(index)), y: .value(kind.eventsTitle, 0))
                        .symbol { Text("?").foregroundStyle(Color.secondary).offset(y: -10) }
                        .accessibilityLabel(time(of: bar))
                        .accessibilityValue("Unknown")
                }
            }
            if let hovered, bars.indices.contains(hovered), bars[hovered].events != nil || !isReading {
                RuleMark(x: .value("Time", Double(hovered)))
                    .foregroundStyle(.clear)
                    // Beside its bar, on the side with more room.
                    .annotation(
                        position: hovered < bars.count / 2 ? .trailing : .leading, alignment: .top, spacing: barWidth / 2 + 6,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                    ) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(bars[hovered].events.map(kind.text) ?? "Unknown").fontWeight(.semibold).foregroundStyle(Color.primary)
                            Text(time(of: bars[hovered])).foregroundStyle(Color.secondary)
                        }
                        .font(.callout)
                        .padding(8)
                        .background(.background, in: .rect(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }
                    }
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: -0.5...Double(bars.count) - 0.5)
        .chartYScale(domain: 0...highest)
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel(format: format)
            }
        }
        .chartXAxis {
            AxisMarks(values: labels.map(\.position)) { value in
                // A time is between two bars, and a day is under its bar.
                if period == .day { AxisTick() }
                AxisValueLabel(anchor: .top) { Text(labels[value.index].text) }
            }
        }
        .overlay {
            if isReading, bars.allSatisfy({ $0.events == nil }) { ProgressView().controlSize(.small) }
        }
        .chartOverlay { chart in
            GeometryReader { geometry in
                if let frame = chart.plotFrame.map({ geometry[$0] }) {
                    Rectangle()
                        .fill(.clear)
                        .contentShape(.rect)
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase, frame.contains(point), !bars.isEmpty else { return hovered = nil }
                            hovered = min(Int((point.x - frame.minX) / frame.width * CGFloat(bars.count)), bars.count - 1)
                        }
                        .onChange(of: frame.width, initial: true) { width = frame.width }
                }
            }
        }
    }

    /// Thin, with room between them.
    private var barWidth: CGFloat { max(2, min(24, width / CGFloat(max(bars.count, 1)) * 0.7)) }

    /// Under the middle of a day or a week, and under the start of 3 hours. Those that don't fit are left out.
    private var labels: [(position: Double, text: String)] {
        switch period {
        case .day:
            stride(from: 2, to: bars.count, by: 2).map { (Double($0) - 0.5, clockTime(bars[$0].time.start)) }
        case .week:
            bars.indices.map { (Double($0), bars[$0].time.start.formatted(.dateTime.weekday(.abbreviated).day())) }
        case .month:
            // The last day has no room for its own.
            stride(from: bars.count - 3, through: 0, by: -5).map { (Double($0), date($0)) }
        case .quarter:
            stride(from: bars.count - 1, through: 0, by: -2).map { (Double($0), date($0)) }
        }
    }

    private func date(_ index: Int) -> String { bars[index].time.start.formatted(.dateTime.day().month(.abbreviated)) }

    /// "Wednesday, 23 December", or for the last bar "Thursday, 24 December, until 10:20".
    private func time(of bar: CrashBar) -> String {
        let (start, end) = (bar.time.start, bar.time.end)
        let text: String
        switch period {
        case .day:
            let day = start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            return "\(day), \(clockTime(start)) – \(clockTime(end))"
        case .week, .month: text = start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        // Its last day, and not the start of the next one.
        case .quarter: text = (start..<end.addingTimeInterval(-1)).formatted(.interval.day().month(.abbreviated))
        }
        return bar.id == bars.last?.id ? "\(text), until \(clockTime(end))" : text
    }
}
