import DevSweepKit
import Foundation

/// Answers in place of dev-sweep, and records what it was asked. Like the real one, it finds only what the options allow.
final class FakeSweeper: Sweeper, @unchecked Sendable {
    struct Cleaning { let paths: [String]; let options: ScanOptions; let isForGood: Bool }

    private let lock = NSLock()
    private var recordedScans: [ScanOptions] = []
    private var recordedCleanings: [Cleaning] = []

    var findings: [Finding] = []
    var issues: [ScanIssue] = []
    var unread: [UnreadFolder] = []
    /// Nil for the real time.
    var scannedAt: Date?
    /// Why a scan stops before its end.
    var scanFailure: (any Error)?
    /// Why a path can't be deleted.
    var failures: [String: String] = [:]
    /// Run before the answer of each rule, and before each deletion, so that a test can hold them.
    var beforeRule: (@Sendable (String) async -> Void)?
    var beforeCleaning: (@Sendable (String) async -> Void)?

    var scans: [ScanOptions] { lock.withLock { recordedScans } }
    var cleanings: [Cleaning] { lock.withLock { recordedCleanings } }

    func rules() throws -> [RuleInfo] { BuiltInRules().rules().map(\.info) }

    func scan(_ options: ScanOptions) -> AsyncThrowingStream<ScanEvent, any Error> {
        lock.withLock { recordedScans.append(options) }
        let findings = findings.filter { finding in
            guard options.ruleIDs?.contains(finding.rule.id) == true else { return false }
            return !finding.isInProject || options.projectRoots?.contains { finding.location!.path.hasPrefix($0.path + "/") } == true
        }
        let issues = issues.filter { options.ruleIDs?.contains($0.rule.id) == true }
        let report = ScanReport(
            scannedAt: scannedAt ?? .now, options: options, projectRoots: [], findings: findings, issues: issues, unreadFolders: unread
        )
        let rules = Dictionary(grouping: findings, by: \.rule.id).values.sorted { $0[0].rule.id < $1[0].rule.id }
        let events = rules.map { ScanEvent.ruleFinished($0[0].rule, findings: $0) } + issues.map(ScanEvent.ruleFailed)
            + (scanFailure == nil ? [.finished(report)] : [])
        return AsyncThrowingStream { [scanFailure] continuation in
            // Without anything to wait for, all the answers are there at once.
            guard let beforeRule else {
                for event in events { continuation.yield(event) }
                continuation.finish(throwing: scanFailure)
                return
            }
            let task = Task {
                for event in events {
                    if case .ruleFinished(let rule, _) = event { await beforeRule(rule.id) }
                    continuation.yield(event)
                }
                continuation.finish(throwing: scanFailure)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func clean(_ findings: [Finding], mode: CleanMode, within options: ScanOptions) -> AsyncThrowingStream<CleanEvent, any Error> {
        let paths = findings.flatMap { finding in finding.items.isEmpty ? [finding.rule.id] : finding.items.map(\.url.path) }
        lock.withLock { recordedCleanings.append(Cleaning(paths: paths, options: options, isForGood: mode == .delete)) }
        return AsyncThrowingStream { continuation in
            Task { [beforeCleaning, failures] in
                for path in paths { await beforeCleaning?(path) }
                let failed = paths.compactMap { path in failures[path].map { CleanResult.Failure(target: path, reason: $0) } }
                continuation.yield(.finished(CleanResult(freedBytes: 0, cleanedSteps: paths.count - failed.count, failures: failed)))
                continuation.finish()
            }
        }
    }
}

private extension Finding {
    var isInProject: Bool { BuiltInRules().rules().contains { $0.info.id == rule.id && $0 is any ProjectRule } }
}

/// What a rule of dev-sweep finds in one place: the place itself, or with `items` what is in it.
func finding(_ id: String, _ place: String?, bytes: Int64 = 1000, items: [String: Int64] = [:]) -> Finding {
    let rule = BuiltInRules().rules().first { $0.info.id == id }!.info
    let location = place.map { URL(filePath: $0) }
    let found = items.isEmpty ? place.map { [$0: bytes] } ?? [:] : items.reduce(into: [:]) { $0["\(place!)/\($1.key)"] = $1.value }
    return Finding(
        rule: rule, location: location,
        items: found.map { Finding.Item(url: URL(filePath: $0.key), usage: DiskUsage(bytes: $0.value, lastModified: nil)) },
        usage: DiskUsage(bytes: found.isEmpty ? bytes : found.values.reduce(0, +), lastModified: nil)
    )
}
