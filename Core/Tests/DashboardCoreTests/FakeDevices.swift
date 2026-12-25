import Foundation
@testable import DashboardCore

extension Device {
    static let mediumPhone = Device(
        id: .init(.android, "Medium_Phone"), name: "Medium Phone", system: "API 36", kind: .phone, hasTwoScreens: false, longestVideo: nil, power: .off
    )
    /// Before API 34, Android ends a recording after 3 minutes.
    static let oldPhone = Device(
        id: .init(.android, "Old_Phone"), name: "Old Phone", system: "API 33", kind: .phone, hasTwoScreens: false, longestVideo: .seconds(180), power: .off
    )
    static let iPhone18Pro = simulator("iPhone 18 Pro", "iOS 27.2", 1)
    static let iPhone17 = simulator("iPhone 17", "iOS 27.2", 2)
    static let iPhoneDuo = simulator("iPhone Duo", "iOS 27.2", 3, hasTwoScreens: true)
    static let iPadMini = simulator("iPad mini (A17 Pro)", "iOS 26.2", 4, .tablet)

    private static func simulator(_ name: String, _ system: String, _ number: Int, _ kind: Kind = .phone, hasTwoScreens: Bool = false) -> Device {
        Device(
            id: .init(.iOS, "00000000-0000-0000-0000-00000000000\(number)"), name: name, system: system, kind: kind, hasTwoScreens: hasTwoScreens,
            longestVideo: nil, power: .off
        )
    }
}
