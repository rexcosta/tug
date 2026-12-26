import enum AndroidWrapper.Android
import Foundation
import enum SimulatorWrapper.Simulator
import Testing
@testable import DashboardCore

@Suite struct SimulatorToolsTests {
    private let fake = FakeSimulator()
    private var tools: SimulatorTools { SimulatorTools(fake) }

    private func simulator(
        _ state: Simulator.Device.State = .booted, type: String? = "iPhone-17", isAvailable: Bool = true, lastStarted: Date? = nil
    ) -> Simulator.Device {
        Simulator.Device(
            id: UUID(uuidString: Device.iPhone17.id.name)!, name: "iPhone 17", state: state,
            runtime: .init(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-27-2", name: "iOS 27.2"),
            deviceType: type.map { "com.apple.CoreSimulator.SimDeviceType.\($0)" }, isAvailable: isAvailable, dataFolder: URL(filePath: "/data"),
            lastStarted: lastStarted
        )
    }

    @Test func aSimulatorIsADeviceOfTug() async throws {
        fake.simulators = [simulator(.shutdown)]
        #expect(try await tools.devices() == [.iPhone17])
    }

    @Test func aSimulatorHasTheStateOfSimctl() async throws {
        fake.simulators = [.shutdown, .booting, .booted, .shuttingDown, .other("Creating")].map { simulator($0) }
        #expect(try await tools.devices().map(\.power) == [.off, .starting, .on, .stopping, .off])
    }

    @Test func aSimulatorHasTheTimeOfItsLastStart() async throws {
        let time = at("2026-12-26T10:36:11Z")
        fake.simulators = [simulator(lastStarted: time), simulator(.shutdown)]
        #expect(try await tools.devices().map(\.startedAt) == [time, nil])
    }

    /// Its system was removed from Xcode, so it can't start.
    @Test func oneWithoutItsSystemIsLeftOut() async throws {
        fake.simulators = [simulator(isAvailable: false), simulator()]
        #expect(try await tools.devices().count == 1)
    }

    @Test func onlyADuoHasTwoScreens() async throws {
        fake.simulators = ["iPhone-Duo", "iPhone-17-Pro", "iPad-mini-A17-Pro", "Apple-TV-4K", nil].map { simulator(type: $0) }
        let devices = try await tools.devices()
        #expect(devices.map(\.hasTwoScreens) == [true, false, false, false, false])
        #expect(devices.map(\.kind) == [.phone, .phone, .tablet, .other, .other])
    }

    @Test func aCallGoesToTheSimulator() async throws {
        let id = Device.iPhone17.id
        try await tools.start(id)
        try await tools.waitForHomeScreen(id)
        try await tools.stop(id)
        #expect(fake.calls == ["boot \(id.name)", "home screen \(id.name)", "shutdown \(id.name)"])
    }

    @Test func aScreenshotLeavesNoFileBehind() async throws {
        let png = try await tools.screenshot(of: Device.iPhoneDuo.id, .inner)
        let file = try #require(fake.screenshotFile)
        #expect(png == fake.png && fake.calls == ["screenshot inner png"] && !FileManager.default.fileExists(atPath: file.path))

        fake.failures = ["screenshot": .timedOut]
        await #expect(throws: DeviceError.failed("simctl took too long")) { try await tools.screenshot(of: Device.iPhoneDuo.id, .outer) }
        #expect(fake.screenshotFile != file && !FileManager.default.fileExists(atPath: fake.screenshotFile!.path))
    }

    /// Not every browser plays HEVC, which is what `simctl` takes by itself.
    @Test func aVideoIsInH264() async throws {
        let file = try temporaryFolder().appending(path: "video.mov")
        let recording = try await tools.startRecording(of: Device.iPhoneDuo.id, .inner, to: file)
        try await recording.stop()
        #expect(fake.calls == ["record inner h264", "stop recording"] && FileManager.default.fileExists(atPath: file.path))
        #expect(!recording.staysOnDevice)
    }

    /// `simctl` completes the movie when the simulator goes off, but calls it an error. The store looks whether it plays.
    @Test func theVideoOfASimulatorThatWentOffStays() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "video.mov")
        fake.failures = ["stop recording": .notBooted]
        let recording = try await tools.startRecording(of: Device.iPhone17.id, .outer, to: file)
        await #expect(throws: DeviceError.failed("The simulator is not booted")) { try await recording.stop() }
        #expect(try Data(contentsOf: file) == fake.movie)
    }

    @Test func errorsKeepTheirWords() async {
        var errors: [DeviceError?] = []
        for error in [Simulator.Error.xcodeMissing, .cancelled, .timedOut] {
            fake.failures = ["devices": error]
            errors.append(await #expect(throws: DeviceError.self) { try await tools.devices() })
        }
        #expect(errors == [.notInstalled, .cancelled, .failed("simctl took too long")])
    }
}

@Suite struct AndroidToolsTests {
    private let fake = FakeAndroid()
    private let id = Device.mediumPhone.id
    private let notRunning = DeviceError.failed("This emulator isn’t running")
    private var file: URL { get throws { try temporaryFolder().appending(path: "video.mp4") } }

    /// `patience` is short, because some tests wait for its end.
    private func makeTools(pause: Duration = .milliseconds(1)) -> AndroidTools {
        AndroidTools(devices: fake, emulators: fake, screen: fake, isInstalled: { true }, patience: .milliseconds(1), pause: pause)
    }

    private func avd(_ name: String, _ emulator: Android.Device? = nil, called displayName: String? = nil, api: Int? = 36) -> Android.VirtualDevice {
        Android.VirtualDevice(name: name, displayName: displayName, apiLevel: api, hasGooglePlay: true, emulator: emulator)
    }

    @Test func nameAndSystem() async throws {
        fake.avds = [
            avd("Pixel_9", api: nil), avd("Old_Phone", called: "Old Phone", api: 33), avd("Pixel_8", called: "Pixel 8", api: 34),
            avd("Medium_Phone", called: "Medium Phone"),
        ]
        let devices = try await makeTools().devices()
        #expect(devices.map(\.name) == ["Pixel_9", "Old Phone", "Pixel 8", "Medium Phone"])
        #expect(devices.map(\.system) == ["Android", "API 33", "API 34", "API 36"])
        #expect(devices.map(\.longestVideo) == [nil, .seconds(180), nil, nil])
        #expect(devices.last == .mediumPhone && fake.calls == ["list"])
    }

    /// `adb` can use an emulator some seconds before Android has started.
    @Test func androidHasToFinishStarting() async throws {
        let tools = makeTools()
        var powers: [Device.Power] = []
        fake.hasBooted = false
        for (reading, state) in [Android.Device.State.offline, .online, .online, .online, .online].enumerated() {
            if reading == 3 { fake.hasBooted = true }
            fake.avds = [avd("Medium_Phone", emulator(5554, "Medium_Phone", state))]
            powers += try await tools.devices().map(\.power)
        }
        #expect(powers == [.starting, .starting, .starting, .on, .on] && fake.count("waitUntilBooted") == 3)
    }

    /// While an emulator starts, stops or is busy, the package can't ask for its name, and has its AVD as off.
    @Test func anEmulatorWithoutANameStillRuns() async throws {
        let tools = makeTools()
        fake.avds = [avd("Medium_Phone", emulator(5554, "Medium_Phone"))]
        var powers = try await tools.devices().map(\.power)
        #expect(fake.count("adb devices") == 0)

        fake.avds = [avd("Medium_Phone")]
        for name in [nil, "Medium_Phone", "Old_Phone", nil] {
            fake.serials = [emulator(5554, name, .offline)]
            powers += try await tools.devices().map(\.power)
        }
        #expect(powers == [.on, .on, .on, .off, .off])
    }

    @Test func oneThatAdbNoLongerListsIsOff() async throws {
        let tools = makeTools()
        fake.avds = [avd("Medium_Phone", emulator(5554, "Medium_Phone"))]
        _ = try await tools.devices()
        fake.avds = [avd("Medium_Phone")]
        fake.serials = [emulator(5556, nil)]
        #expect(try await tools.devices().map(\.power) == [.off])
        // And from then on, it takes no second question.
        _ = try await tools.devices()
        #expect(fake.count("adb devices") == 1)
    }

    @Test func whatWasStartedByTugHasBooted() async throws {
        let tools = makeTools()
        try await tools.start(id)
        fake.avds = [avd("Medium_Phone", emulator(5554, "Medium_Phone"))]
        #expect(try await tools.devices().map(\.power) == [.on] && fake.count("waitUntilBooted") == 0)
    }

    @Test func aCallGoesToTheEmulatorOfTheAVD() async throws {
        let tools = makeTools()
        fake.avds = [avd("Medium_Phone", emulator(5554, "Medium_Phone")), avd("Old_Phone", emulator(5556, "Old_Phone"))]
        _ = try await tools.devices()
        #expect(try await tools.screenshot(of: Device.oldPhone.id, .outer) == fake.png)
        try await tools.startRecording(of: Device.oldPhone.id, .outer, to: file).stop()
        try await tools.stop(Device.oldPhone.id)
        let calls = fake.calls.filter { $0 != "adb devices" }
        #expect(calls.suffix(4) == ["screenshot emulator-5556", "record emulator-5556", "stop recording", "shut down emulator-5556"])
    }

    /// An emulator takes the first free port. So one that starts after another was closed has the port of that one.
    @Test func noCallReachesTheNextEmulatorAtAPort() async throws {
        let (tools, file) = (makeTools(), try file)
        try await tools.start(id)
        // In the first seconds of a start, `adb` doesn't list an emulator yet, but the port is taken.
        for listed in [[], [emulator(5554, "Old_Phone", .offline)], [emulator(5554, "Old_Phone")]] {
            fake.serials = listed
            await #expect(throws: notRunning) { try await tools.screenshot(of: id, .outer) }
            await #expect(throws: notRunning) { try await tools.startRecording(of: id, .outer, to: file) }
            await #expect(throws: notRunning) { try await tools.stop(id) }
        }
        #expect(Set(fake.calls) == ["start Medium_Phone", "adb devices"])
    }

    /// It is in the list too: it may only be busy.
    @Test func anEmulatorWithoutANameTakesCalls() async throws {
        let tools = makeTools()
        try await tools.start(id)
        fake.serials = [emulator(5554, nil)]
        #expect(try await tools.screenshot(of: id, .outer) == fake.png)
        try await tools.stop(id)
        #expect(fake.count("shut down emulator-5554") == 1)
    }

    @Test func oneThatIsOffHasNoScreen() async throws {
        let tools = makeTools()
        await #expect(throws: notRunning) { try await tools.screenshot(of: id, .outer) }
        try await tools.start(id)
        try await tools.stop(id)
        await #expect(throws: notRunning) { try await tools.stop(id) }
    }

    /// Until it is copied, the video is on the emulator.
    @Test func aVideoIsCopiedAtTheThirdTry() async throws {
        let tools = makeTools(pause: .milliseconds(50))
        try await tools.start(id)
        let recording = try await tools.startRecording(of: id, .outer, to: file)
        #expect(recording.staysOnDevice)

        // Gone for a moment, as when the server of `adb` starts again. Three tries at once would be over before it is back.
        fake.failures = ["stop recording": .notFound]
        fake.beforeAnswer = { [fake] _ in if fake.count("stop recording") == 3 { fake.failures = [:] } }
        let time = try await ContinuousClock().measure { try await recording.stop() }
        #expect(fake.count("stop recording") == 3 && time >= .milliseconds(100))

        fake.beforeAnswer = { _ in }
        fake.failures = ["stop recording": .timedOut]
        await #expect(throws: DeviceError.failed("The device took too long to answer")) { try await recording.stop() }
        #expect(fake.count("stop recording") == 6)
    }

    @Test func withoutAnEmulatorTheToolsAreMissing() async {
        var errors: [DeviceError?] = []
        for error in [Android.Error.adbMissing, .emulatorMissing, .cancelled] {
            fake.failures = ["list": error]
            errors.append(await #expect(throws: DeviceError.self) { try await makeTools().devices() })
        }
        #expect(errors == [.notInstalled, .notInstalled, .cancelled])
    }
}
