import AppKit
import DashboardCore
import SwiftUI

/// The page of an issue: how often and where it happens, and its latest events.
struct CrashIssueView: View {
    @Environment(FirebaseStore.self) private var firebase
    let issue: CountedIssue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IssueHeader(issue: issue.issue)
                HStack(spacing: 12) {
                    CrashTile(title: "\(firebase.kind.eventsTitle), \(firebase.period.title.lowercased())", value: issue.events.formatted())
                    CrashTile(title: "Affected users", value: issue.affectedUsers.formatted())
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(CrashSplit.allCases, id: \.self) { split in
                        SharesCard(title: title(of: split), shares: firebase.details?.shares[split])
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let problem = firebase.details?.problem ?? firebase.dashboardProblem {
                    Label("Some of this is missing or old: \(problem)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if let events = firebase.details?.events {
                    if events.isEmpty {
                        Text("Firebase has no events of this issue for this time.").foregroundStyle(.secondary)
                    } else {
                        CrashEventsView(events: events)
                    }
                } else if firebase.isReading {
                    ProgressView("Reading the latest events…").frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(20)
        }
        .navigationTitle(issue.issue.title)
    }

    private func title(of split: CrashSplit) -> String {
        switch split {
        case .versions: "Versions"
        case .devices: firebase.selectedApp?.id.platform == .web ? "Browsers" : "Devices"
        case .systems: "Systems"
        }
    }
}

private struct IssueHeader: View {
    @Environment(\.openURL) private var openURL
    let issue: Firebase.CrashIssue

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(issue.title).font(.title2.bold()).textSelection(.enabled)
                if let subtitle = issue.subtitle { Text(subtitle).foregroundStyle(.secondary).textSelection(.enabled) }
                HStack(spacing: 6) { IssueMarks(issue: issue, hasKind: true) }
                // "5 min ago" stays right while the window is open.
                TimelineView(.everyMinute) { time in
                    let seen = [
                        seen("First seen", issue.firstSeenAt, issue.firstVersion, now: time.date),
                        seen("Last seen", issue.lastSeenAt, issue.lastVersion, now: time.date),
                    ]
                    Text(seen.compactMap(\.self).joined(separator: "\n")).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let url = issue.url {
                Button { openURL(url) } label: {
                    Label("Open in Browser", systemImage: "arrow.up.right")
                }
                .help("Close, mute or comment on it on Firebase’s website")
            }
        }
    }

    /// "Last seen 5 min ago in 5.2 (530)".
    private func seen(_ what: String, _ date: Date?, _ version: String?, now: Date) -> String? {
        guard date != nil || version != nil else { return nil }
        return [what, date.map { ago($0, now: now) }, version.map { "in \($0)" }].compactMap(\.self).joined(separator: " ")
    }
}

/// The five with the most events. The longest line is the first one.
private struct SharesCard: View {
    @Environment(FirebaseStore.self) private var firebase
    let title: String
    let shares: [CrashShare]?

    var body: some View {
        CrashCard(title: title) {
            if let shares {
                if shares.isEmpty { Text("Unknown").foregroundStyle(.secondary) }
                ForEach(shares) { share in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(share.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(share.events, format: .number).monospacedDigit().fixedSize()
                        }
                        ShareLine(part: Double(share.events) / Double(max(shares[0].events, 1)))
                    }
                    .help(share.name)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(share.name)
                    .accessibilityValue(CrashKind.all.text(share.events))
                }
            } else if firebase.isReading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }
}

private struct ShareLine: View {
    let part: Double

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(.tint).frame(width: max(2, geometry.size.width * part))
        }
        .frame(height: 4)
        .background(.quaternary, in: .capsule)
    }
}

// MARK: - Events

/// One event at a time, the newest first.
private struct CrashEventsView: View {
    private enum Tab: Hashable { case trace, keys, logs }

    let events: [Firebase.CrashEvent]
    @State private var shown = 0
    @State private var tab = Tab.trace

    var body: some View {
        // A refresh can bring fewer events than before.
        let index = min(shown, events.count - 1), event = events[index]

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Latest Events").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(index + 1) of \(events.count)").monospacedDigit().foregroundStyle(.secondary)
                ControlGroup {
                    Button { shown = index - 1 } label: { Label("Newer", systemImage: "chevron.left") }
                        .disabled(index == 0)
                        .help("Newer event")
                    Button { shown = index + 1 } label: { Label("Older", systemImage: "chevron.right") }
                        .disabled(index == events.count - 1)
                        .help("Older event")
                }
                .fixedSize()
            }
            Divider()
            EventFacts(event: event)
            HStack {
                Picker("Show", selection: $tab) {
                    Text("Stack Trace").tag(Tab.trace)
                    Text("Keys (\(event.customKeys.count))").tag(Tab.keys)
                    Text("Logs (\(event.moments.count))").tag(Tab.logs)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                CopyTraceButton(event: event)
            }
            switch tab {
            case .trace: TracesView(event: event)
            case .keys: KeysView(keys: event.customKeys)
            case .logs: MomentsView(moments: event.moments)
            }
        }
    }
}

private struct EventFacts: View {
    let event: Firebase.CrashEvent

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .topLeading)], alignment: .leading, spacing: 10) {
            ForEach(facts, id: \.name) { fact in
                VStack(alignment: .leading, spacing: 1) {
                    Text(fact.name).font(.callout).foregroundStyle(.secondary)
                    Text(fact.value).lineLimit(2).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var facts: [(name: String, value: String)] {
        let all: [(String, String?)] = [
            ("Time", event.date.formatted(date: .abbreviated, time: .standard)),
            ("Version", event.version?.title),
            (event.device?.browser == nil ? "Device" : "Browser", event.device?.title),
            ("System", event.operatingSystem?.title),
            ("Free memory", event.memory?.free.map { fileSize(Int64($0)) }),
            ("Free storage", event.storage?.free.map { fileSize(Int64($0)) }),
            ("User ID", event.user),
        ]
        return all.compactMap { name, value in value.map { (name, $0) } }
    }
}

private struct CopyTraceButton: View {
    let event: Firebase.CrashEvent
    @State private var copied: Firebase.CrashEvent.ID?

    var body: some View {
        Button(copied == event.id ? "Copied" : "Copy Stack Trace") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(event.stackTraceText, forType: .string)
            copied = event.id
        }
        .disabled(event.stackTraces.isEmpty)
    }
}

private struct TracesView: View {
    let event: Firebase.CrashEvent

    var body: some View {
        if event.stackTraces.isEmpty { Text("This event has no stack trace.").foregroundStyle(.secondary) }
        ForEach(Array(event.mainTraces.enumerated()), id: \.offset) { TraceView(trace: $1) }
        if !event.otherTraces.isEmpty {
            Text("Other Threads").font(.headline).padding(.top, 6)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(event.otherTraces.enumerated()), id: \.offset) { _, trace in
                    DisclosureGroup(trace.heading) { FramesView(frames: trace.frames).padding(.vertical, 6) }
                }
            }
        }
    }
}

private struct TraceView: View {
    let trace: Firebase.CrashEvent.StackTrace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(trace.heading).fontWeight(.semibold).textSelection(.enabled)
            ForEach(trace.reasons, id: \.self) { Text($0).foregroundStyle(.secondary).textSelection(.enabled) }
            FramesView(frames: trace.frames).padding(.top, 4)
        }
    }
}

private struct FramesView: View {
    let frames: [Firebase.CrashEvent.Frame]

    /// Room for the longest name, but not for a very long one. A letter of this font is almost 7.5 points wide.
    private var libraryWidth: CGFloat { 7.5 * CGFloat(min(frames.compactMap(\.library?.count).max() ?? 0, 24)) }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(Array(frames.enumerated()), id: \.offset) { index, frame in
                GridRow {
                    Image(systemName: "arrowtriangle.right.fill")
                        .foregroundStyle(.tint)
                        .opacity(frame.isBlamed ? 1 : 0)
                        .help(frame.isBlamed ? "Crashlytics thinks that the cause is here" : "")
                        .accessibilityLabel("Likely cause")
                        .accessibilityHidden(!frame.isBlamed)
                    Text(index, format: .number).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(frame.library ?? "").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: libraryWidth, alignment: .leading)
                        .help(frame.library ?? "")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(frame.title).fontWeight(frame.isBlamed ? .semibold : .regular)
                        if let place = frame.place { Text(place).foregroundStyle(.secondary) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.callout.monospaced())
        // Code is no language: without this, a long name gets a hyphen where its line ends.
        .typesettingLanguage(.init(languageCode: .unavailable))
    }
}

private struct KeysView: View {
    let keys: [String: String]

    var body: some View {
        if keys.isEmpty { Text("The app set no keys.").foregroundStyle(.secondary) }
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 5) {
            ForEach(keys.sorted { $0.key < $1.key }, id: \.key) { key, value in
                GridRow {
                    Text(key).foregroundStyle(.secondary)
                    Text(value).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.callout.monospaced())
        .textSelection(.enabled)
    }
}

/// The logs of the app and the breadcrumbs, up to the crash.
private struct MomentsView: View {
    let moments: [CrashMoment]

    var body: some View {
        if moments.isEmpty { Text("The app logged nothing.").foregroundStyle(.secondary) }
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 5) {
            ForEach(Array(moments.enumerated()), id: \.offset) { _, moment in
                GridRow {
                    Text(moment.date.formatted(date: .omitted, time: .standard)).foregroundStyle(.secondary)
                    Text(moment.isBreadcrumb ? "Breadcrumb" : "Log").foregroundStyle(.secondary)
                    Text(moment.text).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.callout.monospaced())
        .textSelection(.enabled)
    }
}
