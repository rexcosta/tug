import enum AndroidWrapper.Android
import Foundation
import enum SimulatorWrapper.Simulator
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

/// What the fakes below share: each records what it was asked, and a test can hold an answer or make it fail.
class FakeTool<Failure: Error>: @unchecked Sendable {
    private let lock = NSLock()
    private let cancelled: Failure
    private var recorded: [(call: String, device: String?)] = []
    private var chosenFailures: [String: Failure] = [:]
    private var hold: @Sendable (String) async -> Void = { _ in }

    init(cancelled: Failure) { self.cancelled = cancelled }

    func locked<Value>(_ body: () -> Value) -> Value { lock.withLock(body) }

    /// Every call, such as "start" or "screenshot outer".
    var calls: [String] { locked { recorded.map(\.call) } }
    /// Those for one device.
    func calls(of device: Device.ID) -> [String] { locked { recorded.filter { $0.device == device.name }.map(\.call) } }
    /// How many calls start with this.
    func count(_ start: String) -> Int { calls.count { $0.hasPrefix(start) } }

    /// By the start of a call: "screenshot" is for all screenshots, "screenshot inner" for some.
    var failures: [String: Failure] {
        get { locked { chosenFailures } }
        set { locked { chosenFailures = newValue } }
    }
    /// Runs before each answer, so that a test can hold it.
    var beforeAnswer: @Sendable (String) async -> Void {
        get { locked { hold } }
        set { locked { hold = newValue } }
    }

    func record(_ call: String, of device: String? = nil) { locked { recorded.append((call, device)) } }

    /// `value` is from the moment of the question, also when the answer comes much later.
    func answer<Value>(_ call: String, of device: String? = nil, _ value: () -> Value) async throws(Failure) -> Value {
        record(call, of: device)
        let value = value()
        await beforeAnswer(call)
        // Like the real ones, which stop their command.
        if Task.isCancelled { throw cancelled }
        if let failure = failures.first(where: { call.hasPrefix($0.key) })?.value { throw failure }
        return value
    }
}

// MARK: A platform, for the store

/// Answers in place of Android or Xcode. `start` and `stop` change its devices, as they do for real.
final class FakeTools: FakeTool<DeviceError>, DeviceTools, @unchecked Sendable {
    /// How a video comes out when its recording ends.
    struct VideoEnd {
        var content = FakeRecording.wholeVideo
        /// What the tool says all the same.
        var error: DeviceError?

        static let whole = Self(), broken = Self(content: Data("start".utf8))
        /// The device went off or started again, and the video is whole until then.
        static func early(_ error: DeviceError) -> Self { Self(error: error) }
    }

    let png: Data
    var videoEnd = VideoEnd.whole
    /// Where the videos went first, also of those that didn't start.
    private(set) var videoFiles: [URL] = []
    /// How many recordings someone still holds. When nobody holds a real one any more, its video is deleted from the emulator.
    var heldRecordings: Int { locked { recordings.count { $0.recording != nil } } }
    private struct Started { weak var recording: FakeRecording? }
    private var recordings: [Started] = []
    private var devicesNow: [Device]
    private var isThere = true

    init(_ devices: [Device], png: Data) {
        devicesNow = devices
        self.png = png
        super.init(cancelled: .cancelled)
    }

    var isInstalled: Bool {
        get { locked { isThere } }
        set { locked { isThere = newValue } }
    }
    var list: [Device] {
        get { locked { devicesNow } }
        set { locked { devicesNow = newValue } }
    }
    /// As when it was done in Xcode, or in Android Studio.
    func set(_ power: Device.Power, _ id: Device.ID) {
        locked { for index in devicesNow.indices where devicesNow[index].id == id { devicesNow[index].power = power } }
    }
    /// When it last started. A quick restart changes nothing else.
    func setStart(of id: Device.ID, _ time: Date) {
        locked { for index in devicesNow.indices where devicesNow[index].id == id { devicesNow[index].startedAt = time } }
    }

    func devices() async throws(DeviceError) -> [Device] {
        guard isInstalled else { throw .notInstalled }
        return try await answer("devices") { list }
    }
    func start(_ id: Device.ID) async throws(DeviceError) {
        try await answer("start", of: id.name) {}
        set(.on, id)
    }
    func waitForHomeScreen(_ id: Device.ID) async throws(DeviceError) { try await answer("home screen", of: id.name) {} }
    func stop(_ id: Device.ID) async throws(DeviceError) {
        try await answer("stop", of: id.name) {}
        set(.off, id)
    }
    func screenshot(of id: Device.ID, _ screen: Device.Screen) async throws(DeviceError) -> Data {
        try await answer("screenshot \(screen)", of: id.name) { png }
    }
    func startRecording(of id: Device.ID, _ screen: Device.Screen, to file: URL) async throws(DeviceError) -> any DeviceRecording {
        locked { videoFiles.append(file) }
        try await answer("record \(screen)", of: id.name) {}
        try! Data("start".utf8).write(to: file)
        let recording = FakeRecording(tools: self, device: id, file: file)
        locked { recordings.append(Started(recording: recording)) }
        return recording
    }
}

/// Its video is at its place once `stop` has returned. Before that, and after a failure, there is a file that doesn't play.
final class FakeRecording: DeviceRecording {
    static let wholeVideo = Data("start and end".utf8)

    private let tools: FakeTools
    private let device: Device.ID
    private let file: URL

    init(tools: FakeTools, device: Device.ID, file: URL) {
        self.tools = tools
        self.device = device
        self.file = file
    }

    var staysOnDevice: Bool { device.platform == .android }

    func stop() async throws(DeviceError) {
        try await tools.answer("end", of: device.name) {}
        try! tools.videoEnd.content.write(to: file)
        if let error = tools.videoEnd.error { throw error }
    }
}

// MARK: The clients of mobile-emulators, for the adapters

/// Answers in place of `simctl`.
final class FakeSimulator: FakeTool<Simulator.Error>, Simulator.Client, @unchecked Sendable {
    let png = Data("the screen of a simulator".utf8)
    let isInstalled = true
    var simulators: [Simulator.Device] = []
    /// What is in the movie when the recording ends. Nil: there is no movie.
    var movie: Data? = Data("a movie".utf8)
    /// Where the last screenshot went.
    private(set) var screenshotFile: URL?

    init() { super.init(cancelled: .cancelled) }

    func devices() async throws(Simulator.Error) -> [Simulator.Device] { try await answer("devices") { simulators } }
    func boot(_ device: UUID) async throws(Simulator.Error) { try await answer("boot \(device)") {} }
    func shutdown(_ device: UUID) async throws(Simulator.Error) { try await answer("shutdown \(device)") {} }
    func waitForHomeScreen(on device: UUID) async throws(Simulator.Error) { try await answer("home screen \(device)") {} }
    func screenshot(of device: UUID, screen: Simulator.Screen, to file: URL, format: Simulator.ImageFormat) async throws(Simulator.Error) {
        screenshotFile = file
        try! png.write(to: file)
        try await answer("screenshot \(screen) \(format)") {}
    }
    func startRecording(
        of device: UUID, screen: Simulator.Screen, to file: URL, codec: Simulator.VideoCodec
    ) async throws(Simulator.Error) -> any Simulator.Recording {
        try await answer("record \(screen) \(codec)") { Movie(simulator: self, file: file) }
    }

    struct Movie: Simulator.Recording {
        let simulator: FakeSimulator
        let file: URL

        func stop() async throws(Simulator.Error) {
            if let movie = simulator.movie { try! movie.write(to: file) }
            try await simulator.answer("stop recording") {}
        }
    }

    // Tug doesn't use these.
    func shutdownAll() async throws(Simulator.Error) { throw .notSupported("shutdownAll") }
    func reboot(_ device: UUID) async throws(Simulator.Error) { throw .notSupported("reboot") }
    func apps(on device: UUID) async throws(Simulator.Error) -> [Simulator.App] { throw .notSupported("apps") }
    func container(_ container: Simulator.Container, ofApp bundleID: String, on device: UUID) async throws(Simulator.Error) -> URL {
        throw .notSupported("container")
    }
}

/// Answers in place of `adb` and the emulator.
final class FakeAndroid: FakeTool<Android.Error>, Android.DevicesClient, Android.EmulatorsClient, Android.ScreenClient, @unchecked Sendable {
    let png = Data("the screen of an emulator".utf8)
    /// Each with the emulator that the package found for it. `adb` then lists the same ones, until a test says something else.
    var avds: [Android.VirtualDevice] = [] { didSet { serials = avds.compactMap(\.emulator) } }
    /// What `adb` lists.
    var serials: [Android.Device] = []
    var hasBooted = true

    init() { super.init(cancelled: .cancelled) }

    func list() async throws(Android.Error) -> [Android.VirtualDevice] { try await answer("list") { avds } }
    func start(_ name: String, options: Android.StartOptions) async throws(Android.Error) -> Android.Device {
        let started = try await answer("start \(name)") { emulator(5554, name) }
        serials.append(started)
        return started
    }
    func shutDown(_ emulator: Android.Device) async throws(Android.Error) {
        try await answer("shut down \(emulator.serial)") {}
        serials.removeAll { $0.serial == emulator.serial }
    }

    func list() async throws(Android.Error) -> [Android.Device] { try await answer("adb devices") { serials } }
    /// Like the real one: it answers at once, or not before Android has started.
    func waitUntilBooted(_ device: Android.Device) async throws(Android.Error) {
        record("waitUntilBooted \(device.serial)")
        guard !hasBooted else { return }
        try? await Task.sleep(for: patience)
        throw .cancelled
    }

    func screenshot(of device: Android.Device) async throws(Android.Error) -> Data { try await answer("screenshot \(device.serial)") { png } }
    func startRecording(of device: Android.Device, to file: URL, options: Android.RecordingOptions) async throws(Android.Error) -> any Android.Recording {
        try await answer("record \(device.serial)") { Video(android: self, device: device, file: file) }
    }

    struct Video: Android.Recording {
        let android: FakeAndroid
        let device: Android.Device
        let file: URL

        func stop() async throws(Android.Error) { try await android.answer("stop recording") {} }
    }

    // Tug doesn't use these.
    func info(of device: Android.Device) async throws(Android.Error) -> Android.DeviceInfo { throw .notSupported("info") }
    func reboot(_ device: Android.Device) async throws(Android.Error) { throw .notSupported("reboot") }
    func enableRoot(on device: Android.Device) async throws(Android.Error) { throw .notSupported("enableRoot") }
    func snapshots(of emulator: Android.Device) async throws(Android.Error) -> [String] { throw .notSupported("snapshots") }
    func saveSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) { throw .notSupported("saveSnapshot") }
    func loadSnapshot(_ name: String, on emulator: Android.Device) async throws(Android.Error) { throw .notSupported("loadSnapshot") }
    func deleteSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) { throw .notSupported("deleteSnapshot") }
}

func emulator(_ port: Int, _ avd: String?, _ state: Android.Device.State = .online) -> Android.Device {
    Android.Device(serial: "emulator-\(port)", state: state, isEmulator: true, avdName: avd, model: nil)
}
