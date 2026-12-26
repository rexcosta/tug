// Only the two enums: both packages have a `CommandRunner` too, which would clash with the one of GHWrapper.
import enum AndroidWrapper.Android
import Foundation
import enum SimulatorWrapper.Simulator

/// Why Android's tools, or Xcode's, didn't do what Tug asked.
public enum DeviceError: Error, Equatable, Sendable {
    case notInstalled, cancelled
    /// In words for the person.
    case failed(String)
}

/// A recording that runs. Keep it until the video is saved: when nobody holds it any more, a video on an emulator is deleted.
protocol DeviceRecording: Sendable {
    /// Whether the video is on the device until `stop()` has copied it. After an error, it is still there, and `stop()` can try again.
    /// Otherwise it is on this Mac from the start, and also after an error: of a simulator that went off or started again, it has what came
    /// before.
    var staysOnDevice: Bool { get }
    /// Ends it, and returns when the video is at its place on this Mac.
    func stop() async throws(DeviceError)
}

/// What Tug asks of a platform. mobile-emulators keeps its two halves apart, so what they have in common is here.
protocol DeviceTools: Sendable {
    /// Looks at the disk only.
    var isInstalled: Bool { get }
    /// Those that can start, with what they do now.
    func devices() async throws(DeviceError) -> [Device]
    func start(_ id: Device.ID) async throws(DeviceError)
    /// Until a simulator that `start` started shows its home screen, and not the Apple logo. On Android, `start` waits for that,
    /// and this returns at once.
    func waitForHomeScreen(_ id: Device.ID) async throws(DeviceError)
    func stop(_ id: Device.ID) async throws(DeviceError)
    /// A PNG.
    func screenshot(of id: Device.ID, _ screen: Device.Screen) async throws(DeviceError) -> Data
    /// Returns once it records to `file`, in a folder that exists.
    func startRecording(of id: Device.ID, _ screen: Device.Screen, to file: URL) async throws(DeviceError) -> any DeviceRecording
}

// MARK: iOS

/// The simulators of Xcode.
struct SimulatorTools: DeviceTools {
    private let client: any Simulator.Client

    init(_ client: any Simulator.Client) { self.client = client }

    var isInstalled: Bool { client.isInstalled }

    func devices() async throws(DeviceError) -> [Device] {
        // One without its system can't start.
        try await run { () async throws(Simulator.Error) in try await client.devices() }.filter(\.isAvailable).map(Device.init)
    }

    func start(_ id: Device.ID) async throws(DeviceError) {
        try await run { () async throws(Simulator.Error) in try await client.boot(id.udid) }
    }
    func waitForHomeScreen(_ id: Device.ID) async throws(DeviceError) {
        try await run { () async throws(Simulator.Error) in try await client.waitForHomeScreen(on: id.udid) }
    }
    func stop(_ id: Device.ID) async throws(DeviceError) {
        try await run { () async throws(Simulator.Error) in try await client.shutdown(id.udid) }
    }

    func screenshot(of id: Device.ID, _ screen: Device.Screen) async throws(DeviceError) -> Data {
        let file = FileManager.default.temporaryDirectory.appending(path: "Tug-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        try await run { () async throws(Simulator.Error) in try await client.screenshot(of: id.udid, screen: .init(screen), to: file, format: .png) }
        do { return try Data(contentsOf: file) } catch { throw .failed(error.localizedDescription) }
    }

    func startRecording(of id: Device.ID, _ screen: Device.Screen, to file: URL) async throws(DeviceError) -> any DeviceRecording {
        // Not every browser plays HEVC, which is what `simctl` takes by itself.
        SimulatorRecording(recording: try await run { () async throws(Simulator.Error) in
            try await client.startRecording(of: id.udid, screen: .init(screen), to: file, codec: .h264)
        })
    }
}

private struct SimulatorRecording: DeviceRecording {
    let recording: any Simulator.Recording
    var staysOnDevice: Bool { false }

    func stop() async throws(DeviceError) { try await run { () async throws(Simulator.Error) in try await recording.stop() } }
}

private func run<Value>(_ call: () async throws(Simulator.Error) -> Value) async throws(DeviceError) -> Value {
    do throws(Simulator.Error) { return try await call() } catch { throw DeviceError(error) }
}

extension DeviceError {
    fileprivate init(_ error: Simulator.Error) {
        switch error {
        case .xcodeMissing: self = .notInstalled
        case .cancelled: self = .cancelled
        default: self = .failed(error.message)
        }
    }
}

extension Device {
    fileprivate init(_ simulator: Simulator.Device) {
        // "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
        let type = simulator.deviceType?.split(separator: ".").last ?? ""
        self.init(
            id: ID(.iOS, simulator.id.uuidString), name: simulator.name, system: simulator.runtime.name,
            kind: type.hasPrefix("iPhone") ? .phone : type.hasPrefix("iPad") ? .tablet : .other, hasTwoScreens: type.hasPrefix("iPhone-Duo"),
            longestVideo: nil, power: Power(simulator.state), startedAt: simulator.lastStarted
        )
    }
}

extension Device.Power {
    fileprivate init(_ state: Simulator.Device.State) {
        switch state {
        case .booting: self = .starting
        case .booted: self = .on
        case .shuttingDown: self = .stopping
        case .shutdown, .other: self = .off
        }
    }
}

extension Device.ID {
    /// Every ID of a simulator comes from a UDID, or from the preferences: one that isn't a UDID there is unknown to `simctl`.
    fileprivate var udid: UUID { UUID(uuidString: name) ?? UUID() }
}

extension Simulator.Screen {
    fileprivate init(_ screen: Device.Screen) { self = screen == .outer ? .outer : .inner }
}

// MARK: Android

/// The emulators of Android Studio. It remembers which emulator runs an AVD, because the package can't always tell: while one starts,
/// stops or is busy, it doesn't say its name.
actor AndroidTools: DeviceTools {
    private struct Run {
        var emulator: Android.Device
        /// `adb` can use an emulator some seconds before Android has started.
        var hasBooted: Bool
    }

    private let devicesClient: any Android.DevicesClient
    private let emulators: any Android.EmulatorsClient
    private let screen: any Android.ScreenClient
    private nonisolated let looksInstalled: @Sendable () -> Bool
    /// How long a reading waits for an answer from Android.
    private let patience: Duration
    /// Between two tries to copy a video.
    private let pause: Duration
    /// By the name of the AVD.
    private var runs: [String: Run] = [:]

    init(
        devices: any Android.DevicesClient, emulators: any Android.EmulatorsClient, screen: any Android.ScreenClient,
        isInstalled: @escaping @Sendable () -> Bool, patience: Duration = .seconds(1), pause: Duration = .seconds(2)
    ) {
        devicesClient = devices
        self.emulators = emulators
        self.screen = screen
        looksInstalled = isInstalled
        self.patience = patience
        self.pause = pause
    }

    nonisolated var isInstalled: Bool { looksInstalled() }

    func devices() async throws(DeviceError) -> [Device] {
        let avds = try await run { [emulators] () async throws(Android.Error) -> [Android.VirtualDevice] in try await emulators.list() }
        var listed: [Android.Device] = []
        if avds.contains(where: { $0.emulator == nil && runs[$0.name] != nil }) { listed = try await self.listed() }
        for avd in avds { note(avd, listed) }
        await askWhichHaveStarted()
        return avds.map { avd in Device(avd, runs[avd.name].map { $0.hasBooted ? .on : .starting } ?? .off) }
    }

    private func listed() async throws(DeviceError) -> [Android.Device] {
        try await run { [devicesClient] () async throws(Android.Error) -> [Android.Device] in try await devicesClient.list() }
    }

    private func note(_ avd: Android.VirtualDevice, _ listed: [Android.Device]) {
        let known = runs[avd.name]
        if let emulator = avd.emulator {
            runs[avd.name] = Run(emulator: emulator, hasBooted: known?.emulator.serial == emulator.serial && known?.hasBooted == true)
        } else if let known, !stillRuns(avd.name, known.emulator, listed) {
            runs[avd.name] = nil
        }
    }

    /// Whether `adb` still lists it. Without a name, it may only be busy. With another name, it is an emulator that started later and took
    /// the port, which is all that a serial says.
    private func stillRuns(_ avd: String, _ emulator: Android.Device, _ listed: [Android.Device]) -> Bool {
        listed.contains { $0.serial == emulator.serial && ($0.avdName ?? avd) == avd }
    }

    private func askWhichHaveStarted() async {
        await withTaskGroup(of: String?.self) { group in
            for (name, run) in runs where !run.hasBooted && run.emulator.state == .online {
                group.addTask { await self.hasStarted(run.emulator) ? name : nil }
            }
            for await case let name? in group { runs[name]?.hasBooted = true }
        }
    }

    /// `waitUntilBooted` answers at once when Android has started, and otherwise only when it has.
    private nonisolated func hasStarted(_ emulator: Android.Device) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { (try? await self.devicesClient.waitUntilBooted(emulator)) != nil }
            group.addTask { try? await Task.sleep(for: self.patience); return false }
            let first = await group.next() ?? false
            group.cancelAll()
            return await group.reduce(first) { $0 || $1 }
        }
    }

    func start(_ id: Device.ID) async throws(DeviceError) {
        let emulator = try await run { [emulators] () async throws(Android.Error) -> Android.Device in try await emulators.start(id.name) }
        runs[id.name] = Run(emulator: emulator, hasBooted: true)
    }

    func waitForHomeScreen(_ id: Device.ID) {}

    func stop(_ id: Device.ID) async throws(DeviceError) {
        let emulator = try await emulator(of: id)
        try await run { [emulators] () async throws(Android.Error) in try await emulators.shutDown(emulator) }
        runs[id.name] = nil
    }

    func screenshot(of id: Device.ID, _: Device.Screen) async throws(DeviceError) -> Data {
        let emulator = try await emulator(of: id)
        return try await run { [screen] () async throws(Android.Error) -> Data in try await screen.screenshot(of: emulator) }
    }

    func startRecording(of id: Device.ID, _: Device.Screen, to file: URL) async throws(DeviceError) -> any DeviceRecording {
        let emulator = try await emulator(of: id)
        let recording = try await run { [screen] () async throws(Android.Error) -> any Android.Recording in
            try await screen.startRecording(of: emulator, to: file)
        }
        return AndroidRecording(recording: recording, pause: pause)
    }

    /// Asks `adb` each time: the last reading can be old, and by now another emulator can have the port.
    private func emulator(of id: Device.ID) async throws(DeviceError) -> Android.Device {
        let listed = try await listed()
        guard let emulator = runs[id.name]?.emulator, stillRuns(id.name, emulator, listed) else { throw .failed("This emulator isn’t running") }
        return emulator
    }
}

private struct AndroidRecording: DeviceRecording {
    private static let mostTries = 3
    let recording: any Android.Recording
    let pause: Duration
    var staysOnDevice: Bool { true }

    func stop() async throws(DeviceError) {
        for attempt in 1... {
            do throws(Android.Error) {
                return try await recording.stop()
            } catch {
                if attempt == Self.mostTries || error == .cancelled { throw DeviceError(error) }
                // `adb` can lose an emulator for a moment, such as when its server starts again.
                try? await Task.sleep(for: pause)
            }
        }
    }
}

private func run<Value: Sendable>(_ call: @Sendable () async throws(Android.Error) -> Value) async throws(DeviceError) -> Value {
    do throws(Android.Error) { return try await call() } catch { throw DeviceError(error) }
}

extension DeviceError {
    fileprivate init(_ error: Android.Error) {
        if error.isSetupProblem { self = .notInstalled } else if error == .cancelled { self = .cancelled } else { self = .failed(error.message) }
    }
}

extension Device {
    /// Before Android 14, which is API 34, Android ends a recording after 3 minutes.
    fileprivate init(_ avd: Android.VirtualDevice, _ power: Power) {
        self.init(
            id: ID(.android, avd.name), name: avd.displayName ?? avd.name, system: avd.apiLevel.map { "API \($0)" } ?? "Android", kind: .phone,
            hasTwoScreens: false, longestVideo: (avd.apiLevel ?? .max) < 34 ? .seconds(180) : nil, power: power
        )
    }
}

// MARK: This Mac

extension [Device.Platform: any DeviceTools] {
    static var onThisMac: Self {
        let android = Android.client()
        return [
            .android: AndroidTools(
                devices: android.devices, emulators: android.emulators, screen: android.screen,
                isInstalled: { android.tools.adb != nil && android.tools.emulator != nil }
            ),
            .iOS: SimulatorTools(Simulator.client()),
        ]
    }
}
