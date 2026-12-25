import AppKit
import DashboardCore
import SwiftUI

/// The crashes of an app: the numbers on top, the chart, the versions and the issues.
struct CrashDashboardView: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        VStack(spacing: 0) {
            CrashFilters()
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            Divider()
            Group {
                if let dashboard = firebase.dashboard {
                    if dashboard.summary.isSilent {
                        NothingFromTheApp()
                    } else {
                        CrashNumbers(dashboard: dashboard)
                    }
                } else if let problem = firebase.dashboardProblem {
                    FirebaseProblem(title: "Can’t Read the Crashes", problem: problem)
                } else {
                    ProgressView("Reading the crashes…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let dashboard = firebase.dashboard, let problem = firebase.dashboardProblem {
                RefreshErrorBar(message: problem, lastGood: dashboard.readAt)
            }
        }
    }
}

private struct CrashFilters: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                appPicker.fixedSize()
                periodPicker
                Spacer(minLength: 0)
                kindPicker
            }
            // A long name, or a narrow window.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    appPicker
                    periodPicker
                }
                kindPicker
            }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var appPicker: some View {
        Picker("App", selection: Binding(get: { firebase.selectedApp?.id }, set: { $0.map(firebase.select(app:)) })) {
            ForEach(firebase.apps ?? []) { Text("\($0.title) (\($0.id.platform.title))").tag(Optional($0.id)) }
        }
        .help(firebase.selectedApp?.bundleID ?? "")
    }

    private var periodPicker: some View {
        @Bindable var firebase = firebase
        return Picker("Period", selection: $firebase.period) {
            ForEach(CrashPeriod.allCases) { Text($0.title) }
        }
        .fixedSize()
    }

    @ViewBuilder private var kindPicker: some View {
        @Bindable var firebase = firebase
        if let platform = firebase.selectedApp?.id.platform, CrashKind.choices(for: platform).count > 1 {
            Picker("Events", selection: $firebase.kind) {
                ForEach(CrashKind.choices(for: platform)) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}

/// No events, and no people either. Without this, an app that doesn't report its crashes would look like one that never crashes.
private struct NothingFromTheApp: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        ContentUnavailableView {
            Label("Nothing from This App", systemImage: "moon.zzz")
        } description: {
            // Only what was asked: it may have events of another kind.
            Text("""
                Crashlytics has no \(firebase.kind.name(for: 0)) from it in the \(firebase.period.title.lowercased()), \
                and doesn’t know if anyone used it. Either nothing happened, or the app doesn’t report to Crashlytics.
                """)
        }
    }
}

private struct CrashNumbers: View {
    @Environment(FirebaseStore.self) private var firebase
    let dashboard: CrashDashboard

    private var isWeb: Bool { firebase.selectedApp?.id.platform == .web }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                tiles
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        chart.frame(minWidth: 360)
                        VersionsCard(versions: dashboard.versions, isWeb: isWeb).frame(width: 230)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 12) {
                        chart
                        VersionsCard(versions: dashboard.versions, isWeb: isWeb)
                    }
                }
                if let problem = dashboard.problem {
                    Label("Some of these numbers are missing or old: \(problem)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                IssueList(issues: dashboard.issues, kind: firebase.kind)
            }
            .padding(20)
        }
        // Another app or period starts at its top. New numbers don't, and neither does coming back from an issue.
        .id(firebase.query)
    }

    private var chart: some View {
        CrashCard(title: "\(firebase.kind.eventsTitle) \(firebase.period.eachBar)") {
            CrashChart(bars: dashboard.bars, period: firebase.period, kind: firebase.kind, isReading: firebase.isReading)
                .frame(height: 180)
        }
    }

    @ViewBuilder private var tiles: some View {
        let summary = dashboard.summary
        let all = Group {
            if !isWeb {
                CrashTile(title: "Crash-free users", value: summary.crashFreeUsers.map { crashFreeText($0) })
                CrashTile(title: "Crash-free sessions", value: summary.crashFreeSessions.map { crashFreeText($0) })
            }
            CrashTile(title: firebase.kind.eventsTitle, value: summary.events.formatted())
            CrashTile(title: "Affected users", value: summary.affectedUsers.formatted())
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { all.frame(minWidth: 140) }
            LazyVGrid(columns: [GridItem(spacing: 12), GridItem()], spacing: 12) { all }
        }
    }
}

struct CrashTile: View {
    let title: String
    /// Nil when Firebase doesn't know it.
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text(value ?? "–")
                .font(.title.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .crashCard()
        .help(value == nil ? "Firebase doesn’t know how many people used this app." : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "Unknown")
    }
}

struct CrashCard<Content: View>: View {
    let title: String
    var detail = ""
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .crashCard()
    }
}

extension View {
    fileprivate func crashCard() -> some View {
        padding(14).background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
    }
}

private struct VersionsCard: View {
    @Environment(FirebaseStore.self) private var firebase
    let versions: [CrashVersion]?
    let isWeb: Bool

    var body: some View {
        CrashCard(title: isWeb ? "Top Versions" : "Latest Versions", detail: isWeb ? "Events" : "Crash-free") {
            if let versions {
                if versions.isEmpty { Text("None in this time").foregroundStyle(.secondary) }
                ForEach(versions) { version in
                    HStack {
                        Text(version.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(isWeb ? version.events.formatted() : version.crashFreeUsers.map { crashFreeText($0) } ?? "–")
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .help(isWeb ? version.name : "\(version.name): \(CrashKind.crashes.text(version.events))")
                    .accessibilityElement(children: .combine)
                }
            } else if firebase.isReading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Issues

private struct IssueList: View {
    let issues: CrashIssues
    let kind: CrashKind
    @State private var width: CGFloat = 0

    var body: some View {
        // Web apps have none.
        let hasVersions = width > 560 && issues.rows.contains { !$0.issue.versions.isEmpty }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Issues").font(.headline).accessibilityAddTraits(.isHeader)
                if issues.total > issues.rows.count {
                    Text("The \(issues.rows.count) with the most events, of \(issues.total.formatted())").foregroundStyle(.secondary)
                }
                Spacer()
                if hasVersions { Text("Versions").frame(width: IssueRow.versionsWidth, alignment: .leading) }
                Text("Events").frame(width: IssueRow.numberWidth, alignment: .trailing)
                Text("Users").frame(width: IssueRow.numberWidth, alignment: .trailing)
            }
            .font(.callout)
            .padding(.horizontal, 8)
            .padding(.trailing, IssueRow.arrowWidth)
            .padding(.bottom, 6)
            Divider()
            if issues.rows.isEmpty {
                Text("None in this time").foregroundStyle(.secondary).padding(8)
            }
            LazyVStack(spacing: 0) {
                ForEach(issues.rows) { issue in
                    IssueRow(row: issue, kind: kind, hasVersions: hasVersions)
                    Divider()
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// An issue. A click opens its page, so the rows are buttons and none is ever selected.
private struct IssueRow: View {
    static let versionsWidth: CGFloat = 150
    static let numberWidth: CGFloat = 64
    static let arrowWidth: CGFloat = 18

    @Environment(FirebaseStore.self) private var firebase
    let row: CountedIssue
    let kind: CrashKind
    let hasVersions: Bool
    @State private var isHovered = false

    var body: some View {
        Button { firebase.openIssue = row } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            title
                            marks
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            title
                            HStack(spacing: 6) { marks }
                        }
                    }
                    if let subtitle = row.issue.subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help([row.issue.title, row.issue.subtitle].compactMap(\.self).joined(separator: "\n"))
                if hasVersions {
                    Text(row.issue.versions)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(row.issue.versions)
                        .frame(width: Self.versionsWidth, alignment: .leading)
                }
                number(row.events, meaning: kind.text(row.events))
                number(row.affectedUsers, meaning: row.affectedUsers == 1 ? "1 affected user" : "\(row.affectedUsers) affected users")
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: Self.arrowWidth - 8)
                    .accessibilityHidden(true)
            }
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(.quaternary.opacity(isHovered ? 0.5 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let url = row.issue.url {
                Button("Open in Browser") { NSWorkspace.shared.open(url) }
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
            }
        }
    }

    /// On one line: "123 456 789" in two would look like two numbers.
    private func number(_ count: Int, meaning: String) -> some View {
        Text(count, format: .number)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(meaning)
            .frame(width: Self.numberWidth, alignment: .trailing)
    }

    private var title: some View { Text(row.issue.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle) }
    private var marks: some View { IssueMarks(issue: row.issue, hasKind: kind == .all) }
}

/// What Crashlytics noticed about an issue, and its state when it isn't open.
struct IssueMarks: View {
    let issue: Firebase.CrashIssue
    let hasKind: Bool

    var body: some View {
        ForEach(marks, id: \.name) { mark in
            Text(mark.name)
                .font(.caption)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: .capsule)
                .help(mark.meaning)
                .fixedSize()
        }
    }

    private var marks: [(name: String, meaning: String)] {
        (hasKind ? [issue.kind?.mark] : []).compactMap(\.self) + issue.signals.compactMap(\.mark) + [issue.state?.mark].compactMap(\.self)
    }
}

extension Firebase.CrashIssue {
    /// "5.0 (510) – 5.2 (530)".
    fileprivate var versions: String {
        let both = [firstVersion, lastVersion].compactMap(\.self)
        return Set(both).count == 1 ? both[0] : both.joined(separator: " – ")
    }
}

extension Firebase.CrashIssue.Kind {
    fileprivate var mark: (name: String, meaning: String)? {
        switch self {
        case .crash: ("Crash", "The app quit")
        case .nonFatal: ("Non-fatal", "An error that the app reported, and that didn’t end it")
        case .anr: ("ANR", "The app didn’t respond")
        case .other: nil
        }
    }
}

extension Firebase.CrashIssue.Signal {
    fileprivate var mark: (name: String, meaning: String)? {
        switch self {
        case .early: ("Early", "Happens soon after the app starts")
        case .fresh: ("Fresh", "New in this app")
        case .regressed: ("Regressed", "It was closed, and happened again")
        case .repetitive: ("Repetitive", "Happens to the same people more than once")
        case .other: nil
        }
    }
}

extension Firebase.CrashIssue.State {
    fileprivate var mark: (name: String, meaning: String)? {
        switch self {
        case .closed: ("Closed", "Someone closed it in Firebase")
        case .muted: ("Muted", "Someone muted it in Firebase")
        case .open, .other: nil
        }
    }
}

// MARK: - Words

extension Firebase.Platform {
    fileprivate var title: String {
        switch self {
        case .apple: "Apple"
        case .android: "Android"
        case .web: "Web"
        }
    }
}

extension CrashPeriod {
    /// How the chart splits the time.
    fileprivate var eachBar: String {
        switch self {
        case .day: "Every 3 Hours"
        case .week, .month: "per Day"
        case .quarter: "per Week"
        }
    }
}

extension CrashKind {
    var eventsTitle: String { self == .all ? "Events" : title }

    /// "1 crash", "1,205 events".
    func text(_ count: Int) -> String { "\(count.formatted()) \(name(for: count))" }

    fileprivate func name(for count: Int) -> String {
        switch self {
        case .crashes: count == 1 ? "crash" : "crashes"
        case .nonFatals: count == 1 ? "non-fatal" : "non-fatals"
        case .anrs: count == 1 ? "ANR" : "ANRs"
        case .all: count == 1 ? "event" : "events"
        }
    }
}
