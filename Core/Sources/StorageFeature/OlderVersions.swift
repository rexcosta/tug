import Foundation
import Observation
import VersionedFolder

/// What Settings show of the older versions.
@MainActor @Observable
final class OlderVersions {
    struct Day: Identifiable {
        let day: Date
        let versions: [VersionedFolder.Version]
        var id: Date { day }
    }

    /// The newest first.
    private(set) var days: [Day] = []
    /// Why there is no list.
    private(set) var problem: String?
    private(set) var isReading = false
    private(set) var olderVersionsSize: Int64 = 0
    private(set) var largeFilesSize: Int64 = 0
    /// Of the large files that only older versions have.
    private(set) var unusedSize: Int64 = 0
    var selection: VersionedFolder.Version.ID?

    @ObservationIgnored let storage: FolderStorage
    private var all: [VersionedFolder.Version] = []
    private var limit = 100
    @ObservationIgnored private var lastRead: Task<Void, Never>?

    init(storage: FolderStorage) { self.storage = storage }

    var hasMore: Bool { all.count > limit }
    /// The chosen one. Nil for the newest: that is what is there now.
    var chosen: VersionedFolder.Version? { all.dropFirst().first { $0.id == selection } }

    /// One after the other: what changed during the last one counts too.
    func read() async {
        let task = Task { [lastRead] in
            await lastRead?.value
            await readNow()
        }
        lastRead = task
        await task.value
    }

    func deleteAll() async throws {
        do { try await storage.deleteOlderVersions() } catch {
            await read()
            throw error
        }
        await read()
    }

    private func readNow() async {
        isReading = true
        defer { isReading = false }
        do {
            show(try await storage.versions())
            problem = nil
        } catch {
            show([])
            problem = switch error {
            case .history(let problem): Self.words(for: problem)
            case .other(let text): text
            }
        }
        await readSizes()
    }

    func show(_ versions: [VersionedFolder.Version]) {
        all = versions
        if !versions.contains(where: { $0.id == selection }) { selection = nil }
        arrange()
    }

    func showMore() {
        limit += 100
        arrange()
    }

    private func arrange() { days = Self.days(of: Array(all.prefix(limit)), calendar: .current) }

    static func days(of versions: [VersionedFolder.Version], calendar: Calendar) -> [Day] {
        Dictionary(grouping: versions) { calendar.startOfDay(for: $0.date) }.map { Day(day: $0, versions: $1) }.sorted { $0.day > $1.day }
    }

    static func words(for problem: VersionedFolder.HistoryProblem) -> String {
        let text = VersionedFolder.Problem.history(problem).text
        return switch problem {
        case .gitMissing, .gitTooOld: "\(text) To get it, run “xcode-select --install” in Terminal. Tug saves your data also without it."
        default: text
        }
    }

    private func readSizes() async {
        let places = storage.places
        let sizes = try? await onDisk { (Self.size(of: places.history), Self.size(of: places.largeFiles)) }
        (olderVersionsSize, largeFilesSize) = sizes ?? (0, 0)
        unusedSize = await storage.unusedLargeFilesSize()
    }

    private nonisolated static func size(of folder: URL?) -> Int64 {
        guard let folder = folder?.resolvingSymlinksInPath() else { return 0 }
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        var size: Int64 = 0
        while let file = files?.nextObject() as? URL {
            if let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true { size += Int64(values.fileSize ?? 0) }
        }
        return size
    }
}
