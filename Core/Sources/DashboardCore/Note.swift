import Foundation

/// A file attached to a note: a copy in the note's `attachments` folder.
public struct NoteAttachment: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// The name of the copy in the note's `attachments` folder.
    public var fileName: String
    public var size: Int64
    public var addedAt: Date

    public init(id: UUID = UUID(), fileName: String, size: Int64, addedAt: Date) {
        self.id = id
        self.fileName = fileName
        self.size = size
        self.addedAt = addedAt
    }
}

/// Text that the person keeps in Tug, with files attached to it. Saved as `note.json` in a folder of its own.
public struct Note: Codable, Hashable, Identifiable, Sendable {
    /// The version of `note.json` that this Tug writes.
    public static let format = 1

    /// A `note.json` that a later Tug wrote. This Tug neither reads nor writes it.
    public struct NewerFormat: Error, Equatable {
        public let format: Int
    }

    public var id: UUID
    public var text: String
    public var createdAt: Date
    public var changedAt: Date
    /// In the order they were added.
    public var attachments: [NoteAttachment]

    public init(id: UUID = UUID(), text: String = "", createdAt: Date, changedAt: Date? = nil, attachments: [NoteAttachment] = []) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.changedAt = changedAt ?? createdAt
        self.attachments = attachments
    }

    /// The first line that is not blank, without the spaces at its ends: what the list and notifications show.
    public var title: String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "New Note"
    }

    /// No text but spaces, and no attachments: such a note is deleted when the person leaves it.
    public var isEmpty: Bool { text.isBlank && attachments.isEmpty }

    /// Whether the text holds every word of the search, with case and accents ignored.
    public func matches(_ search: String) -> Bool {
        search.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }

    // MARK: The file

    private enum CodingKeys: String, CodingKey {
        case format, id, text, createdAt, changedAt, attachments
    }

    /// Reads the format first, so that a file of a later Tug stops here.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decode(Int.self, forKey: .format)
        guard format <= Self.format else { throw NewerFormat(format: format) }
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        changedAt = try container.decode(Date.self, forKey: .changedAt)
        attachments = try container.decode([NoteAttachment].self, forKey: .attachments)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.format, forKey: .format)
        try container.encode(id, forKey: .id)
        try container.encode(text, forKey: .text)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(changedAt, forKey: .changedAt)
        try container.encode(attachments, forKey: .attachments)
    }

    /// The note in a `note.json`. Throws `NewerFormat` for a file of a later Tug.
    public static func decode(_ data: Data) throws -> Note {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Note.self, from: data)
    }

    /// The contents of its `note.json`, readable by people too.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// A name that is not in `taken`, with case ignored as the Mac's disk ignores it: "crash.png", then
/// "crash 2.png", "crash 3.png" and so on.
func uniqueFileName(_ name: String, taken: Set<String>) -> String {
    let taken = Set(taken.map { $0.lowercased() })
    guard taken.contains(name.lowercased()) else { return name }

    let base = (name as NSString).deletingPathExtension
    let pathExtension = (name as NSString).pathExtension
    var number = 2
    while true {
        let candidate = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
        if !taken.contains(candidate.lowercased()) { return candidate }
        number += 1
    }
}

/// A title made safe as the name of a file or folder: "/" and ":" become "-", the spaces at its ends and
/// its leading dots go, and at most 100 characters stay. "New Note" when nothing is left.
func fileSafeName(_ title: String) -> String {
    var name = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    name = String(name.drop { $0 == "." })
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    name = String(name.prefix(100))
    return name.isEmpty ? "New Note" : name
}
