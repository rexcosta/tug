import Foundation
import Testing
@testable import EmulatorsFeature

@Suite struct DeviceTests {
    @Test func androidComesFirstAndThenTheNewestSystem() {
        let devices = [
            device("iPhone 17", "iOS 26.2"), device("Apple TV", "tvOS 27.0", .other), device("iPhone 17", "iOS 27.2"), .mediumPhone,
            device("iPhone 17", "iOS 27.10"),
        ]
        #expect(devices.grouped().map(\.title) == ["Android", "iOS 27.10", "iOS 27.2", "iOS 26.2", "tvOS 27.0"])
    }

    @Test func phonesComeBeforeTabletsAnd17Before18() {
        let names = ["iPhone 18 Pro", "iPad Pro 11-inch (M5)", "iPhone 17e", "iPhone 17 Pro", "iPad mini (A17 Pro)", "iPhone 17"]
        let groups = names.map { device($0, "iOS 27.2", $0.hasPrefix("iPad") ? .tablet : .phone) }.grouped()
        #expect(groups.map(\.title) == ["iOS 27.2"])
        #expect(groups.first?.devices.map(\.name) == [
            "iPhone 17", "iPhone 17 Pro", "iPhone 17e", "iPhone 18 Pro", "iPad mini (A17 Pro)", "iPad Pro 11-inch (M5)",
        ])
    }

    /// Two runtimes of Xcode can have the same name. The person sees one system then.
    @Test func devicesOfTwoRuntimesWithOneNameAreInOneGroup() {
        let groups = [device("iPhone 17", "iOS 27.2"), device("iPhone 17", "iOS 27.2")].grouped()
        #expect(groups.map(\.devices.count) == [2])
    }

    @Test(arguments: [
        ("ipad 26", ["iPad mini (A17 Pro)"]), ("PRO  iphone", ["iPhone 18 Pro"]), ("android", ["Medium Phone", "Old Phone"]), ("36", ["Medium Phone"]),
        ("27.2 watch", []), ("", ["Medium Phone", "Old Phone", "iPhone 18 Pro", "iPad mini (A17 Pro)"]),
    ])
    func aSearchNeedsEachOfItsWords(search: String, found: [String]) {
        let devices: [Device] = [.mediumPhone, .oldPhone, .iPhone18Pro, .iPadMini]
        #expect(devices.filter { $0.matches(search) }.map(\.name) == found)
    }

    /// The preferences keep it as text.
    @Test func anIDComesBackFromItsText() {
        #expect("\(Device.mediumPhone.id)" == "android Medium_Phone")
        #expect(Device.ID("android Medium_Phone") == Device.mediumPhone.id && Device.ID("\(Device.iPhone17.id)") == Device.iPhone17.id)
        #expect(Device.ID("nothing") == nil && Device.ID("windows Phone") == nil)
    }

    private func device(_ name: String, _ system: String, _ kind: Device.Kind = .phone) -> Device {
        Device(id: .init(.iOS, UUID().uuidString), name: name, system: system, kind: kind, hasTwoScreens: false, longestVideo: nil, power: .off)
    }
}
