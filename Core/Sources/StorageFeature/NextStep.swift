import Foundation
import VersionedFolder

/// What Tug does at its next start, before there is any feature: one that is open would save over what comes back.
enum NextStep: Codable, Equatable {
    case goBack(version: VersionedFolder.Version.ID)
    /// Moves the data to a folder that has none.
    case move(to: URL)
    /// Uses the data in another folder. What Tug used until now stays where it is.
    case use(URL)
}

/// `next.json`, next to the older versions.
struct Plan: Codable {
    static let path = "next.json"

    let step: NextStep
    /// Of the folder that the step is for. The person can choose another one before Tug gets to it.
    let folder: UUID
    /// While Tug goes back: the version with the data of before. A start that finds this goes back to that one, because Tug was stopped when
    /// only some files had changed places.
    var before: VersionedFolder.Version.ID?
    /// While Tug moves the data. A start that finds this doesn't try again: the data is still in the old place.
    var isStarted: Bool?

    func save(in home: URL) throws {
        // Without git, nothing else has made it.
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: home.appending(path: Self.path), options: .atomic)
    }

    static func delete(in home: URL) throws {
        do { try FileManager.default.removeItem(at: home.appending(path: path)) } catch CocoaError.fileNoSuchFile {}
    }

    private static func text(in home: URL) throws -> Data? {
        do { return try Data(contentsOf: home.appending(path: path)) } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    /// Nil also when nobody can read it: `take` says so later.
    static func read(in home: URL) throws -> Plan? { try text(in: home).flatMap { try? JSONDecoder().decode(Plan.self, from: $0) } }

    /// Takes the plan away before Tug follows it. So a step that makes Tug crash isn't tried at every start.
    static func take(in home: URL) throws -> Plan? {
        guard let text = try text(in: home) else { return nil }
        try delete(in: home)
        return try JSONDecoder().decode(Plan.self, from: text)
    }
}

extension VersionedFolder {
    /// Goes back only to a version that is a whole folder of Tug. `starts` gets the version with the data of now, before anything changes.
    func goBack(to id: Version.ID, ofFolder folder: UUID, starts: @Sendable (Version.ID) async throws -> Void) async throws {
        makeVersion()
        let all = try versions()
        guard let version = all.first(where: { $0.id == id }), let now = all.first else {
            throw historyProblem.map(Problem.history) ?? Problem.failed("This version isn’t there anymore.")
        }
        try await starts(now.id)
        try goBack(to: version)
        let data = url
        guard await (try? onDisk { try Marker.id(in: data) }) != folder else { return }
        do { try goBack(to: now) } catch { throw NotAsBefore(reason: error.text) }
        throw Problem.failed("This version isn’t complete: it has no valid “\(Marker.path)”.")
    }
}

/// The data isn't what it was before the step.
struct NotAsBefore: Error { let reason: String }
