import Foundation

/// Where the copies of the files that someone attaches go.
public enum FilePlace: Equatable, Sendable {
    /// Those with more bytes go to `Large Files`, and have no older versions.
    case bySize(over: Int64)
    /// All have older versions, except those that are too large for git.
    case versions
}

/// The files that a feature keeps in Tug's folder, by their path, such as "Notes/…/note.json".
///
/// What was written last is what is read, at once. The disk follows a moment later. When it can't, Tug tells the person and tries again. So a
/// feature has nothing to do about it.
@MainActor public protocol Storage: AnyObject {
    /// Nil when there is no such file. Only for what Tug writes itself, which is in memory. For a copied file, see `url`.
    func read(_ path: String) -> Data?
    func write(_ data: Data, to path: String)
    /// Takes away a file, or a folder with everything in it.
    func remove(_ path: String)
    /// Gives a file that can't be understood another name, and tells the person.
    func setAside(_ path: String)
    /// The names of what is in a folder.
    func names(in folder: String) -> [String]
    /// Where these files of the person go. It can ask. Nil when the person cancels: then none of them is copied.
    func place(for files: [URL]) async -> FilePlace?
    /// Copies a file of the person, and gives its size.
    func copy(_ file: URL, to path: String, as place: FilePlace) async throws -> Int64
    /// Where a copied file is, to open it or to show its picture.
    func url(of path: String) -> URL
}

extension Storage {
    /// What a file holds. Nil when there is no such file. One that can't be understood is set aside, or the next save would replace it.
    public func load<Value: Decodable>(_ type: Value.Type, from path: String) -> Value? {
        guard let data = read(path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let value = try? decoder.decode(type, from: data) { return value }
        setAside(path)
        return nil
    }

    /// Saves a value so that people can read the file too, and so that a change shows only in its own lines.
    public func save(_ value: some Encodable, to path: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(value) { write(data, to: path) }
    }
}
