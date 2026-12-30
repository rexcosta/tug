import AppKit
import Observation
import VersionedFolder

/// The folder with the person's data. It has to be open before any feature is made: one that starts without its data would save over it.
@MainActor @Observable
public final class DataFolder {
    /// Why the folder isn't open.
    package enum Problem: Error, Equatable {
        case inUse
        /// A later Tug wrote it.
        case newer
        case failed(String)
    }

    package private(set) var problem: Problem?
    private(set) var isOpening = false

    /// It has the folders `Data` and `Large Files`, and `History` with the older versions.
    @ObservationIgnored let place: URL
    @ObservationIgnored private let oldPreferences: UserDefaults?
    @ObservationIgnored private let keepsHistory: Bool
    @ObservationIgnored private let trash: @Sendable (URL) throws -> Void
    @ObservationIgnored private let isOtherTugOpen: @MainActor () -> Bool

    /// `~/Library/Application Support/Tug`. Named after Tug, not the bundle ID, so that a new bundle ID keeps the data. For a try with other
    /// data, Tug can be started with `-dataFolder <path>`: macOS puts that in the preferences. That folder gets none of the person's data.
    public convenience init(preferences: UserDefaults = .standard) {
        if let other = preferences.string(forKey: "dataFolder") {
            self.init(place: URL(filePath: other, directoryHint: .isDirectory), oldPreferences: nil)
        } else {
            self.init(place: .applicationSupportDirectory.appending(path: "Tug", directoryHint: .isDirectory), oldPreferences: preferences)
        }
    }

    package init(
        place: URL, oldPreferences: UserDefaults?, keepsHistory: Bool = true,
        trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
        isOtherTugOpen: @escaping @MainActor () -> Bool = DataFolder.isOtherTugOpen
    ) {
        (self.place, self.oldPreferences, self.keepsHistory) = (place, oldPreferences, keepsHistory)
        (self.trash, self.isOtherTugOpen) = (trash, isOtherTugOpen)
    }

    /// Opens the folder, and makes it the first time. Nil when that isn't possible: `problem` says why.
    public func open() async -> FolderStorage? {
        guard !isOpening else { return nil }
        isOpening = true
        defer { isOpening = false }
        let notes = OldNotes(folder: place.appending(path: "Notes", directoryHint: .isDirectory), trash: trash)
        let preferences = oldPreferences.map(OldPreferences.init)
        // A Tug from before this folder doesn't lock it, and would go on writing in the old places.
        if notes.areThere || preferences?.areThere == true, isOtherTugOpen() {
            problem = .inUse
            return nil
        }
        do {
            let (folder, contents) = try await Self.open(place, keepsHistory: keepsHistory, moving: notes, trash: trash)
            let storage = FolderStorage(folder, contents)
            await preferences?.move(to: storage)
            problem = nil
            return storage
        } catch {
            problem = switch error {
            case let problem as Problem: problem
            case VersionedFolder.Problem.inUse: .inUse
            case let problem as VersionedFolder.Problem: .failed(problem.text)
            case CocoaError.fileReadNoPermission: .failed(VersionedFolder.Problem.noAccess.text)
            default: .failed(error.localizedDescription)
            }
            return nil
        }
    }

    private nonisolated static func open(
        _ place: URL, keepsHistory: Bool, moving old: OldNotes, trash: @escaping @Sendable (URL) throws -> Void
    ) async throws -> (VersionedFolder, FolderStorage.Contents) {
        let data = place.appending(path: "Data", directoryHint: .isDirectory)
        // The ID says which history belongs to the folder. It is needed before the folder can be open.
        let found = try await onDisk { try Marker.id(in: data) }, id = found ?? UUID()
        let history = place.appending(path: "History/\(id.uuidString).git", directoryHint: .isDirectory)
        var settings = VersionedFolder.Settings(history: keepsHistory ? history : nil, author: "Tug") { VersionTitle.text($0, $1) }
        settings.largeFiles = place.appending(path: "Large Files", directoryHint: .isDirectory)
        settings.trash = trash
        let folder = try await VersionedFolder.create(data, settings: settings)
        if found == nil { try await Marker(id: id).write(to: folder) }
        try await old.move(to: folder)
        return (folder, try await FolderStorage.Contents(of: folder))
    }

    package static func isOtherTugOpen() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains { $0 != .current }
    }
}

/// `tug.json`, which marks a folder as Tug's.
struct Marker: Codable {
    /// Of the whole folder. A Tug that finds a higher number than its own leaves the folder alone.
    static let format = 1
    static let path = "tug.json"

    var format = Self.format
    /// Ties the folder to its older versions, which will be somewhere else.
    var id = UUID()

    func write(to folder: VersionedFolder) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try await folder.write(encoder.encode(self), to: Self.path)
    }

    /// The ID of a folder that isn't open yet. Nil when it has no mark. Throws when it is one of a later Tug.
    static func id(in data: URL) throws -> UUID? {
        let text: Data
        do { text = try Data(contentsOf: data.appending(path: path)) } catch CocoaError.fileReadNoSuchFile { return nil }
        /// The format alone, because the rest can be different then.
        struct Start: Decodable { let format: Int }
        do {
            guard try JSONDecoder().decode(Start.self, from: text).format <= format else { throw DataFolder.Problem.newer }
            return try JSONDecoder().decode(Marker.self, from: text).id
        } catch is DecodingError { throw DataFolder.Problem.failed("“\(path)” is damaged.") }
    }
}

/// Runs on a queue of its own: macOS can hold the first access to a folder until the person has answered its question, and Swift's own threads
/// must not wait for that.
func onDisk<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
    try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result(catching: body)) }
    }
}
