import AppKit
import DashboardCore
import SwiftUI

/// What Tug found in the allowed places, and what of it to delete. It needs no GitHub, so it works while the dashboard shows the
/// setup steps.
struct CleanupWindow: View {
    @Environment(CleanupStore.self) private var cleanup

    var body: some View {
        let groups = cleanup.groups

        VStack(spacing: 0) {
            if cleanup.hasMessages {
                CleanupMessages()
                Divider()
            }
            Group {
                if groups.isEmpty { NothingToClean() } else { CleanupList(groups: groups) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSubtitle(cleanup.scannedAt.map { "Scanned \(clockTime($0))" } ?? "")
        .attachesWindowOpener()
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(cleanup)
        .task(id: cleanup.scanTrigger) { await cleanup.scan() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .help("Choose what Tug may clean (⌘,)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { cleanup.scanAgain() } label: {
                    if cleanup.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(cleanup.isScanning || cleanup.access.isEmpty)
                .help("Scan again (⌘R)")
            }
        }
    }
}

private extension CleanupStore {
    var hasMessages: Bool { !unreadFolders.isEmpty || !silentTools.isEmpty }
}

/// Why the list is empty.
private struct NothingToClean: View {
    @Environment(CleanupStore.self) private var cleanup

    var body: some View {
        if cleanup.access.isEmpty {
            ContentUnavailableView {
                Label("Nothing Allowed Yet", systemImage: "internaldrive")
            } description: {
                Text("Choose the project folders and the tools that Tug may look in and clean.")
            } actions: {
                SettingsLink { Text("Choose What Tug May Clean…") }.buttonStyle(.borderedProminent)
            }
        } else if cleanup.isScanning || isBeforeTheFirstScan {
            ProgressView("Looking for what you can clean…")
        } else if let problem = cleanup.scanProblem {
            ContentUnavailableView("Can’t Scan", systemImage: "internaldrive", description: Text(problem))
        } else if cleanup.hasMessages {
            ContentUnavailableView("Nothing Found", systemImage: "internaldrive", description: Text("Tug couldn’t look everywhere."))
        } else {
            ContentUnavailableView("Nothing to Clean", systemImage: "internaldrive", description: Text("Tug found nothing in what you allowed."))
        }
    }

    /// The window shows for a moment before its scan starts. "Nothing to Clean" would be wrong then.
    private var isBeforeTheFirstScan: Bool { cleanup.scannedAt == nil && cleanup.scanProblem == nil }
}

// MARK: - Messages

/// Where Tug couldn't look. Otherwise a locked folder would look like one with nothing to clean.
private struct CleanupMessages: View {
    @Environment(CleanupStore.self) private var cleanup
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(cleanup.unreadFolders) { folder in
                    CleanupMessage(text: "Tug can’t read \(folder.path.withTilde).", reason: folder.problem?.text ?? "") {
                        if cleanup.access.folders.contains(where: { $0.id == folder.id }) {
                            Button("Choose Again…") { cleanup.access.chooseAgain(folder) }
                        }
                    }
                }
                ForEach(cleanup.silentTools) { tool in
                    CleanupMessage(text: "Tug can’t ask \(tool.tool).", reason: tool.reason) {}
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        // As high as its messages, so that many of them leave room for the list.
        .frame(height: min(height, 160))
    }
}

private struct CleanupMessage<Actions: View>: View {
    let text: String
    let reason: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(text)
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .help(reason)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
    }
}

// MARK: - The list

private struct CleanupList: View {
    let groups: [CleanupGroup]

    var body: some View {
        // "Changed 5 min ago" stays right while the window is open.
        TimelineView(.everyMinute) { time in
            List(groups) { group in
                Section {
                    ForEach(group.rows) { CleanupRowView(row: $0, hasTicks: group.kind != .onlyShown, now: time.date) }
                } header: {
                    HStack {
                        Text(group.kind.title)
                        Spacer()
                        Text(fileSize(group.bytes)).monospacedDigit()
                    }
                }
            }
        }
    }
}

/// All that a rule found. It opens to show each folder and file.
private struct CleanupRowView: View {
    let row: CleanupRow
    let hasTicks: Bool
    let now: Date

    var body: some View {
        // What a tool keeps to itself is one thing without a place, so there is nothing more to show.
        if row.things.contains(where: { $0.url != nil }) {
            DisclosureGroup {
                ForEach(row.things) { CleanupThingView(thing: $0, hasTick: hasTicks, now: now) }
            } label: {
                label(count: row.things.count)
            }
        } else {
            label(count: nil)
        }
    }

    private func label(count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if hasTicks { CleanupRowTick(row: row) }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                if !row.note.isEmpty {
                    Text(markdown: row.note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(Text(markdown: row.note))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let count {
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel(count == 1 ? "1 item" : "\(count) items")
            }
            CleanupSize(bytes: row.bytes)
        }
        .padding(.vertical, 2)
    }
}

/// The checkbox of a whole row. It shows a dash when only some of its things are ticked.
private struct CleanupRowTick: View {
    @Environment(CleanupStore.self) private var cleanup
    let row: CleanupRow

    var body: some View {
        let ticks = row.things.filter(cleanup.canTick).map { thing in
            Binding { cleanup.isTicked(thing) } set: { cleanup.tick($0, row) }
        }

        Toggle(sources: ticks, isOn: \.self) { Text(row.name) }
            .checkboxOfRow()
            .disabled(ticks.isEmpty)
    }
}

private struct CleanupThingView: View {
    @Environment(CleanupStore.self) private var cleanup
    let thing: CleanupThing
    let hasTick: Bool
    let now: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if hasTick {
                Toggle(thing.name.withTilde, isOn: Binding { cleanup.isTicked(thing) } set: { cleanup.tick($0, thing) })
                    .checkboxOfRow()
                    .disabled(!cleanup.canTick(thing))
            }
            Text(thing.name.withTilde)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(thing.name)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize()
            CleanupSize(bytes: thing.bytes)
        }
        .contentShape(.rect)
        .contextMenu {
            if let url = thing.url {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }

    private var detail: String {
        if thing.holdsTug { "Tug runs from here" } else { thing.lastModified.map { "Changed \(ago($0, now: now))" } ?? "" }
    }
}

/// The last column.
private struct CleanupSize: View {
    let bytes: Int64

    var body: some View {
        Text(fileSize(bytes))
            .monospacedDigit()
            .fixedSize()
            .frame(minWidth: 70, alignment: .trailing)
    }
}

private extension View {
    /// A checkbox without its text, in the middle of the first line beside it. By itself, it sits a little too high there.
    func checkboxOfRow() -> some View {
        toggleStyle(.checkbox)
            .labelsHidden()
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
    }
}

private extension CleanupGroup.Kind {
    var title: String {
        switch self {
        case .safe: "Safe to clean"
        case .costly: "Costs a download or a slow build"
        case .onlyShown: "Only shown, you remove it yourself"
        }
    }
}

// MARK: - Texts

func fileSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

extension Text {
    /// The notes of dev-sweep have commands in backticks.
    init(markdown: String) {
        self.init((try? AttributedString(markdown: markdown)) ?? AttributedString(markdown))
    }
}
