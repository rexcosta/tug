import Foundation

/// An event that is only in Tug. It never shows in the Calendar app.
struct OwnEvent: Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var notes: String
    var time: EventTime
}

/// In JSON, the keys of its time are next to its own.
extension OwnEvent: Codable {
    private enum CodingKeys: String, CodingKey { case id, title, notes }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        notes = try container.decode(String.self, forKey: .notes)
        time = try EventTime(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(notes, forKey: .notes)
        try time.encode(to: encoder)
    }
}

extension CalendarEvent {
    init(_ event: OwnEvent) { self.init(id: .own(event.id), title: event.title, time: event.time, place: nil, notes: event.notes) }
}
