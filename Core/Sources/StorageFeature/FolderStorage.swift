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

    private enum Step: Equatable {
        case write(String), remove(String)

        var path: String { switch self { case .write(let path), .remove(let path): path } }
    }

    @ObservationIgnored private let folder: VersionedFolder
    @ObservationIgnored var retryDelay: Duration = .seconds(30)
    @ObservationIgnored private var contents: Contents
    /// What the disk doesn't have yet, the oldest first. A step takes the content that is there when its turn comes.
    @ObservationIgnored private var waiting: [Step] = []
    /// What the disk didn't take the last time.
    @ObservationIgnored private var failed: [Step] = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?

    init(_ folder: VersionedFolder, _ contents: Contents) {
        self.folder = folder
        self.contents = contents
    }

    // MARK: Storage

    public func read(_ path: String) -> Data? { contents.data[path] }

    public func write(_ data: Data, to path: String) {
        contents.files.insert(path)
        contents.data[path] = data
        if !waiting.contains(.write(path)) { waiting.append(.write(path)) }
        save()
    }

    public func remove(_ path: String) {
        let gone = contents.files.filter { $0 == path || $0.hasPrefix(path + "/") }
        contents.files.subtract(gone)
        for path in gone { (contents.data[path], contents.places[path]) = (nil, nil) }
        // If one of them comes back, it has to be written after this.
        waiting.removeAll { gone.contains($0.path) }
        waiting.append(.remove(path))
        save()
    }

    public func names(in folder: String) -> [String] {
        let start = folder + "/"
        let names = contents.files.lazy.filter { $0.hasPrefix(start) }.map { $0.dropFirst(start.count).prefix { $0 != "/" } }
        return Set(names.map(String.init)).sorted()
    }

    public func copy(_ file: URL, to path: String) async throws -> Int64 {
        // A file with this name may still have to go.
        await settle()
        if let problem, isHeldUp(path) { throw StorageError(errorDescription: problem) }
        do {
            let size = try await folder.copy(file, to: path, largeOver: Self.large)
            contents.files.insert(path)
            contents.places[path] = try? await folder.url(of: path)
            return size
        } catch { throw StorageError(errorDescription: error.text) }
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
                guard let reason = isHeldUp(step.path) ? problem : await perform(step) else { continue }
                problem = reason
                // It can be waiting again. Then only its later place counts, which can be after a removal.
                if !waiting.contains(step) { failed.append(step) }
            }
            saving = nil
            if failed.isEmpty { problem = nil } else { saveLater() }
        }
    }

    /// Whether something here couldn't be removed yet. When that goes, it would take a new file with it. For the disk, `X.png` and `x.png` are
    /// the same.
    private func isHeldUp(_ path: String) -> Bool {
        let path = path.lowercased()
        return failed.contains {
            guard case .remove(let item) = $0 else { return false }
            let gone = item.lowercased()
            return path == gone || path.hasPrefix(gone + "/")
        }
    }

    /// Returns when the disk has everything, or doesn't take it.
    private func settle() async {
        while let saving { await saving.value }
    }

    /// For when Tug quits: why something can't be saved, and nil when the disk has everything.
    public func finish() async -> String? {
        await settle()
        // Once more, because the reason may be gone by now.
        if !failed.isEmpty { save() }
        await settle()
        return problem
    }

    /// Nil when it worked. Otherwise the reason.
    private func perform(_ step: Step) async -> String? {
        do throws(VersionedFolder.Problem) {
            switch step {
            // Without content, it was removed meanwhile.
            case .write(let path): if let data = contents.data[path] { try await folder.write(data, to: path) }
            case .remove(let path): try await folder.remove(path)
            }
            return nil
        } catch { return error.text }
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
        case .history: "The older versions can’t be used."
        case .failed(let text): text
        }
    }
}
