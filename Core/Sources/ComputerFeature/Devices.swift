import Foundation

/// What a `launchd_sim` says about its simulator. Tug asks no tool of Xcode for it: `simctl` can hang while the Mac is busy, which is when
/// people look here.
struct SimulatorFacts: Equatable, Sendable {
    let udid: String
    /// "iPhone 18 Pro". Nil when it doesn't say.
    let name: String?
    /// "iOS 27.0": the name of the folder of its system. Nil when it doesn't say.
    let system: String?
}

/// What a program says about the device that it is: all that a reading keeps of what the program was started with.
enum DeviceFacts: Equatable, Sendable {
    case simulator(SimulatorFacts)
    /// By the name of its AVD.
    case emulator(String)

    /// Whether Tug reads what a program of this name was started with. Only these two kinds, and never anything else.
    static func mayRead(programNamed name: String) -> Bool { name == "launchd_sim" || name.hasPrefix("qemu-system-") }

    /// Nil for a program that is no device, and for one that doesn't say which.
    init?(programNamed name: String, launch: Launch) {
        if name == "launchd_sim", let facts = SimulatorFacts(launch) {
            self = .simulator(facts)
        } else if name.hasPrefix("qemu-system-"), let avd = avd(of: launch) {
            self = .emulator(avd)
        } else {
            return nil
        }
    }
}

extension SimulatorFacts {
    /// Nil when neither the environment nor the arguments have a UDID. It is in an extension, so that the struct keeps its own initializer.
    init?(_ launch: Launch) {
        func value(_ name: String) -> String? { launch.environment[name].flatMap { $0.isEmpty ? nil : $0 } }
        guard let udid = value("SIMULATOR_UDID") ?? Self.udid(in: launch.arguments) else { return nil }
        let folder = value("SIMULATOR_ROOT")?.split(separator: "/").last { $0.hasSuffix(Self.ending) }
        self.init(udid: udid, name: value("SIMULATOR_DEVICE_NAME"), system: folder.map { String($0.dropLast(Self.ending.count)) })
    }

    private static let ending = ".simruntime"

    /// The folder after "Devices" in the path of the file that `launchd_sim` starts with.
    private static func udid(in arguments: [String]) -> String? {
        guard arguments.count > 1 else { return nil }
        let parts = arguments[1].split(separator: "/")
        guard let devices = parts.lastIndex(of: "Devices"), devices + 1 < parts.endIndex else { return nil }
        return String(parts[devices + 1])
    }
}

/// The AVD that an emulator runs: "Medium_Phone" from `-avd Medium_Phone` or from `@Medium_Phone`. Nil for a program that runs none: the
/// same program also runs other machines, such as those of colima.
func avd(of launch: Launch) -> String? {
    let arguments = launch.arguments.dropFirst()
    if let flag = arguments.firstIndex(of: "-avd"), let name = arguments[flag...].dropFirst().first, !name.isEmpty, !name.hasPrefix("-") {
        return name
    }
    return arguments.first { $0.hasPrefix("@") && $0.count > 1 }.map { String($0.dropFirst()) }
}

extension Reading {
    /// The simulators that run, by their UDID.
    var simulators: [String: SimulatorFacts] {
        let facts = devices.values.compactMap { device in if case .simulator(let facts) = device { facts } else { nil } }
        return Dictionary(facts.map { ($0.udid, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
