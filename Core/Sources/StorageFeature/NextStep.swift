import Foundation
import VersionedFolder

/// What Tug does at its next start, before there is any feature: one that is open would save over what comes back.
enum NextStep: Codable, Equatable {
    case goBack(version: VersionedFolder.Version.ID)
}

/// `next.json`, next to the older versions.
struct Plan: Codable {
    static let path = "next.json"

    let step: NextStep
    /// Of the folder that the step is for. The person can choose another one before Tug gets to it.
    let folder: UUID

    func save(in home: URL) throws { try JSONEncoder().encode(self).write(to: home.appending(path: Self.path), options: .atomic) }

    static func delete(in home: URL) throws {
        do { try FileManager.default.removeItem(at: home.appending(path: path)) } catch CocoaError.fileNoSuchFile {}
    }

    /// Takes the plan away before Tug follows it. So a step that makes Tug crash isn't tried at every start.
    static func take(in home: URL) throws -> Plan? {
        let text: Data
        do { text = try Data(contentsOf: home.appending(path: path)) } catch CocoaError.fileReadNoSuchFile { return nil }
        try delete(in: home)
        return try JSONDecoder().decode(Plan.self, from: text)
    }
}

extension VersionedFolder {
    /// Goes back only to a version that is a whole folder of Tug.
    func goBack(to id: Version.ID, ofFolder folder: UUID) async throws {
        makeVersion()
        let all = try versions()
        guard let version = all.first(where: { $0.id == id }), let now = all.first else {
            throw historyProblem.map(Problem.history) ?? Problem.failed("This version isn’t there anymore.")
        }
        try goBack(to: version)
        let data = url
        guard await (try? onDisk { try Marker.id(in: data) }) != folder else { return }
        try goBack(to: now)
        throw Problem.failed("This version isn’t complete: it has no valid “\(Marker.path)”.")
    }
}
