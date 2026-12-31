import DevSweepKit
import Foundation
import Observation

/// What Tug found in the allowed places, which of it is ticked, and deleting that. It also knows how much of the disk is free. It scans
/// only when the open window or the button on the dashboard asks for it, and keeps what it finds in memory only.
@MainActor @Observable
public final class CleanupStore {
    let access: CleanupAccess
    /// The start of the last scan that got to its end.
    private(set) var scannedAt: Date?
    /// The `scanTrigger` of that scan.
    private var scannedTrigger: Int?
    /// Why the last scan stopped before its end.
    private(set) var scanProblem: String?
    /// What the sheet asks about. Nil while it is closed.
    var question: CleanupPlan?
    /// Nil while Tug doesn't delete. While it does, nothing else starts.
    private(set) var progress: CleanupProgress?
    /// How the last deletion ended, until the person hides it.
    private(set) var result: CleanupResult?
    /// Nil until macOS has said it.
    private(set) var space: DiskSpace?
    /// Why the last reading of `space` failed. What an earlier one found stays.
    private(set) var spaceProblem: String?

    private var found: [CleanupRow.ID: [CleanupThing]] = [:]
    /// Without the folders of the person: those keep their problem in `access`.
    private var otherUnreadFolders: [CleanupFolder] = []
    private var silences: [CleanupSilence] = []
    private var choices: [CleanupRow.ID: Choice] = [:]
    private var requests = 0
    /// The scan that counts. One that was cancelled can still be busy for a moment.
    private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var spaceReadings = 0

    @ObservationIgnored private let sweeper: any Sweeper
    /// The real path of Tug itself.
    @ObservationIgnored private let app: String
    @ObservationIgnored private let readSpace: @concurrent @Sendable () async -> DiskSpace?

    /// What the person ticked in a row. It stays over new scans, until Tug quits.
    private struct Choice {
        /// For the whole row, also for what a later scan adds to it.
        var row: Bool?
        /// For single things. This goes before the tick of the row.
        var things: [CleanupThing.ID: Bool] = [:]
    }

    /// With dev-sweep itself, and what the person allowed.
    public convenience init() {
        self.init(access: CleanupAccess(), sweeper: SweepEngine(), app: Bundle.main.bundleURL, readSpace: { DiskSpace.ofHome() })
    }

    init(access: CleanupAccess, sweeper: any Sweeper, app: URL, readSpace: @escaping @concurrent @Sendable () async -> DiskSpace?) {
        self.access = access
        self.sweeper = sweeper
        self.app = app.resolvingSymlinksInPath().path
        self.readSpace = readSpace
    }

    // MARK: The free space

    /// Needs no permission, and is no scan.
    func refreshSpace() async {
        spaceReadings += 1
        let reading = spaceReadings, space = await readSpace()
        // One from before a deletion can answer last.
        guard reading == spaceReadings else { return }
        spaceProblem = space == nil ? "Tug can’t read how much space is free." : nil
        if let space { self.space = space }
    }

    // MARK: What shows

    /// Without empty ones. What is no longer allowed leaves at once, before a new scan.
    var groups: [CleanupGroup] {
        let rows = found.values.compactMap { CleanupRow($0.filter { access.allows($0.finding) }) }
        return CleanupGroup.Kind.allCases.compactMap { kind in
            let rows = rows.filter { $0.kind == kind }
            return rows.isEmpty ? nil : CleanupGroup(kind: kind, rows: rows.largestFirst)
        }
    }

    /// The folders of the person first, then those that a scan came across.
    var unreadFolders: [CleanupFolder] { access.folders.filter { $0.problem != nil } + otherUnreadFolders }

    var silentTools: [CleanupSilence] { silences.filter { access.isOn($0.id) } }

    var couldntLookEverywhere: Bool { !unreadFolders.isEmpty || !silentTools.isEmpty }

    // MARK: Scanning

    var isScanning: Bool { scanTask != nil }

    var scanState: CleanupScanState {
        if access.isEmpty { return .notAllowed }
        if isScanning { return .running }
        if let scanProblem { return .failed(scanProblem) }
        if scannedTrigger != scanTrigger { return .due }
        return couldntLookEverywhere ? .partial : .complete
    }

    /// The window scans when it opens, and again whenever this changes.
    var scanTrigger: Int { access.changes + requests }

    public func scanAgain() {
        if progress == nil { requests += 1 }
    }

    /// Looks in the places that are allowed now. A new scan ends the one before, which may still be busy: when `scanTrigger`
    /// changes, the window starts the new one first. So each scan runs in a task of its own.
    func scan() async {
        guard progress == nil else { return }
        endScan()
        guard let options = access.options else { return forgetEverything() }
        let task = Task { await read(options) }
        scanTask = task
        // What the person takes away counts at once, also while no window is open that would start a new scan.
        withObservationTracking { _ = access.changes } onChange: { task.cancel() }
        // Closing the window cancels the caller, and that ends the scan.
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if scanTask == task { scanTask = nil }
    }

    private func endScan() {
        scanTask?.cancel()
        scanTask = nil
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
            scannedTrigger = scanTrigger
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
    func canTick(_ thing: CleanupThing) -> Bool { !thing.finding.rule.isOnlyShown && !thing.holdsTug }

    /// Before the person chooses, the safe things are ticked.
    func isTicked(_ thing: CleanupThing) -> Bool {
        guard canTick(thing) else { return false }
        let rule = thing.finding.rule
        let choice = choices[rule.id]
        return choice?.things[thing.id] ?? choice?.row ?? (rule.safety == .safe)
    }

    func tick(_ isOn: Bool, _ thing: CleanupThing) {
        choices[thing.finding.rule.id, default: Choice()].things[thing.id] = isOn
    }

    func tick(_ isOn: Bool, _ row: CleanupRow) {
        let listed = Set(row.things.map(\.id))
        var choice = choices[row.id] ?? Choice()
        choice.row = isOn
        // What the person unticked and can't see now stays unticked, such as in a folder that isn't allowed for the moment.
        choice.things = choice.things.filter { id, isTicked in !isTicked && !listed.contains(id) }
        choices[row.id] = choice
    }

    /// The rows with only their ticked things.
    var ticked: [CleanupRow] {
        groups.flatMap(\.rows).compactMap { CleanupRow($0.things.filter(isTicked)) }
    }

    var tickedBytes: Int64 { ticked.reduce(0) { $0 + $1.bytes } }

    // MARK: Deleting

    /// Opens the sheet with what is ticked now.
    func ask() {
        let rows = ticked
        guard !isScanning, progress == nil, !rows.isEmpty else { return }
        question = CleanupPlan(rows: rows)
    }

    /// Deletes for good what the sheet listed, one thing after the other. It goes on when the window closes.
    func delete(_ plan: CleanupPlan) async {
        // Only the open question counts. The second click of a double-click can still come while the sheet closes.
        guard progress == nil, question?.id == plan.id else { return }
        // Its late answers would bring back what is gone.
        endScan()
        question = nil
        result = nil
        let things = plan.rows.flatMap(\.things)
        progress = CleanupProgress(done: 0, total: things.count, name: "")

        var result = CleanupResult()
        for thing in things {
            guard progress?.isStopping == false else {
                result.leftCount += 1
                continue
            }
            progress?.name = thing.name
            if let reason = await delete(thing) {
                result.failures.append(.init(name: thing.name, reason: reason))
                // The person decides if Tug tries it again.
                tick(false, thing)
            } else {
                result.deletedBytes += thing.bytes
                result.deletedCount += 1
                found[thing.finding.rule.id]?.removeAll { $0.id == thing.id }
            }
            progress?.done += 1
        }
        self.result = result
        progress = nil
        scanAgain()
        await refreshSpace()
    }

    /// Returns why it is still there, or nil when it is gone.
    private func delete(_ thing: CleanupThing) async -> String? {
        // The limit is what is allowed at this moment. Without lists, dev-sweep would take its own folders and all its rules.
        let options = access.options ?? ScanOptions(projectRoots: [], ruleIDs: [])
        do {
            let result = try await sweeper.cleanResult(for: [thing.finding], mode: .delete, within: options)
            if result.failures.isEmpty, result.cleanedSteps == 1 { return nil }
            return result.failures.first?.reason ?? "nothing was deleted"
        } catch {
            return error.localizedDescription
        }
    }

    /// Ends the deletion after the thing that Tug is deleting now.
    func stop() { progress?.isStopping = true }

    func hideResult() { result = nil }
}
