import Foundation
import Shared

/// Files that last as long as the test. Those that are copied are in a temporary folder, because a view or an export opens them.
@MainActor public final class MemoryStorage: Storage {
    /// What was written, by path.
    public private(set) var files: [String: Data]
    /// Those that a feature couldn't understand.
    public private(set) var setAside: [String] = []
    /// What happens while a file is copied. Always something, because a copy on a disk takes a while too.
    public var whileCopying: () async -> Void = { await Task.yield() }
    /// What happens when a copy is in its folder, and the feature doesn't know it yet.
    public var onceCopied: () -> Void = {}
    private var copies: Set<String> = []
    private let folder = try! temporaryFolder()

    public init(_ files: [String: Data] = [:]) { self.files = files }

    public func read(_ path: String) -> Data? { files[path] }
    public func write(_ data: Data, to path: String) { files[path] = data }

    public func remove(_ path: String) {
        let isKept = { $0 != path && !$0.hasPrefix(path + "/") }
        files = files.filter { isKept($0.key) }
        copies = copies.filter(isKept)
        try? FileManager.default.removeItem(at: url(of: path))
    }

    public func setAside(_ path: String) {
        setAside.append(path)
        files[path] = nil
    }

    public func names(in folder: String) -> [String] {
        let start = folder + "/", all = copies.union(files.keys).filter { $0.hasPrefix(start) }
        return Set(all.map { String($0.dropFirst(start.count).prefix { $0 != "/" }) }).sorted()
    }

    /// Where the files go. Nil: the person cancelled.
    public var placeForFiles: ([URL]) async -> FilePlace? = { _ in .bySize(over: 10_000_000) }
    /// The place that each copied file got, by path.
    public private(set) var copiedAs: [String: FilePlace] = [:]
    public func place(for files: [URL]) async -> FilePlace? { await placeForFiles(files) }

    public func copy(_ file: URL, to path: String, as place: FilePlace) async throws -> Int64 {
        copiedAs[path] = place
        await whileCopying()
        let copy = url(of: path)
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        copies.insert(path)
        let size = Int64(try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        onceCopied()
        return size
    }

    public func url(of path: String) -> URL { folder.appending(path: path, directoryHint: .notDirectory) }
}

extension Storage {
    /// Most tests don't care where a file goes.
    public func copy(_ file: URL, to path: String) async throws -> Int64 { try await copy(file, to: path, as: .bySize(over: 10_000_000)) }
}

extension MemoryStorage {
    /// Writes a file with a list, as a newer Tug or a person can. Each entry is JSON.
    public func write(_ entries: [String], as list: String, to path: String) {
        write(Data(#"{"\#(list)":[\#(entries.joined(separator: ","))]}"#.utf8), to: path)
    }

    /// The entries of a list in a file, each without spaces, and with its keys from A to Z.
    public func entries(of list: String, in path: String) -> [String] {
        let file = files[path].flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return (file?[list] as? [Any] ?? []).compactMap { entry in
            let json = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])
            return json.map { String(decoding: $0, as: UTF8.self) }
        }
    }
}
