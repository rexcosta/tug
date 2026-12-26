import Foundation
import Shared

/// A file attached to a note: a copy in the note's `attachments` folder.
struct NoteAttachment: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    /// The name of the copy in the note's `attachments` folder.
    var fileName: String
    var size: Int64
    var addedAt: Date

    init(id: UUID = UUID(), fileName: String, size: Int64, addedAt: Date) {
        self.id = id
        self.fileName = fileName
        self.size = size
        self.addedAt = addedAt
    }
}

/// Text that the person keeps in Tug, with files attached to it. Saved as `note.json` in a folder of its own.
public struct Note: Codable, Hashable, Identifiable, Sendable {
    /// The version of `note.json` that this Tug writes.
    static let format = 1

    /// A `note.json` that a later Tug wrote. This Tug neither reads nor writes it.
    struct NewerFormat: Error, Equatable {
        let format: Int
    }

    public var id: UUID
    var text: String
    var createdAt: Date
    var changedAt: Date
    /// In the order they were added.
    var attachments: [NoteAttachment]

    init(id: UUID = UUID(), text: String = "", createdAt: Date, changedAt: Date? = nil, attachments: [NoteAttachment] = []) {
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
    var isEmpty: Bool { text.isBlank && attachments.isEmpty }

    /// Whether the text holds every word of the search, with case and accents ignored.
    func matches(_ search: String) -> Bool {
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
    static func decode(_ data: Data) throws -> Note {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Note.self, from: data)
    }

    /// The contents of its `note.json`, readable by people too.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

extension ReminderSubject {
    init(_ note: Note) { self.init(note: note.id, title: note.title) }
}
