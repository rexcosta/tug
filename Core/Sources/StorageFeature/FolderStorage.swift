import Foundation
import Observation
import Shared
import VersionedFolder

/// The files of the open folder. What Tug wrote is in memory too, so that the features can read it at once. The disk follows, in the order of
/// the changes.
@MainActor @Observable
public final class FolderStorage: Storage {
    /// A copied file with more bytes goes to the folder for large files.
    nonisolated static let large: Int64 = 10_000_000

    /// Why something couldn't be saved. It is still in memory, and Tug tries again.
    public private(set) var problem: String?
    /// The files that were set aside, by their new names, until the person has seen that.
    var unreadable: [String] = []
    var largeFiles: LargeFileRule {
        didSet {
            guard largeFiles != oldValue, var mark = read(Marker.path).flatMap({ try? JSONDecoder().decode(Marker.self, from: $0) }) else { return }
            // Only what the person changed: a later Tug can have written a choice that this one doesn't know.
            if largeFiles.over != oldValue.over { mark.largeOver = largeFiles.over }
            if largeFiles.choice != oldValue.choice { mark.largeFiles = largeFiles.choice.rawValue }
            if let data = try? mark.encoded() { write(data, to: Marker.path) }
        }
    }
    /// The ID of the window that shows the attachments.
    @ObservationIgnored public var windowForQuestions: String?
    /// For tests. Nil: a sheet.
    @ObservationIgnored var askAboutLargeFiles: (@MainActor (LargeFileQuestion) async -> LargeFileQuestion.Answer?)?

    /// Writes a file. Without data, it takes away what is at the path.
    private struct Step {
        let path: String
        let data: Data?
        /// The path of a file that has to be on the disk first.
        var needs: String?

        /// Whether the file at a path is another one after this, or gone with the folder that it is in.
        func changes(_ path: String) -> Bool { path == self.path || data == nil && path.hasPrefix(self.path + "/") }
    }

    @ObservationIgnored private var folder: VersionedFolder
    /// Of the files that are not in the folder.
    struct Places: Sendable {
        var largeFiles: URL
        /// Nil: there are no older versions.
        var history: URL?
    }
    @ObservationIgnored let places: Places
    /// Opens the folder once more. Fails when another one is in its place.
    @ObservationIgnored private let reopen: @MainActor () async throws -> VersionedFolder
    /// Whether the folder was gone, such as with its disk. An open one doesn't work again when it is back.
    @ObservationIgnored private var isLost = false
    @ObservationIgnored private var search: Task<VersionedFolder, any Error>?
    @ObservationIgnored package var retryDelay: Duration = .seconds(30)
    @ObservationIgnored private var contents: Contents
    /// What the disk doesn't have yet, the oldest first.
    @ObservationIgnored private var waiting: [Step] = []
    /// What the disk didn't take the last time.
    @ObservationIgnored private var failed: [Step] = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?

    init(_ folder: VersionedFolder, _ contents: Contents, _ places: Places, reopen: @escaping @MainActor () async throws -> VersionedFolder) {
        (self.folder, self.contents, self.places, self.reopen) = (folder, contents, places, reopen)
        largeFiles = LargeFileRule(in: contents.data[Marker.path])
    }

    // MARK: Storage

    public func read(_ path: String) -> Data? { contents.data[path] }

    public func write(_ data: Data, to path: String) {
        contents.files.insert(path)
        contents.data[path] = data
        waiting.append(Step(path: path, data: data))
        save()
    }

    public func remove(_ path: String) { remove(path, once: nil) }

    private func remove(_ path: String, once other: String?) {
        let gone = contents.files.filter { $0 == path || $0.hasPrefix(path + "/") }
        contents.files.subtract(gone)
        for path in gone { (contents.data[path], contents.places[path]) = (nil, nil) }
        waiting.append(Step(path: path, data: nil, needs: other))
        save()
    }

    /// Such as "actions (unreadable 2026-12-30 180203).json".
    public func setAside(_ path: String) {
        guard let data = contents.data[path] else { return }
        let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeSeparator: .omitted, timeZone: .current)
        let time = Date.now.formatted(style.year().month().day().time(includingFractionalSeconds: false)), name = path as NSString
        let other = "\(name.deletingPathExtension) (unreadable \(time)).\(name.pathExtension)"
        write(data, to: other)
        remove(path, once: other)
        unreadable.append(other)
    }

    public func names(in folder: String) -> [String] {
        let start = folder + "/"
        let names = contents.files.lazy.filter { $0.hasPrefix(start) }.map { $0.dropFirst(start.count).prefix { $0 != "/" } }
        return Set(names.map(String.init)).sorted()
    }

    public func place(for files: [URL]) async -> FilePlace? {
        let over = largeFiles.over
        guard largeFiles.choice != .apart else { return .bySize(over: over) }
        // Without older versions, there is nothing to choose. Right after the start, only a try says whether git is there.
        await folder.makeVersion()
        guard places.history != nil, await folder.historyProblem == nil else { return .bySize(over: over) }
        if largeFiles.choice == .versions { return .versions }
        // A file that can't be read has its reason when it is copied.
        let all = try? await onDisk {
            files.compactMap { file -> LargeFileQuestion.File? in
                let values = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values?.isRegularFile == true, let size = values?.fileSize else { return nil }
                return .init(name: file.lastPathComponent, size: Int64(size))
            }
        }
        let large = (all ?? []).filter { $0.size > over && $0.size <= LargeFileRule.most }
        guard !large.isEmpty else { return .bySize(over: over) }
        guard let answer = await ask(LargeFileQuestion(files: large, over: over)) else { return nil }
        if answer.isForAll { largeFiles.choice = answer.keepsVersions ? .versions : .apart }
        return answer.keepsVersions ? .versions : .bySize(over: over)
    }

    private func ask(_ question: LargeFileQuestion) async -> LargeFileQuestion.Answer? {
        if let askAboutLargeFiles { return await askAboutLargeFiles(question) }
        return await LargeFileQuestion.ask(question, in: windowForQuestions)
    }

    public func copy(_ file: URL, to path: String, as place: FilePlace) async throws -> Int64 {
        let over = switch place {
        case .bySize(let over): over
        case .versions: LargeFileRule.most
        }
        // A file with this name may still have to go.
        await settle()
        if let problem, isHeldUp(path) { throw StorageError(errorDescription: problem) }
        do {
            try await findAgain()
            let size = try await folder.copy(file, to: path, largeOver: over)
            contents.files.insert(path)
            contents.places[path] = try? await folder.url(of: path)
            return size
        } catch { throw StorageError(errorDescription: reason(error)) }
    }

    public func url(of path: String) -> URL { contents.places[path] ?? folder.url.appending(path: path, directoryHint: .notDirectory) }

    // MARK: Saving

    /// Tries again with what couldn't be saved. Tug also does that by itself, with the next change and after a while.
    public func save() {
        retry?.cancel()
        guard saving == nil else { return }
        saving = Task {
            waiting = failed + waiting
            failed = []
            while !waiting.isEmpty {
                let step = waiting.removeFirst()
                // Only the latest content counts. But what goes away has its own on the way to the Trash.
                if step.data != nil, waiting.first(where: { $0.changes(step.path) })?.data != nil { continue }
                if let reason = isHeldUp(step) ? problem : await perform(step) {
                    problem = reason
                    failed.append(step)
                } else {
                    // An older content must not come back with the next try.
                    failed.removeAll { step.changes($0.path) }
                }
            }
            saving = nil
            if failed.isEmpty { problem = nil } else { saveLater() }
        }
    }

    private func isHeldUp(_ step: Step) -> Bool { isHeldUp(step.path) || step.needs.map { other in failed.contains { $0.path == other } } == true }

    /// Whether something here couldn't be removed yet. When that goes, it would take a new file with it. For the disk, `X.png` and `x.png` are
    /// the same.
    private func isHeldUp(_ path: String) -> Bool {
        let path = path.lowercased()
        return failed.contains { $0.data == nil && Step(path: $0.path.lowercased(), data: nil).changes(path) }
    }

    /// Returns when the disk has everything, or doesn't take it.
    private func settle() async {
        while let saving { await saving.value }
    }

    /// Whether the disk doesn't have everything yet, and Tug is on it.
    public var isSaving: Bool { saving != nil }

    /// For when Tug quits: why something can't be saved, and nil when the disk has everything. While git makes a version, a change waits for it,
    /// and git can hang.
    public func finish(within limit: Duration = .seconds(30)) async -> String? {
        let ends = await ends(within: limit) { [self] in
            await settle()
            // Once more, because the reason may be gone by now.
            if !failed.isEmpty { save() }
            await settle()
        }
        return ends ? problem : problem ?? "The disk or git needs longer than usual."
    }

    /// For when Tug quits, after `finish()`: makes a version of what git doesn't have yet. When git needs longer, Tug can quit all the same: the
    /// files are safe, and the next start makes the version.
    public func makeLastVersion(within limit: Duration = .seconds(10)) async {
        _ = await ends(within: limit) { [folder] in await folder.makeVersion() }
    }

    /// False when the time is up. The work goes on.
    private func ends(within limit: Duration, _ work: @escaping @MainActor () async -> Void) async -> Bool {
        let (ends, end) = AsyncStream.makeStream(of: Bool.self)
        Task {
            await work()
            end.yield(true)
        }
        let clock = Task {
            try? await Task.sleep(for: limit)
            end.yield(false)
        }
        defer { clock.cancel() }
        for await isDone in ends { return isDone }
        return false
    }

    // MARK: Older versions

    /// The newest first, and that one has what is there now.
    func versions() async throws(VersionsProblem) -> [VersionedFolder.Version] {
        await settle()
        do {
            try await findAgain()
            await folder.makeVersion()
            if let problem = await folder.historyProblem { throw VersionedFolder.Problem.history(problem) }
            return try await folder.versions()
        } catch VersionedFolder.Problem.history(let problem) { throw .history(problem) } catch { throw .other(reason(error)) }
    }

    /// The notes of this version, and of the one before it, that aren't there now.
    func deletedNotes(in version: VersionedFolder.Version.ID) async throws(StorageError) -> DeletedNotes {
        await settle()
        do {
            try await findAgain()
            // git has less to do then while its files are copied. A copy that it changed meanwhile can't be read, and the next try works.
            await folder.makeVersion()
            return try await DeletedNotes.find(in: version, of: places, without: contents.files)
        } catch { throw StorageError(errorDescription: reason(error)) }
    }

    func hasNote(_ id: UUID) -> Bool { contents.files.contains(DeletedNotes.file(of: id)) }

    /// `note.json` comes last. Without it, the files are no note. Gives the names of the attachments that aren't there anymore: a note comes back
    /// without them.
    func bringBack(_ notes: [DeletedNote]) async throws(StorageError) -> [String] {
        var missing: [String] = []
        for note in notes where !hasNote(note.id) {
            do {
                for (path, file) in note.files.sorted(by: { $0.key < $1.key }) {
                    // It goes where it was, whatever counts as large now.
                    let wasApart = file.path.hasPrefix(places.largeFiles.path + "/")
                    if try await onDisk({ try FolderMove.isThere(file) }) {
                        _ = try await copy(file, to: path, as: wasApart ? .bySize(over: 0) : .versions)
                    } else {
                        missing.append(URL(filePath: path).lastPathComponent)
                    }
                }
            } catch {
                remove("Notes/\(note.id.uuidString)")
                throw StorageError(errorDescription: error.localizedDescription)
            }
            write(note.text, to: DeletedNotes.file(of: note.id))
        }
        return missing
    }

    /// Nobody can go back after this. The large files that only older versions had go to the Trash.
    func deleteOlderVersions() async throws(StorageError) {
        await settle()
        do {
            try await findAgain()
            try await folder.deleteOlderVersions()
            try await onDisk { [places] in try DeletedNotes.removeOld(of: places) }
        } catch { throw StorageError(errorDescription: reason(error)) }
    }

    /// Of the files that `deleteOlderVersions()` puts in the Trash.
    func unusedLargeFilesSize() async -> Int64 {
        let used = Set(contents.places.values.map { $0.lastPathComponent.lowercased() }), folder = places.largeFiles
        return await (try? onDisk {
            // The names that the package gives them. Anything else there is the person's own.
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
                $0.wholeMatch(of: /[^\/]* [0-9][A-F][0-9A-F]{4}(\.[^.\/]*)?/) != nil && !used.contains($0.lowercased())
            }
            return try names.reduce(0) { try $0 + Int64(folder.appending(path: $1).resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        }) ?? 0
    }

    enum VersionsProblem: Error {
        case history(VersionedFolder.HistoryProblem)
        case other(String)
    }

    /// Nil when it worked. Otherwise the reason.
    private func perform(_ step: Step) async -> String? {
        do {
            try await findAgain()
            if let data = step.data { try await folder.write(data, to: step.path) } else { try await folder.remove(step.path) }
            return nil
        } catch { return reason(error) }
    }

    private func findAgain() async throws {
        guard isLost else { return }
        // A copy and a change can both need it at the same time.
        let search = search ?? Task { [folder, reopen] in
            // The old one still holds the lock of the older versions.
            await folder.close()
            return try await reopen()
        }
        self.search = search
        defer { self.search = nil }
        folder = try await search.value
        isLost = false
    }

    private func reason(_ error: any Error) -> String {
        guard let problem = error as? VersionedFolder.Problem else { return error.localizedDescription }
        if problem == .notFound { isLost = true }
        return problem.text
    }

    private func saveLater() {
        retry = Task { [weak self, retryDelay] in
            try? await Task.sleep(for: retryDelay)
            if !Task.isCancelled { self?.save() }
        }
    }
}

extension FolderStorage {
    /// What is in the folder.
    struct Contents: Sendable {
        /// The paths of all files.
        var files: Set<String> = []
        /// Of the files that Tug writes itself.
        var data: [String: Data] = [:]
        /// Where the copied files are. A large one isn't in the folder.
        var places: [String: URL] = [:]

        init(of folder: VersionedFolder) async throws(VersionedFolder.Problem) {
            files = Set(try await folder.files())
            for path in files {
                // An attachment can be a .json too, and can be huge.
                if path.hasSuffix(".json"), !path.contains("/attachments/") {
                    data[path] = try await folder.read(path)
                } else {
                    // Where nobody can say, the picture of it is missing. That is no reason to keep all others closed.
                    places[path] = try? await folder.url(of: path)
                }
            }
        }
    }
}

/// Why a file can't be copied, in words for people.
struct StorageError: LocalizedError, Equatable {
    let errorDescription: String?
}

extension VersionedFolder.Problem {
    /// For people.
    var text: String {
        switch self {
        case .notFound: "Its folder isn’t there."
        case .noAccess: "macOS doesn’t let Tug use its folder."
        case .inUse: "Another Tug uses its folder."
        case .closed: "Its folder is closed."
        case .badPath(let path): "A file here can’t have the name “\(URL(filePath: path).lastPathComponent)”."
        case .history(.inUse): "Another Tug uses the older versions."
        case .history(.gitMissing): "git isn’t installed."
        case .history(.gitTooOld(let version)): "git \(version) is too old for the older versions. They need 2.32 or later."
        case .history(.failed(let text)): "The older versions can’t be used: \(text)"
        case .failed(let text): text
        }
    }
}
