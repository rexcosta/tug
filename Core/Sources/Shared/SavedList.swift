import Foundation

/// A list in a file, with its items read one by one. What this Tug can't read stays in the file as it is, because a newer Tug can have written it.
public struct SavedList<Item: Codable>: Codable {
    public var readable: [Item]
    private var unreadable: [JSON] = []
    public var unreadableCount: Int { unreadable.count }

    public init(_ readable: [Item] = []) { self.readable = readable }

    public init(from decoder: any Decoder) throws {
        self.init()
        for entry in try [Entry](from: decoder) {
            switch entry {
            case .readable(let item): readable.append(item)
            case .unreadable(let json): unreadable.append(json)
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try (readable.map(Entry.readable) + unreadable.map(Entry.unreadable)).encode(to: encoder)
    }

    private enum Entry: Codable {
        case readable(Item), unreadable(JSON)

        init(from decoder: any Decoder) throws {
            self = if let item = try? Item(from: decoder) { .readable(item) } else { .unreadable(try JSON(from: decoder)) }
        }

        func encode(to encoder: any Encoder) throws {
            switch self {
            case .readable(let item): try item.encode(to: encoder)
            case .unreadable(let json): try json.encode(to: encoder)
            }
        }
    }
}

/// Anything that a JSON file can have.
private enum JSON: Codable {
    case null, bool(Bool), number(Decimal), text(String), list([JSON]), object([String: JSON])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        self = if value.decodeNil() {
            .null
        } else if let bool = try? value.decode(Bool.self) {
            .bool(bool)
        } else if let number = try? value.decode(Decimal.self) {
            .number(number)
        } else if let text = try? value.decode(String.self) {
            .text(text)
        } else if let list = try? value.decode([JSON].self) {
            .list(list)
        } else {
            .object(try value.decode([String: JSON].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let bool): try value.encode(bool)
        case .number(let number): try value.encode(number)
        case .text(let text): try value.encode(text)
        case .list(let list): try value.encode(list)
        case .object(let object): try value.encode(object)
        }
    }
}
