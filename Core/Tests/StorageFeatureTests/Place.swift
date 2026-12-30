import Foundation
import os
import Shared
import Testing
import TestSupport
@testable import StorageFeature

/// Where Tug keeps its data, in the temporary folder, with a Trash of its own.
@MainActor final class Place {
    let url: URL
    let bin: URL
    var isOtherTugOpen = false
    /// Why the Trash takes nothing.
    let trashProblem = OSAllocatedUnfairLock<CocoaError.Code?>(initialState: nil)

    init() throws {
        url = try temporaryFolder().appending(path: "Tug", directoryHint: .isDirectory)
        bin = try temporaryFolder()
    }

    /// As after a start of Tug.
    func folder() -> DataFolder {
        let trash: @Sendable (URL) throws -> Void = { [bin, trashProblem] item in
            if let code = trashProblem.withLock(\.self) { throw CocoaError(code) }
            try FileManager.default.moveItem(at: item, to: bin.appending(path: uniqueFileName(item.lastPathComponent, taken: Set(contents(of: bin)))))
        }
        return DataFolder(place: url, trash: trash, isOtherTugOpen: { self.isOtherTugOpen })
    }

    /// The files of a new start.
    func open(retryDelay: Duration = .seconds(60)) async throws -> FolderStorage {
        let folder = folder()
        guard let storage = await folder.open() else { throw try #require(folder.problem) }
        storage.retryDelay = retryDelay
        return storage
    }

    func file(_ path: String) -> URL { url.appending(path: path) }
    func text(_ path: String) -> String? { try? String(contentsOf: file(path), encoding: .utf8) }
}

/// The names in a folder, sorted. None when it isn't there.
func contents(of folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

/// A file of this size, which takes up no space.
func makeFile(_ file: URL, bytes: UInt64) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: file)
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: bytes)
    try handle.close()
}

/// The rights of a file or folder, such as 0 to keep Tug out.
func setRights(_ rights: Int, of item: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: item.path)
}
