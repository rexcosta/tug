import AVFoundation
import Shared
import UniformTypeIdentifiers

/// A screenshot or a video in the folder.
public struct Capture: Hashable, Identifiable, Sendable {
    public enum Kind: Sendable { case screenshot, video }

    public let url: URL
    public let kind: Kind
    /// When the screenshot was taken, or when the recording began.
    public let madeAt: Date
    public var id: URL { url }

    /// Of the file, without its extension.
    public var name: String { url.deletingPathExtension().lastPathComponent }

    /// "iPhone 18 Pro (iOS 27.2)", when Tug named the file. The person can have added words at the end.
    public var source: String? { name.wholeMatch(of: /(.+) \d{4}-\d\d-\d\d at \d\d\.\d\d\.\d\d(?: .*)?/).map { String($0.1) } }

    /// Whether macOS can play a video. It can't when only a part of it is there.
    static func plays(_ video: URL) async -> Bool { (try? await AVURLAsset(url: video).load(.isPlayable)) == true }

    /// Two devices with the same name and the same system share their captures.
    public func isOf(_ device: Device) -> Bool { source == Self.source(of: device) }

    /// Safe before the date is there: the name is cut at 100 characters, and the date must stay whole.
    private static func source(of device: Device) -> String { fileSafeName("\(device.name) (\(device.system))") }

    /// Without an extension: "iPhone 18 Pro (iOS 27.2) 2026-12-25 at 21.41.07". Made of numbers and without a formatter, so it looks
    /// the same on a Mac with another calendar, other digits or a 12-hour clock, and `source` can read it.
    static func name(of device: Device, at date: Date, in timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ part: Int?) -> String { String(format: "%02d", part ?? 0) }
        let (day, time) = ([parts.month, parts.day].map(two), [parts.hour, parts.minute, parts.second].map(two))
        return "\(source(of: device)) \(([String(parts.year ?? 0)] + day).joined(separator: "-")) at \(time.joined(separator: "."))"
    }
}

/// What was captured on one day.
public struct CaptureDay: Equatable, Identifiable, Sendable {
    public let day: Date
    public let captures: [Capture]
    public var id: Date { day }
}

extension [Capture] {
    /// The newest day first. In a day, they keep their order.
    public func byDay(_ calendar: Calendar = .current) -> [CaptureDay] {
        Dictionary(grouping: self) { calendar.startOfDay(for: $0.madeAt) }
            .map { CaptureDay(day: $0.key, captures: $0.value) }
            .sorted { $0.day > $1.day }
    }
}

enum FolderError: Error, Equatable {
    /// macOS keeps Tug out of Documents, or the rights of the folder do.
    case noAccess
    case failed(String)

    init(_ error: any Error) {
        self = switch (error as? CocoaError)?.code {
        case .fileReadNoPermission, .fileWriteNoPermission: .noAccess
        default: .failed(error.localizedDescription)
        }
    }
}

/// Documents/Tug, where the captures are. Nothing else touches it. Every call runs on a queue of its own: macOS holds the first one
/// until the person has answered its question, and Swift's own threads must not wait for that.
actor CaptureFolder {
    static var usual: URL { .documentsDirectory.appending(path: "Tug", directoryHint: .isDirectory) }

    nonisolated let url: URL
    private let trash: @Sendable (URL) throws -> Void
    private let queue = DispatchSerialQueue(label: "CaptureFolder")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    init(url: URL, trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.url = url
        self.trash = trash
    }

    /// Makes the folder if it isn't there, and looks whether Tug can save in it.
    func prepare() throws(FolderError) {
        try run {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            guard FileManager.default.isWritableFile(atPath: url.path) else { throw FolderError.noAccess }
        }
    }

    /// The newest first. Nil when there is no folder: it is never made here.
    func captures() throws(FolderError) -> [Capture]? {
        try run {
            let keys: [URLResourceKey] = [.isRegularFileKey, .contentTypeKey, .creationDateKey]
            let files: [URL]
            do {
                files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
            // A file that goes away meanwhile isn't there.
            return files.compactMap { try? Self.capture($0, $0.resourceValues(forKeys: Set(keys))) }.sorted {
                // Of the same second, the higher number is the newer one.
                $0.madeAt == $1.madeAt ? $0.name.localizedStandardCompare($1.name) == .orderedDescending : $0.madeAt > $1.madeAt
            }
        }
    }

    /// Gives the file. A name that is there already gets a number.
    func save(_ png: Data, named name: String, madeAt date: Date) throws(FolderError) -> URL {
        try run {
            let file = try newFile("\(name).png")
            try png.write(to: file, options: .withoutOverwriting)
            return Self.dated(file, date)
        }
    }

    /// Moves a finished video into the folder. When that fails, it stays where it is.
    func take(_ video: URL, named name: String, madeAt date: Date) throws(FolderError) -> URL {
        try run {
            let file = try newFile("\(name).\(video.pathExtension)")
            try FileManager.default.moveItem(at: video, to: file)
            return Self.dated(file, date)
        }
    }

    func moveToTrash(_ capture: URL) throws(FolderError) {
        try run {
            // The person can have deleted it in Finder.
            do { try trash(capture) } catch CocoaError.fileNoSuchFile {}
        }
    }

    private func newFile(_ name: String) throws -> URL {
        url.appending(path: uniqueFileName(name, taken: Set(try FileManager.default.contentsOfDirectory(atPath: url.path))))
    }

    private static func dated(_ file: URL, _ date: Date) -> URL {
        // The file is safe without it.
        try? FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: file.path)
        return file
    }

    private static func capture(_ url: URL, _ values: URLResourceValues) -> Capture? {
        guard values.isRegularFile == true, let type = values.contentType else { return nil }
        let kind: Capture.Kind? = if type.conforms(to: .image) { .screenshot } else if type.conforms(to: .movie) { .video } else { nil }
        return kind.map { Capture(url: url, kind: $0, madeAt: values.creationDate ?? .distantPast) }
    }

    private func run<Value>(_ body: () throws -> Value) throws(FolderError) -> Value {
        do { return try body() } catch { throw error as? FolderError ?? FolderError(error) }
    }
}
