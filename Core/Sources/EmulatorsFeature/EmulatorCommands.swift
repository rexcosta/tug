import SwiftUI

/// The Emulators menu of the menu bar.
public struct EmulatorCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some Commands {
        CommandMenu("Emulators") {
            Button("Show Emulators") { openWindow(id: EmulatorsWindow.id) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Divider()
            SelectedDeviceItems()
        }
    }
}

/// For the device that is selected. They name it, because a menu can hide the window.
private struct SelectedDeviceItems: View {
    /// Only while the Emulators window is in front.
    @FocusedValue(EmulatorStore.self) private var emulators

    var body: some View {
        let device = emulators?.selectedDevice
        let state = device.flatMap { emulators?.state(of: $0.id) }
        let isOn = state == .running || state == .stopping
        let video = device.flatMap { emulators?.video(of: $0.id) }
        let isRecording = if case .running = video { true } else { false }

        Button("Take Screenshot") {
            guard let emulators, let device else { return }
            Task { await emulators.takeScreenshot(device.id) }
        }
        .keyboardShortcut("s")
        .disabled(state != .running || device.map { emulators?.isTakingScreenshot($0.id) == true } ?? true)
        Button(isRecording ? "Stop Recording" : "Start Recording") {
            guard let emulators, let device else { return }
            Task { if isRecording { await emulators.stopRecording(device.id) } else { await emulators.startRecording(device.id) } }
        }
        .keyboardShortcut("s", modifiers: [.command, .shift])
        .disabled(state != .running || !(video == nil || isRecording))
        Divider()
        Button("\(isOn ? "Stop" : "Start") \(device?.name ?? "Device")") {
            guard let emulators, let device else { return }
            Task { if isOn { await emulators.stop(device.id) } else { await emulators.start(device.id) } }
        }
        .disabled(state != .off && state != .running || video == .saving)
        Divider()
        Button("Show Captures in Finder") { if let emulators { NSWorkspace.shared.open(emulators.folder) } }
            .disabled(emulators?.captures == nil)
    }
}
