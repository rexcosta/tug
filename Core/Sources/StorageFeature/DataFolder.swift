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
        /// The folder that Tug knows has files, but no `tug.json`. Someone can have emptied it, and Tug saved a file after that.
        case incomplete(URL)
    }

    /// The place that Tug remembers, and the ID of the folder there.
    private struct Remembered {
        static let key = "folder"
        let place: URL
        let id: UUID
        /// What the data in `home` was when it was copied to the place, until it is in the Trash.
        var old: [String: String]?

        init(place: URL, id: UUID, old: [String: String]?) { (self.place, self.id, self.old) = (place, id, old) }

        init?(in preferences: UserDefaults) {
            guard let saved = preferences.dictionary(forKey: Self.key), let path = saved["path"] as? String,
                let id = (saved["id"] as? String).flatMap(UUID.init)
            else { return nil }
            self.init(place: URL(filePath: path, directoryHint: .isDirectory), id: id, old: saved["old"] as? [String: String])
        }

        func save(in preferences: UserDefaults) {
            var saved: [String: Any] = ["path": place.path, "id": id.uuidString]
            saved["old"] = old
            preferences.set(saved, forKey: Self.key)
        }
    }

    package private(set) var problem: Problem?
    package private(set) var question: Question?
    /// With `.notFound`: whether Tug has older versions of the data, and a disk to put them on.
    private(set) var canPutBack = false
    private(set) var isOpening = false
    /// While the data is copied to its new place, which can take a while.
    private(set) var isMoving = false

    /// What Tug does at its next start. It starts again by itself when it can quit.
    private(set) var plan: Plan?
    public var hasPlan: Bool { plan != nil }
    /// What the person has to know about the step that was planned before this start.
    var stepProblem: String?
    @ObservationIgnored private var openID: UUID?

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

    // MARK: The next start

    func plan(_ step: NextStep) throws {
        guard let openID else { return }
        let plan = Plan(step: step, folder: openID)
        try plan.save(in: home)
        self.plan = plan
    }

    /// For when Tug doesn't quit after all.
    public func forgetPlan() {
        guard hasPlan else { return }
        plan = nil
        do { try Plan.delete(in: home) } catch {
            stepProblem = "Tug couldn’t forget that you want to go back, and does it at the next start: \(error.localizedDescription)"
        }
    }

    private func followPlan(in folder: VersionedFolder, id: UUID) async {
        do {
            guard let plan = try await onDisk({ [home] in try Plan.take(in: home) }), plan.folder == id else { return }
            defer { try? Plan.delete(in: home) }
            if let before = plan.before {
                do {
                    // Tug can be stopped here too.
                    try await folder.goBack(to: before, ofFolder: id) { [home] _ in try await onDisk { try plan.save(in: home) } }
                } catch let error as NotAsBefore { throw error } catch {
                    throw NotAsBefore(reason: (error as? VersionedFolder.Problem)?.text ?? error.localizedDescription)
                }
                stepProblem = "Tug was stopped while it went back to an older version. You have the data of before again."
                return
            }
            guard case .goBack(let version) = plan.step else { return }
            try await folder.goBack(to: version, ofFolder: id) { [home] before in
                var plan = plan
                plan.before = before
                try await onDisk { [plan] in try plan.save(in: home) }
            }
        } catch let error as NotAsBefore {
            stepProblem = "Tug couldn’t go back, and your data may not be complete. In Settings > Data, go back to a version that is: \(error.reason)"
        } catch {
            let reason = (error as? VersionedFolder.Problem)?.text ?? error.localizedDescription
            stepProblem = "Tug couldn’t go back to the older version, and nothing has changed: \(reason)"
        }
    }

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

    private struct TakenPlace: Error { let place: URL }

    private func opening(_ tried: (place: URL, isSure: Bool)?, _ body: () async throws -> FolderStorage?) async -> FolderStorage? {
        guard !isOpening else { return nil }
        (isOpening, canPutBack, self.tried) = (true, false, tried)
        defer { (isOpening, isMoving) = (false, false) }
        do {
            let storage = try await body()
            problem = nil
            if storage != nil { question = nil }
            return storage
        } catch let taken as TakenPlace {
            (problem, question) = (nil, .taken(taken.place))
            return nil
        } catch {
            (problem, question) = (Problem(error), nil)
            if problem == .notFound, tried == nil, let known = remembered { canPutBack = await hasVersions(for: known) }
            return nil
        }
    }

    private func hasVersions(for known: Remembered) async -> Bool {
        let history = history(of: known.id)
        return await (try? onDisk { [keepsHistory] in
            keepsHistory && FolderMove.isFolder(history) && FolderMove.isFolder(known.place.deletingLastPathComponent())
        }) ?? false
    }

    /// Opens the folder that Tug knows, also without its `tug.json`.
    public func useAsItIs() async -> FolderStorage? { await opening(nil) { try await openKnown(isSure: true) } }

    /// Makes the folder anew from its newest version, when it is gone or has no `tug.json`. The large files aren't in there.
    public func putBack() async -> FolderStorage? {
        guard let known = remembered else { return nil }
        return await opening(nil) {
            let data = known.place.appending(path: "Data", directoryHint: .isDirectory)
            // It can be there again by now.
            if try await onDisk({ try Marker.id(in: data) }) == nil { try await putBack(known, to: data) }
            return try await openKnown()
        }
    }

    private func putBack(_ known: Remembered, to data: URL) async throws {
        // Under another name until it is complete: a later start takes any `Data` for the whole.
        let new = known.place.appending(path: FolderMove.unfinished("Data"), directoryHint: .isDirectory)
        let remove: @Sendable () throws -> Void = { if try FolderMove.isThere(new) { try FileManager.default.removeItem(at: new) } }
        try await onDisk(remove)
        do {
            let folder = try await VersionedFolder.create(new, settings: settings(for: known.place, id: known.id))
            do {
                // When someone emptied the folder while Tug was open, the newest version is empty too.
                var isBack = false
                for version in try await folder.versions() where !isBack {
                    try await folder.goBack(to: version)
                    // A damaged mark can be why someone wants an older version.
                    do { isBack = try await onDisk { try Marker.id(in: new) } == known.id } catch Problem.failed {}
                }
                await folder.close()
                guard isBack else { throw Problem.failed("The older versions have no data of Tug.") }
            } catch {
                await folder.close()
                throw error
            }
            try await onDisk {
                if try FolderMove.names(in: data).isEmpty { try FolderMove.removeEmpty(data) } else {
                    let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeSeparator: .omitted, timeZone: .current)
                    let time = Date.now.formatted(style.year().month().day().time(includingFractionalSeconds: false))
                    try FileManager.default.moveItem(at: data, to: known.place.appending(path: "Data (replaced \(time))"))
                }
                try FileManager.default.moveItem(at: new, to: data)
            }
        } catch {
            try? await onDisk(remove)
            throw error is FolderMove.Taken ? TakenPlace(place: known.place) : error
        }
    }

    private func openKnown(isSure: Bool = false) async throws -> FolderStorage? {
        try checkForOtherTug()
        guard let known = remembered else { return try await enter(home, id: nil, makesIt: true) }
        // An empty one is no better than none: the features would start without their data, and save over it when it comes back.
        let data = known.place.appending(path: "Data", directoryHint: .isDirectory)
        guard try await onDisk({ try !FolderMove.names(in: data).isEmpty }) else { throw Problem.notFound }
        let mark = try await onDisk { try Marker.id(in: data) }
        guard isSure || mark != nil else {
            question = .incomplete(known.place)
            canPutBack = await hasVersions(for: known)
            return nil
        }
        return try await enter(known.place, id: known.id, makesIt: false)
    }

    private func openChosen(_ chosen: URL, usual: URL, isSure: Bool) async throws -> FolderStorage? {
        try checkForOtherTug()
        let found = try await onDisk { [home] in try FolderChoice.look(at: chosen, usual: usual, home: home) }
        // Once a place is remembered, what is in `home` belongs to an older Tug.
        let old = remembered == nil ? try await oldData() : nil
        switch found {
        case .taken(let place):
            if let old, try await isCopy(place) { return try await move(to: place, id: old) }
            question = .taken(place)
        case .hasData(let place, let id, let changed):
            // The ID alone proves nothing: the other one can have been in use for weeks, also on another Mac.
            if id == old, try await isCopy(place) { return try await move(to: place, id: id) }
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

    /// Whether a move to this place stopped at its end.
    private func isCopy(_ place: URL) async throws -> Bool { try await onDisk { [mover, home] in try mover.isCopy(place, of: home) } }

    /// The ID of the data in `home`. Nil when there is none.
    private func oldData() async throws -> UUID? {
        // Someone moved it to another disk. Without that disk, it only looks as if there were none.
        try await onDisk { [home] in
            for name in FolderMove.names where try FolderMove.isDeadLink(home.appending(path: name)) {
                let path = (home.appending(path: name).path as NSString).abbreviatingWithTildeInPath
                throw Problem.failed("\(path)\nThis is a link to a folder that isn’t there, such as on a disk that isn’t connected.")
            }
        }
        let data = home.appending(path: "Data", directoryHint: .isDirectory)
        if let id = try await onDisk({ try Marker.id(in: data) }) { return id }
        guard try await onDisk({ try !FolderMove.names(in: data).isEmpty }) else { return nil }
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
            let state = try await onDisk { [mover, home] in
                let state = try mover.state(of: home)
                try mover.copy(from: home, to: place)
                return state
            }
            // When the old place only has a link to the new one, both have one lock.
            let isOne = try await onDisk { [home] in try FolderMove.isSame(home.appending(path: "Data"), place.appending(path: "Data")) }
            if isOne { await old.close() }
            let storage = try await enter(place, id: id, makesIt: false, moved: state)
            await old.close()
            return storage
        } catch is FolderMove.Taken {
            await old.close()
            throw TakenPlace(place: place)
        } catch {
            await old.close()
            throw error
        }
    }

    /// Opens the folder at a place, and moves what is still in the places of an older Tug. `id` counts when the folder has no mark.
    /// `moved`: what the data in `home` was when it was copied there. Then this Tug has it locked.
    private func enter(_ place: URL, id: UUID?, makesIt: Bool, moved: [String: String]? = nil) async throws -> FolderStorage {
        let data = place.appending(path: "Data", directoryHint: .isDirectory)
        // The ID says which history belongs to the folder. It is needed before the folder can be open.
        let mark = try await onDisk { try Marker.id(in: data) }, id = mark ?? id ?? UUID()
        let settings = settings(for: place, id: id)
        let folder = try await makesIt ? VersionedFolder.create(data, settings: settings) : VersionedFolder.open(data, settings: settings)
        if mark == nil { try await Marker(id: id).write(to: folder) }
        if usual != nil, let preferences {
            var known = Remembered(place: place, id: id, old: moved ?? (remembered?.place.path == place.path ? remembered?.old : nil))
            known.save(in: preferences)
            // When it can't go to the Trash now, the next start tries again.
            if let old = known.old, await discardOld(old, usedAt: place, isLocked: moved != nil) {
                known.old = nil
                known.save(in: preferences)
            }
        }
        try await oldNotes.move(to: folder)
        await followPlan(in: folder, id: id)
        openID = id
        let places = FolderStorage.Places(
            largeFiles: place.appending(path: "Large Files", directoryHint: .isDirectory), history: keepsHistory ? history(of: id) : nil
        )
        let storage = FolderStorage(folder, try await FolderStorage.Contents(of: folder), places) {
            // Something else can be in its place.
            guard try await onDisk({ try Marker.id(in: data) }) == id else { throw VersionedFolder.Problem.notFound }
            return try await VersionedFolder.open(data, settings: settings)
        }
        await oldPreferences?.move(to: storage)
        return storage
    }

    private func discardOld(_ state: [String: String], usedAt place: URL, isLocked: Bool) async -> Bool {
        do {
            var lock: VersionedFolder?
            let data = home.appending(path: "Data", directoryHint: .isDirectory)
            // An older Tug can have it open.
            if !isLocked, try await onDisk({ try FolderMove.isThere(data) }) {
                lock = try await VersionedFolder.open(data, settings: settings(for: home, id: nil))
            }
            let isDone: Void? = try? await onDisk { [mover, home] in try mover.discard(home, state: state, usedAt: place) }
            await lock?.close()
            return isDone != nil
        } catch { return false }
    }

    private func history(of id: UUID) -> URL { home.appending(path: "History/\(id.uuidString).git", directoryHint: .isDirectory) }

    /// Without an ID, there are no older versions.
    private func settings(for place: URL, id: UUID?) -> VersionedFolder.Settings {
        var settings = VersionedFolder.Settings(history: keepsHistory ? id.map(history) : nil, author: "Tug") { VersionTitle.text($0, $1) }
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
