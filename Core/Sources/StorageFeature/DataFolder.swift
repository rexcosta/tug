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
        /// The folder was moved or deleted, or its disk isn't there.
        case notFound
        /// macOS, or the rights of the folder, keep Tug out.
        case noAccess
        case failed(String)
    }

    /// What Tug has to know before it can open a folder.
    package enum Question: Equatable {
        /// Where to keep the data. Tug hasn't looked at any place yet.
        case place
        /// There is data of Tug. `oldStays`: the data that Tug has used on this Mac until now isn't in there.
        case hasData(URL, changed: Date, oldStays: Bool)
        /// Tug can't use the data that it knows, and there is none in this folder.
        case startsEmpty(URL)
        case taken(URL)
    }

    /// The place that Tug remembers, and the ID of the folder there.
    private struct Remembered {
        static let key = "folder"
        let place: URL
        let id: UUID

        init(place: URL, id: UUID) { (self.place, self.id) = (place, id) }

        init?(in preferences: UserDefaults) {
            guard let saved = preferences.dictionary(forKey: Self.key), let path = saved["path"] as? String,
                let id = (saved["id"] as? String).flatMap(UUID.init)
            else { return nil }
            self.init(place: URL(filePath: path, directoryHint: .isDirectory), id: id)
        }

        func save(in preferences: UserDefaults) { preferences.set(["path": place.path, "id": id.uuidString], forKey: Self.key) }
    }

    package private(set) var problem: Problem?
    package private(set) var question: Question?
    private(set) var isOpening = false
    /// While the data is copied to its new place, which can take a while.
    private(set) var isMoving = false

    /// The folder that the person chose last, when it couldn't be opened, and whether they were sure.
    private(set) var tried: (place: URL, isSure: Bool)?

    /// Where Tug kept everything before the person could choose: `~/Library/Application Support/Tug`. The older versions are still there.
    @ObservationIgnored let home: URL
    /// What Tug proposes: `~/Documents/Tug`. Nil when the data is in `home`, and Tug asks nothing.
    @ObservationIgnored let usual: URL?
    @ObservationIgnored private let preferences: UserDefaults?
    @ObservationIgnored private let keepsHistory: Bool
    @ObservationIgnored private let mover: FolderMove
    @ObservationIgnored private let isOtherTugOpen: @MainActor () -> Bool

    /// The folders in `home` are named after Tug, not the bundle ID, so that a new bundle ID keeps the older versions. For a try with other
    /// data, Tug can be started with `-dataFolder <path>`: macOS puts that in the preferences. That folder has everything in it, also its older
    /// versions, and gets none of the person's data.
    public convenience init(preferences: UserDefaults = .standard) {
        if let other = preferences.string(forKey: "dataFolder") {
            self.init(home: URL(filePath: other, directoryHint: .isDirectory), usual: nil, preferences: nil)
        } else {
            self.init(
                home: .applicationSupportDirectory.appending(path: "Tug", directoryHint: .isDirectory),
                usual: .documentsDirectory.appending(path: "Tug", directoryHint: .isDirectory), preferences: preferences
            )
        }
    }

    /// `preferences` has the place, and what an older Tug kept there.
    package init(
        home: URL, usual: URL?, preferences: UserDefaults?, keepsHistory: Bool = true,
        trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
        copyItem: @escaping @Sendable (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
        isOtherTugOpen: @escaping @MainActor () -> Bool = DataFolder.isOtherTugOpen
    ) {
        (self.home, self.usual, self.preferences, self.keepsHistory) = (home, usual, preferences, keepsHistory)
        (mover, self.isOtherTugOpen) = (FolderMove(trash: trash, copyItem: copyItem), isOtherTugOpen)
    }

    /// Where the data is, with the folders `Data` and `Large Files`. Nil until the person has chosen.
    package var place: URL? { usual == nil ? home : remembered?.place }
    private var remembered: Remembered? { usual == nil ? nil : preferences.flatMap(Remembered.init) }

    // MARK: Opening

    /// Opens the folder that Tug knows. Nil when that isn't possible: `problem` or `question` says why.
    public func open() async -> FolderStorage? {
        guard !isOpening else { return nil }
        if usual != nil, remembered == nil {
            (problem, question) = (nil, .place)
            return nil
        }
        return await opening(nil) { try await openKnown() }
    }

    /// Uses the folder that the person chose, or the usual one, and moves the data of this Mac there. Nil also when there is a question first.
    /// `isSure`: the person has answered it.
    public func use(_ chosen: URL? = nil, isSure: Bool = false) async -> FolderStorage? {
        guard let usual else { return nil }
        let place = chosen ?? usual
        return await opening((place, isSure)) { try await openChosen(place, usual: usual, isSure: isSure) }
    }

    /// The same once more: with the folder that the person chose, or with the one that Tug knows.
    public func tryAgain() async -> FolderStorage? {
        guard let tried else { return await open() }
        return await use(tried.place, isSure: tried.isSure)
    }

    private func opening(_ tried: (place: URL, isSure: Bool)?, _ body: () async throws -> FolderStorage?) async -> FolderStorage? {
        guard !isOpening else { return nil }
        (isOpening, self.tried) = (true, tried)
        defer { (isOpening, isMoving) = (false, false) }
        do {
            let storage = try await body()
            problem = nil
            if storage != nil { question = nil }
            return storage
        } catch {
            (problem, question) = (Problem(error), nil)
            return nil
        }
    }

    private func openKnown() async throws -> FolderStorage? {
        try checkForOtherTug()
        guard let known = remembered else { return try await enter(home, id: nil, makesIt: true) }
        // An empty one is no better than none: the features would start without their data, and save over it when it comes back.
        let data = known.place.appending(path: "Data", directoryHint: .isDirectory)
        guard try await onDisk({ try !FolderChoice.names(in: data).isEmpty }) else { throw Problem.notFound }
        return try await enter(known.place, id: known.id, makesIt: false)
    }

    private func openChosen(_ chosen: URL, usual: URL, isSure: Bool) async throws -> FolderStorage? {
        try checkForOtherTug()
        let found = try await onDisk { [home] in try FolderChoice.look(at: chosen, usual: usual, home: home) }
        // Once a place is remembered, what is in `home` belongs to an older Tug.
        let old = remembered == nil ? try await oldData() : nil
        switch found {
        case .taken(let place):
            question = .taken(place)
        case .hasData(let place, let id, _) where id == old:
            let (old, new) = (home.appending(path: "Data"), place.appending(path: "Data"))
            if old.resolvingSymlinksInPath().path == new.resolvingSymlinksInPath().path { return try await enter(place, id: id, makesIt: false) }
            // A move stopped there. Nobody has used that copy, and the original can have changed since.
            try await onDisk { [mover] in try mover.discard(place, id: id) }
            return try await move(to: place, id: id)
        case .hasData(let place, let id, let changed):
            if isSure { return try await enter(place, id: id, makesIt: false) }
            question = .hasData(place, changed: changed, oldStays: old != nil)
        case .free(let place):
            if let old { return try await move(to: place, id: old) }
            if isSure || remembered == nil { return try await enter(place, id: nil, makesIt: true) }
            question = .startsEmpty(place)
        }
        return nil
    }

    /// A Tug from before there was a folder for everything doesn't lock it, and would go on writing in the old places.
    private func checkForOtherTug() throws {
        if oldNotes.areThere || oldPreferences?.areThere == true, isOtherTugOpen() { throw Problem.inUse }
    }

    private var oldNotes: OldNotes { OldNotes(folder: home.appending(path: "Notes", directoryHint: .isDirectory), trash: mover.trash) }
    private var oldPreferences: OldPreferences? { preferences.map(OldPreferences.init) }

    /// The ID of the data in `home`. Nil when there is none.
    private func oldData() async throws -> UUID? {
        let data = home.appending(path: "Data", directoryHint: .isDirectory)
        if let id = try await onDisk({ try Marker.id(in: data) }) { return id }
        guard try await onDisk({ try !FolderChoice.names(in: data).isEmpty }) else { return nil }
        let folder = try await VersionedFolder.open(data, settings: settings(for: home, id: nil)), mark = Marker()
        try await mark.write(to: folder)
        await folder.close()
        return mark.id
    }

    /// The old folders go only when Tug remembers the new place: see `enter`.
    private func move(to place: URL, id: UUID) async throws -> FolderStorage {
        isMoving = true
        // Nobody else may write there meanwhile.
        let old = try await VersionedFolder.open(home.appending(path: "Data", directoryHint: .isDirectory), settings: settings(for: home, id: nil))
        do {
            try await onDisk { [mover, home] in try mover.copy(from: home, to: place) }
            let storage = try await enter(place, id: id, makesIt: false)
            await old.close()
            return storage
        } catch {
            await old.close()
            throw error
        }
    }

    /// Opens the folder at a place, and moves what is still in the places of an older Tug. `id` counts when the folder has no mark.
    private func enter(_ place: URL, id: UUID?, makesIt: Bool) async throws -> FolderStorage {
        let data = place.appending(path: "Data", directoryHint: .isDirectory)
        // The ID says which history belongs to the folder. It is needed before the folder can be open.
        let mark = try await onDisk { try Marker.id(in: data) }, id = mark ?? id ?? UUID()
        let settings = settings(for: place, id: id)
        let folder = try await makesIt ? VersionedFolder.create(data, settings: settings) : VersionedFolder.open(data, settings: settings)
        if mark == nil { try await Marker(id: id).write(to: folder) }
        if usual != nil, let preferences {
            Remembered(place: place, id: id).save(in: preferences)
            // When they can't go to the Trash now, the next start tries again.
            try? await onDisk { [mover, home] in try mover.discard(home, id: id) }
        }
        try await oldNotes.move(to: folder)
        let storage = FolderStorage(folder, try await FolderStorage.Contents(of: folder))
        await oldPreferences?.move(to: storage)
        return storage
    }

    /// Without an ID, there are no older versions.
    private func settings(for place: URL, id: UUID?) -> VersionedFolder.Settings {
        let history = id.map { home.appending(path: "History/\($0.uuidString).git", directoryHint: .isDirectory) }
        var settings = VersionedFolder.Settings(history: keepsHistory ? history : nil, author: "Tug") { VersionTitle.text($0, $1) }
        settings.largeFiles = place.appending(path: "Large Files", directoryHint: .isDirectory)
        settings.trash = mover.trash
        return settings
    }

    package static func isOtherTugOpen() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains { $0 != .current }
    }
}

extension DataFolder.Problem {
    init(_ error: any Error) {
        self = switch error {
        case let problem as Self: problem
        case VersionedFolder.Problem.inUse: .inUse
        case VersionedFolder.Problem.notFound: .notFound
        case VersionedFolder.Problem.noAccess, CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission: .noAccess
        case let problem as VersionedFolder.Problem: .failed(problem.text)
        default: .failed(error.localizedDescription)
        }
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
        do { text = try Data(contentsOf: data.appending(path: path)) } catch CocoaError.fileReadNoSuchFile { return nil } catch {
            // Something above it is a file. Anything else is no answer: a folder that Tug can't look into isn't an empty one.
            if (error as NSError).underlyingErrors.contains(where: { ($0 as? POSIXError)?.code == .ENOTDIR }) { return nil }
            throw error
        }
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
