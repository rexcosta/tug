import Foundation
import Shared

/// A session of Claude Code that is open on this Mac.
struct ClaudeSession: Identifiable, Equatable, Sendable {
    /// What stays the same while a session goes on, so that its row stays selected.
    enum ID: Hashable, Sendable {
        /// A background session can go on in another process.
        case background(String)
        /// `/clear` gives a session a new `sessionID` in the same process.
        case process(Int32)
        case session(String)
    }

    /// In the order of the list.
    enum Group: Int, CaseIterable, Sendable {
        case needsYou, working, failed, idle

        var title: String {
            switch self {
            case .needsYou: "Needs You"
            case .working: "Working"
            case .failed: "Failed"
            case .idle: "Idle"
            }
        }
    }

    let id: ID
    let sessionID: String?
    /// For `claude attach`. Only a background session has one.
    let backgroundID: String?
    let pid: Int32?
    let isBackground: Bool
    /// Its name on one line, or the project when it has none.
    let title: String
    let project: String
    let folder: String
    /// As a person writes it, such as "~/Projects/app-ios".
    let shownFolder: String
    let startedAt: Date?
    let group: Group
    /// What it is doing, such as "Needs your OK".
    let words: String
    /// Whether it waits until the person allows a step of its own, and not one of a worker.
    let needsOK: Bool
    /// Where the person can see it. Nil when no app shows it.
    var place: SessionPlace?
}

/// Where a session runs.
struct SessionPlace: Equatable, Sendable {
    /// The name of the app, such as "Terminal".
    let app: String
    let url: URL
    /// The device of its tab, such as "/dev/ttys004". Only for Terminal, which can say which tab has it.
    let tab: String?
}

enum SessionError: Error, Equatable, Sendable {
    /// `claude` isn't where it was.
    case noCommand
    /// What it said, or nothing.
    case failed(String)
}

// MARK: - What Claude Code writes

/// The open sessions in what `claude agents --json --all` writes, in the order of the list. A field that is missing or that Tug doesn't know is
/// normal, and an entry that Tug can't read doesn't hide the others.
func sessions(in answer: Data, home: String) throws(SessionError) -> [ClaudeSession] {
    guard let entries = (try? JSONSerialization.jsonObject(with: answer)) as? [Any] else { throw .failed("") }
    var seen: Set<ClaudeSession.ID> = []
    return entries
        .compactMap { ($0 as? [String: Any]).flatMap { ClaudeSession($0, home: home) } }
        .filter { seen.insert($0.id).inserted }
        .sorted { $0.comesBefore($1) }
}

extension ClaudeSession {
    /// Nil without a folder, and for a background session that is over.
    fileprivate init?(_ entry: [String: Any], home: String) {
        func text(_ key: String) -> String? { entry[key] as? String }
        let (status, state) = (text("status"), text("state"))
        guard let folder = text("cwd"), !folder.isEmpty else { return nil }
        pid = entry["pid"] as? Int32
        guard pid != nil || ["working", "blocked", "failed"].contains(state) else { return nil }

        self.folder = folder
        shownFolder = folder == home ? "~" : folder.hasPrefix("\(home)/") ? "~\(folder.dropFirst(home.count))" : folder
        project = SessionsFeature.project(of: folder, home: home)
        let name = oneLine(text("name") ?? "")
        title = name.isEmpty ? project : name
        // In milliseconds.
        startedAt = (entry["startedAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        isBackground = text("kind") == "background"
        sessionID = text("sessionId")
        backgroundID = text("id")
        id = if let backgroundID { .background(backgroundID) } else if let pid { .process(pid) } else {
            .session(sessionID ?? "\(folder) \(startedAt?.timeIntervalSince1970 ?? 0)")
        }
        group = if status == "waiting" || state == "blocked" { .needsYou } else if state == "failed" { .failed }
            else if status == "busy" || state == "working" { .working } else { .idle }
        words = group == .needsYou ? Self.need(text("waitingFor")) : group.title
        needsOK = group == .needsYou && text("waitingFor") == "permission prompt"
    }

    /// What a session waits for.
    private static func need(_ waitingFor: String?) -> String {
        switch waitingFor {
        case "permission prompt", "worker request": "Needs your OK"
        case "input needed": "Has a question for you"
        case "sandbox request": "Needs your OK to use the network"
        case "dialog open": "Has a dialog open"
        default: "Waits for you"
        }
    }

    /// Those that wait for the person first, and then the newest. The ID decides between two that started together, so that they don't change
    /// places with each reading.
    fileprivate func comesBefore(_ other: ClaudeSession) -> Bool {
        if group != other.group { return group.rawValue < other.group.rawValue }
        let (start, otherStart) = (startedAt ?? .distantPast, other.startedAt ?? .distantPast)
        return start != otherStart ? start > otherStart : "\(id)" < "\(other.id)"
    }
}

// MARK: - Words

/// The last folder of a path, such as "app-ios". A worktree of Claude Code also has its project: "tug (fix)". The home folder is "~".
func project(of folder: String, home: String) -> String {
    let parts = folder.split(separator: "/").map(String.init)
    if parts == home.split(separator: "/").map(String.init) { return "~" }
    guard let last = parts.last else { return "/" }
    let parents = parts.dropLast().suffix(3)
    return parents.count == 3 && parents.suffix(2) == [".claude", "worktrees"] ? "\(parents.first!) (\(last))" : last
}

/// "today at 10:42", "yesterday at 18:03" or "30 Dec 2026 at 9:12", for the end of a sentence.
func startedText(_ date: Date, now: Date, calendar: Calendar) -> String {
    let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
    let day = if calendar.isDate(date, inSameDayAs: now) { "today" } else if let yesterday, calendar.isDate(date, inSameDayAs: yesterday) { "yesterday" } else {
        date.formatted(Date.FormatStyle(
            date: .abbreviated, time: .omitted, locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone
        ))
    }
    return "\(day) at \(clockTime(date))"
}
