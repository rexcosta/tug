import DevSweepKit
import Foundation

// Tug's own types for what dev-sweep knows and finds. The views use only these, so they don't import DevSweepKit.

// MARK: - What can be allowed

/// One kind of thing that Tug can look for, as Settings lists it.
struct CleanupPlace: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Where it is, or which command finds and cleans it.
    let place: String
    /// Tug shows its size, and never deletes it.
    let isOnlyShown: Bool

    init(_ rule: any CleanupRule) {
        id = rule.info.id
        name = rule.info.title
        isOnlyShown = rule.info.isOnlyShown
        if case .run = rule.info.strategy, !isOnlyShown {
            // The backticks are for a text with Markdown, and this one has paths with * and _.
            place = "\(rule.whereDescription), \(rule.info.strategy.summary)".replacing("`", with: "")
        } else {
            place = rule.whereDescription
        }
    }
}

/// A tool that the person switches on as a whole, with its places outside the projects.
struct CleanupTool: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let places: [CleanupPlace]
}

/// All that dev-sweep knows. Tug lists every tool, also those that this Mac doesn't have: to find that out, it would have to
/// look before it may.
struct CleanupCatalog: Sendable {
    /// What Tug looks for in the project folders. The switches of the tools don't change this.
    let projectPlaces: [CleanupPlace]
    let tools: [CleanupTool]

    static let builtIn = CleanupCatalog(BuiltInRules().rules())

    init(_ rules: [any CleanupRule]) {
        projectPlaces = rules.filter { $0 is any ProjectRule }.map(CleanupPlace.init)
        tools = Ecosystem.allCases.compactMap { ecosystem in
            let places = rules.filter { $0.info.ecosystem == ecosystem && !($0 is any ProjectRule) }.map(CleanupPlace.init)
            return places.isEmpty ? nil : CleanupTool(id: ecosystem.rawValue, name: ecosystem.title, places: places)
        }
    }
}

/// A folder of the person with projects in it, or a folder that a scan couldn't read.
struct CleanupFolder: Identifiable, Hashable, Sendable {
    /// Why the last scan couldn't read it.
    enum Problem: Hashable, Sendable {
        case noPermission, notFound, link

        var text: String {
            switch self {
            case .noPermission: "No permission"
            case .notFound: "Not found"
            case .link: "It’s a link, and Tug doesn’t follow links"
            }
        }

        init(_ reason: UnreadFolder.Reason) {
            switch reason {
            case .noPermission: self = .noPermission
            case .notFound: self = .notFound
            case .link: self = .link
            }
        }
    }

    /// The real path, after links are followed.
    let path: String
    var problem: Problem?

    var id: String { path }
}

// MARK: - What a scan found

/// One thing that gets a tick: a folder, a file, or what a tool cleans with its own command.
struct CleanupThing: Identifiable, Hashable, Sendable {
    /// What dev-sweep found, with only this thing in it.
    let finding: Finding
    /// Tug itself runs from inside it, as when Xcode started it.
    let holdsTug: Bool

    var id: String { name }
    /// Nil for what a tool keeps to itself, such as Docker images.
    var url: URL? { finding.items.first?.url }
    /// Its path, or what it is when it has none.
    var name: String { url?.path ?? finding.rule.title }
    var bytes: Int64 { finding.usage.bytes }
    var lastModified: Date? { finding.usage.lastModified }

    /// Each item of a finding is a thing of its own, so that the person can keep one of them. `app` is the real path of Tug.
    static func all(in findings: [Finding], app: String) -> [CleanupThing] {
        findings.flatMap { finding in
            guard !finding.items.isEmpty else { return [CleanupThing(finding: finding, holdsTug: false)] }
            return finding.items.map { item in
                let path = item.url.resolvingSymlinksInPath().path
                return CleanupThing(
                    finding: Finding(rule: finding.rule, location: finding.location, items: [item], usage: item.usage),
                    holdsTug: app == path || app.hasPrefix("\(path)/")
                )
            }
        }
    }
}

/// A rule of dev-sweep, with everything that it found.
struct CleanupRow: Identifiable, Hashable, Sendable {
    let rule: RuleInfo
    /// The largest first.
    var things: [CleanupThing]

    var id: String { rule.id }
    var name: String { rule.title }
    /// What it is, and what to know before deleting it. It has Markdown.
    var note: String { rule.note }
    /// What runs in place of deleting files.
    var command: String? {
        if case .run(let command) = rule.strategy { command.joined(separator: " ") } else { nil }
    }
    var bytes: Int64 { things.reduce(0) { $0 + $1.bytes } }

    var kind: CleanupGroup.Kind {
        if rule.isOnlyShown { .onlyShown } else if rule.safety == .safe { .safe } else { .costly }
    }

    /// Nil when there is nothing. All things are of the same rule.
    init?(_ things: [CleanupThing]) {
        guard let rule = things.first?.finding.rule else { return nil }
        self.rule = rule
        self.things = things.largestFirst
    }
}

/// What the rows of a group have in common is what it costs to delete them.
struct CleanupGroup: Identifiable, Hashable, Sendable {
    enum Kind: CaseIterable, Hashable, Sendable {
        /// It comes back by itself, at little cost.
        case safe
        /// It comes back too, after a download or a slow build.
        case costly
        /// It may be gone for good, so the person removes it themselves.
        case onlyShown
    }

    let kind: Kind
    /// The largest first.
    let rows: [CleanupRow]

    var id: Kind { kind }
    var bytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
}

/// A tool that gave no answer, such as Docker when it isn't running.
struct CleanupSilence: Identifiable, Hashable, Sendable {
    let id: CleanupTool.ID
    let tool: String
    let reason: String
}

/// Where the scan stands, which says what an empty list means.
enum CleanupScanState: Hashable, Sendable {
    /// Tug may look nowhere.
    case notAllowed
    /// No scan has got to its end since the last change of what Tug may clean, or since the last deletion.
    case due
    case running
    /// It stopped before its end. The text says why.
    case failed(String)
    /// Tug couldn't look everywhere, so there can be more than it found.
    case partial
    case complete
}

// MARK: - Deleting

/// What the sheet asks about: the things that were ticked when it opened.
struct CleanupPlan: Identifiable, Sendable {
    let id = UUID()
    let rows: [CleanupRow]

    var bytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
}

/// How far Tug is while it deletes.
struct CleanupProgress: Hashable, Sendable {
    var done: Int
    let total: Int
    /// What it is deleting now.
    var name: String
    /// The person pressed Stop, and Tug ends after this thing.
    var isStopping = false
}

/// How a deletion ended.
struct CleanupResult: Hashable, Sendable {
    struct Failure: Hashable, Sendable {
        let name: String
        let reason: String
    }

    var deletedBytes: Int64 = 0
    var deletedCount = 0
    /// What is still there, although Tug tried. Of a folder, a part may be gone, and then the reason says so.
    var failures: [Failure] = []
    /// What Tug didn't get to, because the person stopped it.
    var leftCount = 0
}

// MARK: - Order

/// What the window lists by size.
protocol Sized {
    var name: String { get }
    var bytes: Int64 { get }
}

extension CleanupThing: Sized {}
extension CleanupRow: Sized {}

extension Array where Element: Sized {
    /// Those of the same size go by name, so that they don't change places from one scan to the next.
    var largestFirst: [Element] {
        sorted { $0.bytes == $1.bytes ? $0.name < $1.name : $0.bytes > $1.bytes }
    }
}

extension RuleInfo {
    /// dev-sweep can clean Xcode archives, but they may hold something that nobody can get back.
    var isOnlyShown: Bool { safety == .review || strategy == .reportOnly }
}
