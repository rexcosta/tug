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

    /// It has the folders `Data` and `Large Files`.
    @ObservationIgnored let place: URL
    @ObservationIgnored private let oldPreferences: UserDefaults?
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
        place: URL, oldPreferences: UserDefaults?,
        trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
        isOtherTugOpen: @escaping @MainActor () -> Bool = DataFolder.isOtherTugOpen
    ) {
        (self.place, self.oldPreferences, self.trash, self.isOtherTugOpen) = (place, oldPreferences, trash, isOtherTugOpen)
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
            let (folder, contents) = try await Self.open(place, moving: notes, trash: trash)
            let storage = FolderStorage(folder, contents)
            await preferences?.move(to: storage)
            problem = nil
            return storage
        } catch {
            problem = switch error {
            case let problem as Problem: problem
            case VersionedFolder.Problem.inUse: .inUse
            case let problem as VersionedFolder.Problem: .failed(problem.text)
            default: .failed(error.localizedDescription)
            }
            return nil
        }
    }

    private nonisolated static func open(
        _ place: URL, moving old: OldNotes, trash: @escaping @Sendable (URL) throws -> Void
    ) async throws -> (VersionedFolder, FolderStorage.Contents) {
        // There are no older versions yet, so nobody asks for a title.
        var settings = VersionedFolder.Settings(history: nil, author: "Tug") { _, _ in "" }
        settings.largeFiles = place.appending(path: "Large Files", directoryHint: .isDirectory)
        settings.trash = trash
        let folder = try await VersionedFolder.create(place.appending(path: "Data", directoryHint: .isDirectory), settings: settings)
        try await Marker.mark(folder)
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

    /// Marks a new folder. Throws when it is one of a later Tug.
    static func mark(_ folder: VersionedFolder) async throws {
        guard let data = try await folder.read(path) else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try await folder.write(encoder.encode(Marker()), to: path)
        }
        /// The format alone, because the rest can be different then.
        struct Start: Decodable { let format: Int }
        do {
            guard try JSONDecoder().decode(Start.self, from: data).format <= format else { throw DataFolder.Problem.newer }
            _ = try JSONDecoder().decode(Marker.self, from: data)
        } catch is DecodingError { throw DataFolder.Problem.failed("“\(path)” is damaged.") }
    }
}
