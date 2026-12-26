import Foundation

/// An Android emulator or an iOS simulator on this Mac.
public struct Device: Hashable, Identifiable, Sendable {
    public enum Platform: String, CaseIterable, Sendable {
        case android
        /// Also the simulators of Apple's other systems.
        case iOS
    }

    /// As text, for the preferences: "android Medium_Phone".
    public struct ID: Hashable, Sendable, LosslessStringConvertible {
        public let platform: Platform
        /// The name of an AVD, or the UDID of a simulator.
        public let name: String

        init(_ platform: Platform, _ name: String) {
            self.platform = platform
            self.name = name
        }

        public init?(_ description: String) {
            guard let space = description.firstIndex(of: " "), let platform = Platform(rawValue: String(description[..<space])) else { return nil }
            self.init(platform, String(description[description.index(after: space)...]))
        }

        public var description: String { "\(platform.rawValue) \(name)" }
    }

    /// In the order of the list.
    public enum Kind: Int, Sendable { case phone, tablet, other }
    /// An iPhone Duo has both. Every other device has only `outer`.
    public enum Screen: Hashable, Sendable { case outer, inner }
    /// What the tools say.
    public enum Power: Hashable, Sendable { case off, starting, on, stopping }

    public let id: ID
    /// "iPhone 18 Pro", or "Medium Phone".
    public let name: String
    /// "iOS 27.2", "API 36", or "Android" when its level can't be read.
    public let system: String
    public let kind: Kind
    public let hasTwoScreens: Bool
    /// After this time, a recording ends by itself. Nil: it doesn't.
    public let longestVideo: Duration?
    public internal(set) var power: Power
    /// When it last started, to the second. Nil: never, or the tools don't say, as those of Android.
    var startedAt: Date?

    /// The level of an emulator is in its row, so that all of them are together.
    fileprivate var group: String { id.platform == .android ? "Android" : system }

    /// Whether each word is in the name, in the system, or in the title of the group.
    func matches(_ search: String) -> Bool {
        let text = [name, system, group].joined(separator: " ")
        return search.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }
}

/// "Android", or a system of Apple with its version. Two runtimes of Xcode with the same name are one group.
public struct DeviceGroup: Equatable, Identifiable, Sendable {
    public let title: String
    public let devices: [Device]
    public var id: String { title }
}

extension [Device] {
    /// Android, then iOS, and then Apple's other systems by name. Of each system, the newest version comes first.
    func grouped() -> [DeviceGroup] {
        Dictionary(grouping: self, by: \.group)
            .sorted { comesBefore($0.key, $1.key) }
            .map { DeviceGroup(title: $0.key, devices: $0.value.sorted(by: comesBefore)) }
    }
}

private func comesBefore(_ a: String, _ b: String) -> Bool {
    let first = ["Android", "iOS"]
    let (systemA, systemB) = (String(a.prefix { $0 != " " }), String(b.prefix { $0 != " " }))
    guard systemA == systemB else {
        return (first.firstIndex(of: systemA) ?? first.count, systemA) < (first.firstIndex(of: systemB) ?? first.count, systemB)
    }
    return a.compare(b, options: .numeric) == .orderedDescending
}

/// By name in the order of the Finder, so 17 comes before 18.
private func comesBefore(_ a: Device, _ b: Device) -> Bool {
    guard a.kind == b.kind else { return a.kind.rawValue < b.kind.rawValue }
    let order = a.name.localizedStandardCompare(b.name)
    return order == .orderedSame ? a.id.name < b.id.name : order == .orderedAscending
}
