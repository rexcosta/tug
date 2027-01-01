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
        /// `canPutBack`: that data is gone, and Tug has older versions of it.
        case startsEmpty(URL, canPutBack: Bool)
        case taken(URL)
        /// The folder that Tug knows has files, but no `tug.json`. Someone can have emptied it, and Tug saved a file after that.
        case incomplete(URL)
    }

    /// The place that Tug remembers, and the ID of the folder there.
    private struct Remembered {
        static let key = "folder"
        let place: URL
        let id: UUID
        /// What the data in the old place was when it was copied to this one, until it is in the Trash.
        var old: [String: String]?
        /// Nil for `home`.
        var oldPlace: URL?

        init(place: URL, id: UUID, old: [String: String]?, oldPlace: URL?) {
            (self.place, self.id, self.old, self.oldPlace) = (place, id, old, oldPlace)
        }

        init?(in preferences: UserDefaults) {
            guard let saved = preferences.dictionary(forKey: Self.key), let path = saved["path"] as? String,
                let id = (saved["id"] as? String).flatMap(UUID.init)
            else { return nil }
            self.init(
                place: URL(filePath: path, directoryHint: .isDirectory), id: id, old: saved["old"] as? [String: String],
                oldPlace: (saved["oldPath"] as? String).map { URL(filePath: $0, directoryHint: .isDirectory) }
            )
        }

        func save(in preferences: UserDefaults) {
            var saved: [String: Any] = ["path": place.path, "id": id.uuidString]
            saved["old"] = old
            if old != nil { saved["oldPath"] = oldPlace?.path }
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
    @ObservationIgnored private let quiet: Duration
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

    /// `preferences` has the place, and what an older Tug kept there. After `quiet` without a change, git makes a version.
    package init(
        home: URL, usual: URL?, preferences: UserDefaults?, keepsHistory: Bool = true, quiet: Duration = .seconds(10),
        trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
        copyItem: @escaping @Sendable (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
        isOtherTugOpen: @escaping @MainActor () -> Bool = DataFolder.isOtherTugOpen
    ) {
        (self.home, self.usual, self.preferences, self.keepsHistory, self.quiet) = (home, usual, preferences, keepsHistory, quiet)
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
            stepProblem = "Tug couldn’t forget what you chose, and does it at the next start: \(error.localizedDescription)"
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
            guard case .goBack(let version) = plan.step else { return }  // The others are over: see `followMove`.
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

    /// After a power cut: all of the original is in the Trash, and Tug couldn't remember the new place anymore. `Data` got its name there last, so
    /// that place has everything.
    private func finishMove(from known: Remembered) async throws -> FolderStorage? {
        guard let plan = try? await onDisk({ [home] in try Plan.read(in: home) }), plan.folder == known.id, plan.isStarted == true,
            case .move(let new) = plan.step, try await onDisk({ try Marker.id(in: new.appending(path: "Data")) }) == known.id
        else { return nil }
        return try await enter(new, id: known.id, makesIt: false)
    }

    /// Moves the data, or uses other data, before the folder opens. Nil when there is nothing to do or it didn't work: then the known folder opens.
    private func followMove(from known: Remembered) async throws -> FolderStorage? {
        guard let plan = try? await onDisk({ [home] in try Plan.read(in: home) }), plan.folder == known.id else { return nil }
        let new: URL
        switch plan.step {
        case .goBack: return nil
        case .move(let place), .use(let place): new = place
        }
        do {
            try await onDisk { [home] in try Plan.delete(in: home) }
            guard !FolderChoice.isSame(new, known.place) else { return nil }
            if plan.isStarted == true {
                // `Data` gets its name last, so the new place has everything. As after a power cut, before Tug could remember that.
                let data = new.appending(path: "Data", directoryHint: .isDirectory)
                if try await onDisk({ try Marker.id(in: data) }) == known.id, try await isCopy(new, of: known.place) {
                    return try await move(from: known.place, to: new, id: known.id)
                }
                stepProblem = "Tug was stopped while it moved your data. It is still in \(Self.name(known.place))."
                try? await onDisk { try FolderMove.removeUnfinished(in: new) }
                return nil
            }
            // The question was about this folder. It can be another one by now.
            let found = try await onDisk { [home, usual] in try FolderChoice.look(at: new, usual: usual ?? home, home: home) }
            switch (plan.step, found) {
            case (.move, .free(let place)) where FolderChoice.isSame(place, new): break
            case (.move, .hasData(let place, known.id, _)), (.move, .taken(let place)):
                guard try await isCopy(place, of: known.place) else { throw TakenPlace(place: place) }
            case (.use, .hasData(let place, let id, _)) where FolderChoice.isSame(place, new):
                return try await enter(place, id: id, makesIt: false)
            default: throw Problem.failed("The folder isn’t what it was when you chose it.")
            }
            try await onDisk { [home] in
                var plan = plan
                plan.isStarted = true
                try plan.save(in: home)
            }
            let storage = try await move(from: known.place, to: new, id: known.id)
            if remembered?.old != nil {
                stepProblem = "Your data is in \(Self.name(new)) now. Tug couldn’t put the original in \(Self.name(known.place)) in the Trash, and tries again at the next start."
            }
            return storage
        } catch {
            isMoving = false
            try? await onDisk { [home] in try Plan.delete(in: home) }
            // When Tug knows the new place already, the old one isn't the right one anymore.
            guard let now = remembered, now.place.path == known.place.path, now.id == known.id else { throw error }
            let reason = switch error {
            case let taken as TakenPlace: "\(Self.name(taken.place)) has a folder named “Data” or “Large Files” that isn’t a copy of your data."
            case Problem.failed(let text): text
            case Problem.newer: "A newer version of Tug has changed the data there."
            default: (error as? VersionedFolder.Problem)?.text ?? error.localizedDescription
            }
            stepProblem = "Tug couldn’t use \(Self.name(new)), and your data is still in \(Self.name(known.place)): \(reason)"
            return nil
        }
    }

    nonisolated static func name(_ place: URL) -> String { (place.path as NSString).abbreviatingWithTildeInPath }

    /// What **Change…** would do with the folder that the person chose.
    enum Change: Equatable, Sendable {
        case move(URL)
        case use(URL, changed: Date)
        /// It is the one that Tug uses.
        case same
        case taken(URL)
        case failed(String)
    }

    /// Not with `-dataFolder`: the launch says which folder it is.
    var canChange: Bool { usual != nil && openID != nil }

    /// Changes nothing yet. Nil when the folder can't be changed.
    func change(to chosen: URL) async -> Change? {
        guard canChange, let usual, let known = remembered else { return nil }
        guard await (try? onDisk({ !FolderChoice.isInside(chosen, dataAt: known.place) || FolderChoice.isSame(chosen, known.place.appending(path: "Data")) })) == true
        else { return .failed("This folder is inside your data. Choose another one.") }
        do {
            let found = try await onDisk { [home] in try FolderChoice.look(at: chosen, usual: usual, home: home) }
            switch found {
            case .free(let place): return .move(place)
            case .hasData(let place, let id, let changed):
                if FolderChoice.isSame(place, known.place) { return .same }
                if try await onDisk({ try FolderMove.isSame(place.appending(path: "Data"), known.place.appending(path: "Data")) }) { return .same }
                if id == known.id, try await isCopy(place, of: known.place) { return .move(place) }
                return .use(place, changed: changed)
            case .taken(let place): return try await isCopy(place, of: known.place) ? .move(place) : .taken(place)
            }
        } catch Problem.failed(let text) { return .failed(text) } catch Problem.newer {
            return .failed("A newer version of Tug has changed the data in this folder.")
        } catch { return .failed(error.localizedDescription) }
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

    /// Whether the data that Tug knows is gone, and there are older versions of it for another place. When it is there, two folders would have one
    /// history.
    private func canPutBackElsewhere() async -> Bool {
        guard let known = remembered else { return false }
        let history = history(of: known.id)
        return await (try? onDisk { [keepsHistory] in
            try keepsHistory && FolderMove.isFolder(history) && FolderMove.names(in: known.place.appending(path: "Data")).isEmpty
        }) ?? false
    }

    /// Opens the folder that Tug knows, also without its `tug.json`.
    public func useAsItIs() async -> FolderStorage? { await opening(nil) { try await openKnown(isSure: true) } }

    /// Makes the folder anew from its newest version, when it is gone or has no `tug.json`. The large files aren't in there.
    /// `other`: an empty folder for it, such as when the disk is lost.
    public func putBack(in other: URL? = nil) async -> FolderStorage? {
        guard var known = remembered else { return nil }
        if let other {
            return await opening((other, false)) {
                guard await canPutBackElsewhere() else { throw Problem.failed("The data is there again. Try to open it.") }
                known = Remembered(place: other, id: known.id, old: nil, oldPlace: nil)
                try await onDisk { try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true) }
                try await putBack(known, to: other.appending(path: "Data", directoryHint: .isDirectory))
                return try await enter(other, id: known.id, makesIt: false)
            }
        }
        return await opening(nil) { [known] in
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
        guard try await onDisk({ try !FolderMove.names(in: data).isEmpty }) else {
            if usual != nil, let storage = try await finishMove(from: known) { return storage }
            throw Problem.notFound
        }
        let mark = try await onDisk { try Marker.id(in: data) }
        guard isSure || mark != nil else {
            question = .incomplete(known.place)
            canPutBack = await hasVersions(for: known)
            return nil
        }
        if usual != nil, let storage = try await followMove(from: known) { return storage }
        return try await enter(known.place, id: known.id, makesIt: false)
    }

    private func openChosen(_ chosen: URL, usual: URL, isSure: Bool) async throws -> FolderStorage? {
        try checkForOtherTug()
        let found = try await onDisk { [home] in try FolderChoice.look(at: chosen, usual: usual, home: home) }
        // Once a place is remembered, what is in `home` belongs to an older Tug.
        let old = remembered == nil ? try await oldData() : nil
        switch found {
        case .taken(let place):
            if let old, try await isCopy(place, of: home) { return try await move(from: home, to: place, id: old) }
            question = .taken(place)
        case .hasData(let place, let id, let changed):
            // The ID alone proves nothing: the other one can have been in use for weeks, also on another Mac.
            if id == old, try await isCopy(place, of: home) { return try await move(from: home, to: place, id: id) }
            if isSure { return try await enter(place, id: id, makesIt: false) }
            question = .hasData(place, changed: changed, oldStays: old != nil)
        case .free(let place):
            if let old { return try await move(from: home, to: place, id: old) }
            if isSure || remembered == nil { return try await enter(place, id: nil, makesIt: true) }
            question = .startsEmpty(place, canPutBack: await canPutBackElsewhere())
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
    private func isCopy(_ place: URL, of old: URL) async throws -> Bool { try await onDisk { [mover] in try mover.isCopy(place, of: old) } }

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
    private func move(from oldPlace: URL, to place: URL, id: UUID) async throws -> FolderStorage {
        isMoving = true
        // Nobody else may write there meanwhile.
        let old = try await VersionedFolder.open(oldPlace.appending(path: "Data", directoryHint: .isDirectory), settings: settings(for: oldPlace, id: nil))
        do {
            let state = try await onDisk { [mover] in
                let state = try mover.state(of: oldPlace)
                try mover.copy(from: oldPlace, to: place)
                return state
            }
            // When the old place only has a link to the new one, both have one lock.
            let isOne = try await onDisk { try FolderMove.isSame(oldPlace.appending(path: "Data"), place.appending(path: "Data")) }
            if isOne { await old.close() }
            let storage = try await enter(place, id: id, makesIt: false, moved: (oldPlace, state))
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
    /// `moved`: where the data was, and what it was when it was copied here. Then this Tug has the old folder locked.
    private func enter(_ place: URL, id: UUID?, makesIt: Bool, moved: (from: URL, state: [String: String])? = nil) async throws -> FolderStorage {
        let data = place.appending(path: "Data", directoryHint: .isDirectory)
        // The ID says which history belongs to the folder. It is needed before the folder can be open.
        let mark = try await onDisk { try Marker.id(in: data) }, id = mark ?? id ?? UUID()
        let settings = settings(for: place, id: id)
        let folder = try await makesIt ? VersionedFolder.create(data, settings: settings) : VersionedFolder.open(data, settings: settings)
        if mark == nil { try await Marker(id: id).write(to: folder) }
        if usual != nil, let preferences {
            var known = Remembered(place: place, id: id, old: nil, oldPlace: nil)
            if let moved {
                (known.old, known.oldPlace) = (moved.state, moved.from == home ? nil : moved.from)
            } else if let last = remembered, last.place.path == place.path {
                (known.old, known.oldPlace) = (last.old, last.oldPlace)
            }
            known.save(in: preferences)
            // When it can't go to the Trash now, the next start tries again.
            if let old = known.old, await discardOld(known.oldPlace ?? home, state: old, usedAt: place, isLocked: moved != nil) {
                known.old = nil
                known.save(in: preferences)
            }
        }
        try await oldNotes.move(to: folder)
        await followPlan(in: folder, id: id)
        // After that, because an older version brings its old number back.
        try await Marker.raiseFormat(in: folder)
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

    private func discardOld(_ oldPlace: URL, state: [String: String], usedAt place: URL, isLocked: Bool) async -> Bool {
        do {
            var lock: VersionedFolder?
            let data = oldPlace.appending(path: "Data", directoryHint: .isDirectory)
            // An older Tug can have it open.
            if !isLocked, try await onDisk({ try FolderMove.isThere(data) }) {
                lock = try await VersionedFolder.open(data, settings: settings(for: oldPlace, id: nil))
            }
            let isDone: Void? = try? await onDisk { [mover] in try mover.discard(oldPlace, state: state, usedAt: place) }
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
        settings.quiet = quiet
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
    /// Of the whole folder. A Tug that finds a higher number than its own leaves the folder alone. It is higher whenever an older Tug would lose
    /// something at its next save: 2 has reminders and actions of events.
    static let format = 2
    static let path = "tug.json"

    var format = Self.format
    /// Ties the folder to its older versions, which will be somewhere else.
    var id = UUID()
    /// See `LargeFileRule`. Text and not a choice: this Tug must open the folder also when a later one knows more of them.
    var largeOver: Int64?
    var largeFiles: String?

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    func write(to folder: VersionedFolder) async throws { try await folder.write(encoded(), to: Self.path) }

    static func raiseFormat(in folder: VersionedFolder) async throws {
        // Without a good mark, a step to an older version went wrong. The folder opens all the same, so that the person can take another version.
        guard let text = try await folder.read(path), var mark = try? JSONDecoder().decode(Marker.self, from: text), mark.format < format else { return }
        mark.format = format
        try await mark.write(to: folder)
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
