import Foundation
import VersionedFolder

/// What a version of the folder is called: which parts of Tug changed.
enum VersionTitle {
    private static let parts = [
        ("Notes", ["Notes/"]), ("Reminders", ["reminders.json"]), ("Actions", ["actions.json"]), ("Calendar", ["events.json", "calendar.json"]),
        ("Firebase", ["firebase.json"]), ("GitHub", ["github.json"]), ("Jira", ["jira.json"]), ("News", ["news.json", "news-read.json"]),
        ("Settings", ["tug.json"]),
    ]

    static func text(_ cause: VersionedFolder.Cause, _ changes: [VersionedFolder.Change], timeZone: TimeZone = .current) -> String {
        switch cause {
        case .first: "The first version"
        case .saved: summary(changes)
        case .found: "Found at the start or changed by someone else: \(summary(changes))"
        case .wentBack(let date): "Went back to \(date.formatted(style(timeZone)))"
        }
    }

    /// Deleted notes come first, and have a number: that is the moment that people look for.
    private static func summary(_ changes: [VersionedFolder.Change]) -> String {
        let deleted = changes.filter { $0.kind == .removed && $0.path.wholeMatch(of: /Notes\/[^\/]+\/note\.json/) != nil }
        let folders = deleted.map { $0.path.dropLast("note.json".count) }
        let others = changes.map(\.path).filter { path in !folders.contains { path.hasPrefix($0) } }
        var names = deleted.isEmpty ? [] : [deleted.count == 1 ? "1 note deleted" : "\(deleted.count) notes deleted"]
        func isPart(_ path: String, _ starts: [String]) -> Bool { starts.contains { $0.hasSuffix("/") ? path.hasPrefix($0) : path == $0 } }
        names += parts.filter { part in others.contains { isPart($0, part.1) } }.map(\.0)
        if others.contains(where: { path in !parts.contains { isPart(path, $0.1) } }) { names.append("Other files") }
        return names.joined(separator: ", ")
    }

    /// Like "2026-12-30 18:02", on every Mac.
    private static func style(_ timeZone: TimeZone) -> Date.VerbatimFormatStyle {
        .init(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone, calendar: Calendar(identifier: .gregorian)
        )
    }
}
