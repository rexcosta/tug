import Foundation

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
    /// The names of what is in a folder.
    func names(in folder: String) -> [String]
    /// Copies a file of the person, and gives its size.
    func copy(_ file: URL, to path: String) async throws -> Int64
    /// Where a copied file is, to open it or to show its picture.
    func url(of path: String) -> URL
}
