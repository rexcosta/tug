import Foundation

/// A new, empty folder in the temporary directory, for one test.
public func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "TugTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes text to a file, and makes its folder first.
public func write(_ text: String, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
}
