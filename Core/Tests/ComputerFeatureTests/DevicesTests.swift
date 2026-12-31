import Foundation
import Testing
@testable import ComputerFeature

private let udid = "4A1B2C3D-5E6F-4A7B-8C9D-0E1F2A3B4C5D"
private let runtime = "/private/var/run/com.apple.security.cryptexd/mnt/com.apple.iPhoneOS.SimulatorRuntime-v24.1.434.0.AbCdEf/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 27.0.simruntime/Contents/Resources/RuntimeRoot"
private let bootstrap = "/Users/me/Library/Developer/CoreSimulator/Devices/\(udid)/data/var/run/launchd_bootstrap.plist"
private let simulator = Launch(
    arguments: ["launchd_sim", bootstrap],
    environment: ["SIMULATOR_UDID": udid, "SIMULATOR_DEVICE_NAME": "iPhone 18 Pro", "SIMULATOR_ROOT": runtime, "HOME": "/Users/me"]
)
/// Without a window, the program has "-headless" at its end.
private let qemu = "/Library/Android/sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64-headless"
private let emulator = Launch(arguments: [qemu, "-avd", "Medium_Phone", "-read-only", "-no-window", "-no-audio"], environment: ["ANDROID_EMULATOR_WRAPPER_PID": "61"])

@Suite struct DevicesTests {
    @Test func aSimulatorSaysWhatItIs() {
        #expect(SimulatorFacts(simulator) == SimulatorFacts(udid: udid, name: "iPhone 18 Pro", system: "iOS 27.0"))
        // Without the environment, the path of its file has the UDID.
        #expect(SimulatorFacts(Launch(arguments: ["launchd_sim", bootstrap], environment: [:])) == SimulatorFacts(udid: udid, name: nil, system: nil))
        #expect(SimulatorFacts(Launch(arguments: ["launchd_sim"], environment: [:])) == nil)
    }

    @Test func anEmulatorNamesItsAVD() {
        #expect(avd(of: emulator) == "Medium_Phone")
        #expect(avd(of: Launch(arguments: [qemu, "@Medium_Phone"], environment: [:])) == "Medium_Phone")
        // The same program runs other machines too, such as those of colima.
        #expect(avd(of: Launch(arguments: ["/opt/homebrew/bin/qemu-system-aarch64", "-m", "2048", "-avd"], environment: [:])) == nil)
    }

    /// What a program was started with can hold secrets. Only the facts of a device leave it, and only of these two kinds of programs.
    @Test func onlyTheFactsOfADeviceLeaveWhatItWasStartedWith() {
        #expect(DeviceFacts(programNamed: "launchd_sim", launch: simulator) == .simulator(SimulatorFacts(udid: udid, name: "iPhone 18 Pro", system: "iOS 27.0")))
        #expect(DeviceFacts(programNamed: "qemu-system-aarch64-headless", launch: emulator) == .emulator("Medium_Phone"))
        // A machine of colima, and a program of another kind with the same arguments.
        let colima = Launch(arguments: ["qemu-system-aarch64", "-m", "2048"], environment: ["TOKEN": "secret"])
        #expect(DeviceFacts(programNamed: "qemu-system-aarch64", launch: colima) == nil && DeviceFacts(programNamed: "node", launch: emulator) == nil)
        #expect(DeviceFacts(programNamed: "launchd_sim", launch: Launch(arguments: ["launchd_sim"], environment: [:])) == nil)
        #expect(DeviceFacts.mayRead(programNamed: "launchd_sim") && DeviceFacts.mayRead(programNamed: "qemu-system-x86_64"))
        #expect(!DeviceFacts.mayRead(programNamed: "zsh") && !DeviceFacts.mayRead(programNamed: "qemu-img"))
    }

    @Test func everythingUnderThemIsTheirRow() {
        let now = reading([
            program(50, "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/launchd_sim"),
            program(51, "\(runtime)/System/Library/CoreServices/SpringBoard.app/SpringBoard", parent: 50),
            program(52, "/Users/me/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers/Bundle/Application/A1/Parcel.app/Parcel", parent: 51),
            // Android Studio started the emulator, and is an app.
            program(60, "/Applications/Android Studio.app/Contents/MacOS/studio"),
            program(61, qemu, parent: 60),
            program(62, "/Library/Android/sdk/emulator/netsimd", parent: 61),
            // It is from the same folder, and `launchd` is its parent.
            program(63, "/Library/Android/sdk/emulator/crashpad_handler"),
            // A machine of colima is no emulator.
            program(70, "/opt/homebrew/bin/qemu-system-aarch64"),
        ], dock: [60], launches: [50: simulator, 61: emulator, 70: Launch(arguments: ["qemu-system-aarch64", "-m", "2048"], environment: [:])])
        let kinds = now.kinds()
        func id(_ pid: Int32) -> Program.ID { .init(pid: pid, start: 1) }
        #expect(kinds[id(50)] == .simulator(udid) && kinds[id(51)] == .simulator(udid) && kinds[id(52)] == .simulator(udid))
        #expect(kinds[id(61)] == .emulator("Medium_Phone") && kinds[id(62)] == .emulator("Medium_Phone"))
        #expect(kinds[id(60)] == .app("/Applications/Android Studio.app") && kinds[id(70)] == .program("qemu-system-aarch64"))
        #expect(kinds[id(63)] == .program("crashpad_handler"))
        #expect(now.simulators == [udid: SimulatorFacts(udid: udid, name: "iPhone 18 Pro", system: "iOS 27.0")])
    }

    @Test func aDeviceAlwaysHasARow() {
        let now = reading([program(50, "/x/launchd_sim", memory: MB), program(61, qemu, memory: MB)], launches: [50: simulator, 61: emulator])
        // Both have 1 MB, so their names decide: "4CBB…" is before "Medium_Phone".
        #expect(now.rows(before: nil).map(\.id) == [.system, .simulator(udid), .emulator("Medium_Phone"), .others])
    }

    /// Tug couldn't read what it was started with: it is still one row.
    @Test func aSimulatorWithoutItsFactsIsARowByItsNumber() {
        let kinds = reading([program(50, "/x/launchd_sim"), program(51, "/x/backboardd", parent: 50)]).kinds()
        #expect(kinds[.init(pid: 51, start: 1)] == .simulator("50"))
    }
}
