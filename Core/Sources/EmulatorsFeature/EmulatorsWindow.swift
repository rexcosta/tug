import AppKit
import Shared
import SwiftUI

/// The Android emulators and iOS simulators of this Mac. It needs no GitHub, so it works while the dashboard shows the setup steps.
public struct EmulatorsWindow: View {
    public static let id = "emulators"

    let emulators: EmulatorStore
    let notes: any NoteTaking

    public init(emulators: EmulatorStore, notes: any NoteTaking) {
        self.emulators = emulators
        self.notes = notes
    }

    public var body: some View {
        Group {
            if emulators.needsSetup {
                EmulatorSetupView()
            } else {
                NavigationSplitView {
                    DeviceList()
                        .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
                } detail: {
                    EmulatorDetail(notes: notes)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Emulators")
        .navigationSubtitle(subtitle)
        // Tells ⌘R and the Emulators menu that this window is in front.
        .focusedSceneValue(emulators)
        .background { WindowWatcher(onVisibility: { emulators.isVisible = $0 }, onFront: { emulators.cameToFront() }) }
        .onAppear { emulators.opened() }
        .onDisappear { emulators.closed() }
        .alert("Can’t Move to the Trash", isPresented: Binding(get: { emulators.trashProblem != nil }, set: { if !$0 { emulators.trashProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(emulators.trashProblem ?? "")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { emulators.refresh() } label: {
                    if emulators.isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(emulators.isReading || emulators.needsSetup)
                .help("Refresh (⌘R). While you can see this window, Tug also looks every 5 seconds.")
            }
        }
        .environment(emulators)
    }

    private var subtitle: String {
        guard emulators.hasRead, !emulators.needsSetup else { return "" }
        return emulators.runningCount == 0 ? "Nothing runs" : "\(emulators.runningCount) running"
    }
}

/// Tells when the window around it can be seen, and when it comes to the front. A window that is minimised, covered or on another Space
/// can't be seen.
private struct WindowWatcher: NSViewRepresentable {
    let onVisibility: (Bool) -> Void
    let onFront: () -> Void

    func makeNSView(context: Context) -> WatchingView { WatchingView() }

    func updateNSView(_ view: WatchingView, context: Context) {
        view.onVisibility = onVisibility
        view.onFront = onFront
    }

    final class WatchingView: NSView {
        var onVisibility: (Bool) -> Void = { _ in }
        var onFront: () -> Void = {}

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            center.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            center.addObserver(self, selector: #selector(cameToFront), name: NSWindow.didBecomeKeyNotification, object: window)
            // It may open behind other windows, or minimised, and then nothing changes.
            Task {
                try? await Task.sleep(for: .seconds(1))
                visibilityChanged()
            }
        }

        @objc private func visibilityChanged() { onVisibility(window?.occlusionState.contains(.visible) == true) }
        @objc private func cameToFront() { onFront() }
    }
}

/// Shows a simulator in Device Hub, which has the windows of all of them. Apple doesn't document this link, but Expo and React Native
/// use it too. Before Xcode 27, Simulator had the windows.
@MainActor func openSimulator(_ udid: String) {
    let workspace = NSWorkspace.shared
    let configuration = NSWorkspace.OpenConfiguration()
    if let deviceHub = workspace.urlForApplication(withBundleIdentifier: "com.apple.dt.Devices"), let link = URL(string: "devices://device/open?id=\(udid)") {
        workspace.open([link], withApplicationAt: deviceHub, configuration: configuration)
    } else if let simulator = workspace.urlForApplication(withBundleIdentifier: "com.apple.iphonesimulator") {
        configuration.arguments = ["-CurrentDeviceUDID", udid]
        workspace.openApplication(at: simulator, configuration: configuration)
    }
}

// MARK: - The list

private struct DeviceList: View {
    @Environment(EmulatorStore.self) private var emulators

    var body: some View {
        @Bindable var emulators = emulators
        let (running, groups) = (emulators.running, emulators.groups)

        List(selection: selection) {
            // Also when it can't be read: the right side says why.
            if emulators.captures != nil || emulators.capturesProblem != nil {
                CapturesRow(count: emulators.captures?.count).tag(EmulatorStore.Selection.captures)
            }
            if !running.isEmpty {
                Section("Running") { rows(running) }
            }
            ForEach(groups) { group in
                Section { rows(group.devices) } header: { SectionTitle(group.title, detail: group.devices.count.formatted()) }
            }
            if emulators.hasRead {
                if running.isEmpty, groups.isEmpty, !emulators.search.isEmpty { ListNote("No device matches “\(emulators.search)”") }
                ForEach(emulators.gaps, id: \.self) { GapNote(gap: $0) }
            }
        }
        .searchable(text: $emulators.search, placement: .sidebar, prompt: "Search devices")
        .overlay { if !emulators.hasRead { ProgressView() } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let problem = emulators.problem { RefreshErrorBar(message: problem, lastGood: emulators.readAt) }
        }
    }

    private func rows(_ devices: [Device]) -> some View {
        ForEach(devices) { DeviceRow(device: $0).tag(EmulatorStore.Selection.device($0.id)) }
    }

    /// A device that moves to another section, or that a search hides, stays on the right side. So the list can't select nothing.
    private var selection: Binding<EmulatorStore.Selection?> {
        Binding(get: { emulators.selection }, set: { if let row = $0 { emulators.selection = row } })
    }
}

private struct CapturesRow: View {
    let count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle")
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text("All Captures")
            Spacer(minLength: 0)
            if let count { Text(count, format: .number).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct DeviceRow: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: device.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                if emulators.state(of: device.id) != .off { DeviceStateLabel(device: device).font(.callout) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if emulators.message(of: device.id) != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .rowColor(.red)
                    .accessibilityLabel("Something went wrong")
            }
        }
        .padding(.vertical, 2)
        .help(device.name)
        .accessibilityElement(children: .combine)
        .contextMenu { DeviceButtons(device: device, emulators: emulators) }
    }
}

/// Why there are no devices of a platform, and what to do about it.
private struct GapNote: View {
    let gap: EmulatorStore.Gap

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch gap {
            case .notInstalled(.android):
                ListNote("The Android Emulator isn’t on this Mac. It comes with Android Studio.")
                ToolLink(platform: .android)
            case .notInstalled(.iOS):
                ListNote("Xcode isn’t on this Mac.")
                ToolLink(platform: .iOS)
            case .empty(.android): ListNote("No Android emulator yet. Android Studio’s Device Manager makes one.")
            case .empty(.iOS): ListNote("No simulator yet. Xcode has them in Settings > Components.")
            }
        }
        .selectionDisabled()
    }
}

// MARK: - The right side

private struct EmulatorDetail: View {
    @Environment(EmulatorStore.self) private var emulators
    let notes: any NoteTaking

    var body: some View {
        if emulators.selection == .captures {
            CapturesView(title: "All Captures", captures: emulators.captures ?? [], showsDevices: true, notes: notes)
                .padding(20)
        } else if let device = emulators.selectedDevice {
            DeviceView(device: device, notes: notes)
                // Another device starts at its own place.
                .id(device.id)
        } else if emulators.hasRead {
            ContentUnavailableView("Select a Device", systemImage: "smartphone")
        } else {
            // The list beside it shows that Tug reads.
            Color.clear
        }
    }
}

// MARK: - The main window

/// Emulators in the toolbar of the main window. It is red while a device records: that goes on when the Emulators window is closed.
public struct EmulatorsButton: View {
    let emulators: EmulatorStore
    @Environment(\.openWindow) private var openWindow

    public init(emulators: EmulatorStore) { self.emulators = emulators }

    public var body: some View {
        let isRecording = emulators.isRecording

        Button { openWindow(id: EmulatorsWindow.id) } label: {
            let label = Label("Emulators", systemImage: "smartphone")
            if isRecording { label.foregroundStyle(.red) } else { label }
        }
        .help(isRecording ? "Emulators (⇧⌘E). A device is being recorded." : "Emulators (⇧⌘E)")
        .accessibilityLabel(isRecording ? "Emulators, recording" : "Emulators")
    }
}
