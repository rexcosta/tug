import DevSweepKit
import Foundation

// Tug's own types for what dev-sweep knows and finds. The app uses only these, so it doesn't import DevSweepKit.

// MARK: - What can be allowed

/// One kind of thing that Tug can look for, as Settings lists it.
public struct CleanupPlace: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Where it is, or which command finds and cleans it.
    public let place: String
    /// Tug shows its size, and never deletes it.
    public let isOnlyShown: Bool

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
public struct CleanupTool: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let places: [CleanupPlace]
}

/// All that dev-sweep knows. Tug lists every tool, also those that this Mac doesn't have: to find that out, it would have to
/// look before it may.
public struct CleanupCatalog: Sendable {
    /// What Tug looks for in the project folders. The switches of the tools don't change this.
    public let projectPlaces: [CleanupPlace]
    public let tools: [CleanupTool]

    public static let builtIn = CleanupCatalog(BuiltInRules().rules())

    init(_ rules: [any CleanupRule]) {
        projectPlaces = rules.filter { $0 is any ProjectRule }.map(CleanupPlace.init)
        tools = Ecosystem.allCases.compactMap { ecosystem in
            let places = rules.filter { $0.info.ecosystem == ecosystem && !($0 is any ProjectRule) }.map(CleanupPlace.init)
            return places.isEmpty ? nil : CleanupTool(id: ecosystem.rawValue, name: ecosystem.title, places: places)
        }
    }
}

/// A folder of the person with projects in it, or a folder that a scan couldn't read.
public struct CleanupFolder: Identifiable, Hashable, Sendable {
    /// Why the last scan couldn't read it.
    public enum Problem: Hashable, Sendable {
        case noPermission, notFound, link

        public var text: String {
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
    public let path: String
    public internal(set) var problem: Problem?

    public var id: String { path }
}

extension RuleInfo {
    /// dev-sweep can clean Xcode archives, but they may hold something that nobody can get back.
    var isOnlyShown: Bool { safety == .review || strategy == .reportOnly }
}
