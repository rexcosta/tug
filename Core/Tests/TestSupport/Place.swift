import Foundation
import os
import Shared
import StorageFeature

/// Where Tug keeps its data, in the temporary folder, with a Trash of its own.
@MainActor public final class Place {
    public let url: URL
    public let bin: URL
    /// Those of an older Tug, which move into the folder.
    public let preferences = MemoryDefaults()
    public var isOtherTugOpen = false
    /// Why the Trash takes nothing.
    public let trashProblem = OSAllocatedUnfairLock<CocoaError.Code?>(initialState: nil)

    /// Fails before a step on the disk: a copy, or something that goes to the Trash.
    public var beforeEachStep: @Sendable () throws -> Void = {}
    /// What happens to a copy before Tug looks at it.
    public var afterCopy: @Sendable (URL) throws -> Void = { _ in }
    private let homeFolder: URL
    private let keepsHistory: Bool

    /// Most tests need no git, and are much faster without it.
    public init(keepsHistory: Bool = false) throws {
        self.keepsHistory = keepsHistory
        url = try temporaryFolder().appending(path: "Tug", directoryHint: .isDirectory)
        bin = try temporaryFolder()
        homeFolder = try temporaryFolder()
    }

    /// As after a start of Tug with the folder at `url`, which has the old data in it too. It asks nothing.
    public func folder() -> DataFolder { makeFolder(home: url, usual: nil) }

    /// As after a start of Tug that asks where to keep the data, with `url` as the usual place. The old data is in `home`.
    public func choosing() -> DataFolder { makeFolder(home: homeFolder, usual: url) }

    /// Where Tug kept its data before, and where the older versions are.
    public func home(_ path: String) -> URL { path.isEmpty ? homeFolder : homeFolder.appending(path: path) }
    public var home: URL { homeFolder }

    private func makeFolder(home: URL, usual: URL?) -> DataFolder {
        let trash: @Sendable (URL) throws -> Void = { [bin, trashProblem, beforeEachStep] item in
            try beforeEachStep()
            if let code = trashProblem.withLock(\.self) { throw CocoaError(code) }
            try FileManager.default.moveItem(at: item, to: bin.appending(path: uniqueFileName(item.lastPathComponent, taken: Set(contents(of: bin)))))
        }
        return DataFolder(
            home: home, usual: usual, preferences: preferences, keepsHistory: keepsHistory, trash: trash,
            copyItem: { [beforeEachStep, afterCopy] in
                try beforeEachStep()
                try FileManager.default.copyItem(at: $0, to: $1)
                try afterCopy($1)
            },
            isOtherTugOpen: { self.isOtherTugOpen }
        )
    }

    /// Keeps Tug waiting before its next step on the disk, until the test calls what this gives. It counts for the folders that come after it.
    public func holdSteps() -> () -> Void {
        let isHeld = OSAllocatedUnfairLock(initialState: true)
        beforeEachStep = { while isHeld.withLock(\.self) { usleep(1000) } }
        return { isHeld.withLock { $0 = false } }
    }

    /// The files of a new start.
    public func open(retryDelay: Duration = .seconds(60)) async throws -> FolderStorage {
        let folder = folder()
        guard let storage = await folder.open() else { throw folder.problem ?? .failed("It is opening already.") }
        storage.retryDelay = retryDelay
        return storage
    }

    public func file(_ path: String) -> URL { url.appending(path: path) }
    public func text(_ path: String) -> String? { try? String(contentsOf: file(path), encoding: .utf8) }

    // MARK: Older versions

    /// Of `folder()`.
    public var history: URL { file("History") }
    /// What `tug.json` says.
    public var id: String? { text("Data/tug.json")?.firstMatch(of: /"id" ?: ?"([0-9A-F-]{36})"/).map { String($0.1) } }

    /// Asks the history of the folder with the real git, and gives what it prints.
    public func git(_ arguments: String...) throws -> String { try git(in: history.appending(path: "\(id ?? "").git"), arguments) }
    public func git(in repository: URL, _ arguments: String...) throws -> String { try git(in: repository, arguments) }

    private func git(in repository: URL, _ arguments: [String]) throws -> String {
        let git = Process(), output = Pipe()
        git.executableURL = URL(filePath: "/usr/bin/git")
        git.arguments = ["--git-dir=\(repository.path)"] + arguments
        (git.standardOutput, git.standardError) = (output, FileHandle.nullDevice)
        try git.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        git.waitUntilExit()
        guard git.terminationStatus == 0 else { throw CocoaError(.executableNotLoadable) }
        return String(decoding: data, as: UTF8.self)
    }

    public var isWithoutVersions: Bool { (try? git("rev-parse", "HEAD")) == nil }
}

/// The names in a folder, sorted. None when it isn't there.
public func contents(of folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

/// A file of this size, which takes up no space.
public func makeFile(_ file: URL, bytes: UInt64) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: file)
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: bytes)
    try handle.close()
}

/// The rights of a file or folder, such as 0 to keep Tug out.
public func setRights(_ rights: Int, of item: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: item.path)
}
