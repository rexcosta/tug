import Shared
import SwiftUI

/// "Is my disk filling up, and what can I get back?" How much is free, and what the last scan found. Only its button starts a scan.
public struct DiskSpaceWidget: DashboardWidget {
    let cleanup: CleanupStore

    public init(cleanup: CleanupStore) { self.cleanup = cleanup }

    public var id: String { "cleanup.space" }
    public var title: String { "Disk Space" }
    public var symbol: String { "internaldrive" }
    public var windowID: String? { CleanupWindow.id }

    public var state: WidgetState { cleanup.space == nil ? .loading : .ready }
    public var content: some View { DiskSpaceCard(cleanup: cleanup) }

    public var problem: String? { cleanup.spaceProblem }
    public var readAt: Date? { cleanup.space?.readAt }
    public var refreshInterval: Duration? { .seconds(5 * 60) }
    public func refresh() async { await cleanup.refreshSpace() }
}

/// What the card shows under the free space.
struct ScanSummary: Equatable {
    /// What the last scan found.
    var groups: [CleanupGroup] = []
    /// What there is to know about that. Nil when the groups say it all.
    var note: String?
    var isProblem = false
    /// At the bottom, with the button.
    var line: String?
    /// Its title. Nil when there is no button.
    var button: String?
}

extension ScanSummary {
    @MainActor init(of cleanup: CleanupStore, now: Date) {
        let state = cleanup.scanState
        // Until a scan got to its end, this is only a part, and nobody could tell.
        if cleanup.scannedAt != nil || state == .running { groups = cleanup.groups }

        switch state {
        case .notAllowed:
            note = "Choose where Tug may look to see what you can get back."
            return
        case .running:
            line = "Looking for what you can clean…"
            return
        case .due where groups.isEmpty:
            (line, button) = ("Scan to see what you can get back.", "Scan")
            return
        case .failed(let problem):
            (note, isProblem) = ("Tug can’t scan: \(problem)", true)
        case .due where cleanup.couldntLookEverywhere, .partial:
            (note, isProblem) = (groups.isEmpty ? "Tug found nothing, but it couldn’t look everywhere." : "Tug couldn’t look everywhere.", true)
        case .due, .complete:
            note = groups.isEmpty ? "Tug found nothing in what you allowed." : nil
        }
        // Nothing scans by itself, and Tug can stay open for days.
        line = cleanup.scannedAt.map { "Scanned \(Calendar.current.isDate($0, inSameDayAs: now) ? clockTime($0) : ago($0, now: now))" }
        button = "Scan Again"
    }
}

private struct DiskSpaceCard: View {
    let cleanup: CleanupStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let space = cleanup.space { FreeSpace(space: space) }
            // "Scanned 10:42" is wrong the next day.
            TimelineView(.everyMinute) { time in LastScan(cleanup: cleanup, summary: ScanSummary(of: cleanup, now: time.date)) }
        }
    }
}

private struct FreeSpace: View {
    let space: DiskSpace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if space.isLow {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .help("Less than a tenth is free.")
                        .accessibilityLabel("Less than a tenth is free")
                }
                Text("\(fileSize(space.free)) free of \(fileSize(space.total))")
            }
            // Not a gauge of macOS, which is gray while another window is in front.
            GeometryReader { bar in
                Capsule().fill(space.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.tint)).frame(width: bar.size.width * space.used)
            }
            .frame(height: 6)
            .background(.quaternary, in: .capsule)
            .accessibilityHidden(true)
        }
    }
}

private struct LastScan: View {
    @Environment(\.widgetWindow) private var window
    let cleanup: CleanupStore
    let summary: ScanSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                WidgetRows(summary.groups) { group in
                    WidgetRow { window?.open() } label: {
                        HStack(spacing: 0) {
                            Text(group.kind.title).lineLimit(1)
                            Spacer(minLength: 8)
                            CleanupSize(bytes: group.bytes).foregroundStyle(.secondary)
                        }
                    }
                }
                if let note = summary.note {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if summary.isProblem {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).accessibilityHidden(true)
                        }
                        Text(note).foregroundStyle(.secondary).lineLimit(2).help(note)
                    }
                }
                if cleanup.access.isEmpty { SettingsLink { Text("Choose What Tug May Clean…") }.padding(.top, 4) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                if cleanup.isScanning { ProgressView().controlSize(.small) }
                if let line = summary.line { Text(line).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                if let button = summary.button {
                    Button(button) { Task { await cleanup.scan() } }.disabled(cleanup.progress != nil)
                }
            }
            // So that the text stays where it is when the button goes.
            .frame(minHeight: 24)
        }
    }
}
