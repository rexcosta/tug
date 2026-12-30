import Foundation

/// Copies the data to another folder. The original stays until the copy is in use.
struct FolderMove: Sendable {
    static let names = ["Data", "Large Files"]
    /// What a copy is called until it is complete.
    static func unfinished(_ name: String) -> String { "\(name) (moving)" }

    let trash: @Sendable (URL) throws -> Void
    var copyItem: @Sendable (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }

    /// All is copied and compared before anything gets its name. When this stops, the next try starts anew.
    func copy(from old: URL, to new: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        // A link leads to the data, and its copy would too.
        let items = Self.names.map { ($0, old.appending(path: $0).resolvingSymlinksInPath()) }.filter { files.fileExists(atPath: $0.1.path) }
        let copies = items.map { new.appending(path: Self.unfinished($0.0)) }
        do {
            for ((name, original), copy) in zip(items, copies) {
                try remove(copy)
                try copyItem(original, copy)
                guard files.contentsEqual(atPath: original.path, andPath: copy.path) else {
                    throw DataFolder.Problem.failed(
                        "The copy of “\(name)” is different from the original. Your data is still in its old place."
                    )
                }
            }
            for ((name, _), copy) in zip(items, copies) {
                let place = new.appending(path: name)
                // At most an empty folder: see `FolderChoice`.
                try remove(place)
                try files.moveItem(at: copy, to: place)
            }
        } catch {
            for copy in copies { try? remove(copy) }
            throw error
        }
    }

    /// Puts a folder with this ID in the Trash. The one with the mark goes last, so that the next try finds what is left.
    func discard(_ folder: URL, id: UUID) throws {
        guard try Marker.id(in: folder.appending(path: "Data")) == id else { return }
        for name in Self.names.reversed() {
            let item = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: item.path) { try trash(item) }
        }
    }

    /// A copy, or an empty folder.
    private func remove(_ item: URL) throws {
        guard FileManager.default.fileExists(atPath: item.path) else { return }
        do { try FileManager.default.removeItem(at: item) } catch { try trash(item) }
    }
}
