import DevSweepKit
import Foundation
import Observation

/// What Tug found in the allowed places, and which of it is ticked. It scans only when the open window asks for it, and keeps
/// what it finds in memory only.
@MainActor @Observable
public final class CleanupStore {
    public let access: CleanupAccess
    /// The start of the last scan that got to its end.
    public private(set) var scannedAt: Date?
    /// Why the last scan stopped before its end.
    public private(set) var scanProblem: String?

    private var found: [CleanupRow.ID: [CleanupThing]] = [:]
    /// Without the folders of the person: those keep their problem in `access`.
    private var otherUnreadFolders: [CleanupFolder] = []
    private var silences: [CleanupSilence] = []
    private var choices: [CleanupRow.ID: Choice] = [:]
    private var requests = 0
    /// The scan that counts. One that was cancelled can still be busy for a moment.
    private var scanTask: Task<Void, Never>?

    @ObservationIgnored private let sweeper: any Sweeper
    /// The real path of Tug itself.
    @ObservationIgnored private let app: String

    /// What the person ticked in a row. It stays over new scans, until Tug quits.
    private struct Choice {
        /// For the whole row, also for what a later scan adds to it.
        var row: Bool?
        /// For single things. This goes before the tick of the row.
        var things: [CleanupThing.ID: Bool] = [:]
    }

    public convenience init(access: CleanupAccess) {
        self.init(access: access, sweeper: SweepEngine(), app: Bundle.main.bundleURL)
    }

    init(access: CleanupAccess, sweeper: any Sweeper, app: URL) {
        self.access = access
        self.sweeper = sweeper
        self.app = app.resolvingSymlinksInPath().path
    }

    // MARK: What shows

    /// Without empty ones. What is no longer allowed leaves at once, before a new scan.
    public var groups: [CleanupGroup] {
        let rows = found.values.compactMap { CleanupRow($0.filter { access.allows($0.finding) }) }
        return CleanupGroup.Kind.allCases.compactMap { kind in
            let rows = rows.filter { $0.kind == kind }
            return rows.isEmpty ? nil : CleanupGroup(kind: kind, rows: rows.largestFirst)
        }
    }

    /// The folders of the person first, then those that a scan came across.
    public var unreadFolders: [CleanupFolder] { access.folders.filter { $0.problem != nil } + otherUnreadFolders }

    public var silentTools: [CleanupSilence] { silences.filter { access.isOn($0.id) } }

    // MARK: Scanning

    public var isScanning: Bool { scanTask != nil }

    /// The window scans when it opens, and again whenever this changes.
    public var scanTrigger: Int { access.changes + requests }

    public func scanAgain() { requests += 1 }

    /// Looks in the places that are allowed now. A new scan ends the one before, which may still be busy: when `scanTrigger`
    /// changes, the window starts the new one first. So each scan runs in a task of its own.
    public func scan() async {
        scanTask?.cancel()
        scanTask = nil
        guard let options = access.options else { return forgetEverything() }
        let task = Task { await read(options) }
        scanTask = task
        // Closing the window cancels the caller, and that ends the scan.
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if scanTask == task { scanTask = nil }
    }

    private func read(_ options: ScanOptions) async {
        do {
            for try await event in sweeper.scan(options) {
                // Answers that already wait still come after the scan was cancelled.
                guard !Task.isCancelled else { return }
                take(event)
            }
        } catch {
            guard !Task.isCancelled else { return }
            scanProblem = error.localizedDescription
        }
    }

    private func take(_ event: ScanEvent) {
        switch event {
        case .started:
            break
        case .ruleFinished(let rule, let findings):
            found[rule.id] = CleanupThing.all(in: findings, app: app)
        case .ruleFailed(let issue):
            found[issue.rule.id] = nil
        case .finished(let report):
            // This also takes away what rules found earlier that the scan didn't ask this time.
            found = Dictionary(grouping: CleanupThing.all(in: report.findings, app: app), by: \.finding.rule.id)
            otherUnreadFolders = access.note(report.unreadFolders)
            silences = Self.silences(report.issues)
            scannedAt = report.scannedAt
            scanProblem = nil
        }
    }

    /// Each tool once, because all its rules fail for the same reason.
    private static func silences(_ issues: [ScanIssue]) -> [CleanupSilence] {
        var tools = Set<CleanupTool.ID>()
        return issues.filter { tools.insert($0.rule.ecosystem.rawValue).inserted }.map {
            CleanupSilence(id: $0.rule.ecosystem.rawValue, tool: $0.rule.ecosystem.title, reason: $0.reason)
        }
    }

    private func forgetEverything() {
        found = [:]
        otherUnreadFolders = []
        silences = []
        scannedAt = nil
        scanProblem = nil
    }

    // MARK: Ticks

    /// Not for what is only shown, and not for the folder that Tug runs from.
    public func canTick(_ thing: CleanupThing) -> Bool { !thing.finding.rule.isOnlyShown && !thing.holdsTug }

    /// Before the person chooses, the safe things are ticked.
    public func isTicked(_ thing: CleanupThing) -> Bool {
        guard canTick(thing) else { return false }
        let rule = thing.finding.rule
        let choice = choices[rule.id]
        return choice?.things[thing.id] ?? choice?.row ?? (rule.safety == .safe)
    }

    public func tick(_ isOn: Bool, _ thing: CleanupThing) {
        choices[thing.finding.rule.id, default: Choice()].things[thing.id] = isOn
    }

    public func tick(_ isOn: Bool, _ row: CleanupRow) {
        let listed = Set(row.things.map(\.id))
        var choice = choices[row.id] ?? Choice()
        choice.row = isOn
        // What the person unticked and can't see now stays unticked, such as in a folder that isn't allowed for the moment.
        choice.things = choice.things.filter { id, isTicked in !isTicked && !listed.contains(id) }
        choices[row.id] = choice
    }

    /// The rows with only their ticked things.
    public var ticked: [CleanupRow] {
        groups.flatMap(\.rows).compactMap { CleanupRow($0.things.filter(isTicked)) }
    }

    public var tickedBytes: Int64 { ticked.reduce(0) { $0 + $1.bytes } }
}
