import Shared
import SwiftUI

/// "What still runs, and can I start the one I need?" The devices that run, and then those that are off.
public struct DevicesWidget: DashboardWidget {
    let emulators: EmulatorStore

    public init(emulators: EmulatorStore) { self.emulators = emulators }

    public var id: String { "emulators.devices" }
    public var title: String { "Devices" }
    public var symbol: String { "smartphone" }
    public var windowID: String? { EmulatorsWindow.id }

    public var state: WidgetState {
        if emulators.needsSetup { return .needsTool("Android Studio or Xcode") }
        if !emulators.byUse.isEmpty { return .ready }
        // Each platform is missing, or has answered that it has none.
        let isAnswered = emulators.gaps.count == Device.Platform.allCases.count
        return isAnswered ? .empty("There are no devices yet. Make one in Android Studio or Xcode.") : .loading
    }

    /// The tools give words without a period.
    public var problem: String? { emulators.problem.map { $0.hasSuffix(".") ? $0 : "\($0)." } }
    public var readAt: Date? { emulators.readAt }

    public var content: some View { DeviceRows().environment(emulators) }

    public var refreshInterval: Duration? { .seconds(60) }
    public func refresh() async { await emulators.readDevices() }
}

private struct DeviceRows: View {
    @Environment(EmulatorStore.self) private var emulators

    var body: some View { WidgetRows(emulators.byUse) { WidgetDeviceRow(device: $0) } }
}

private struct WidgetDeviceRow: View {
    @Environment(EmulatorStore.self) private var emulators
    @Environment(\.widgetWindow) private var window
    let device: Device

    var body: some View {
        // Next to each other: a button inside of the row would get no clicks.
        HStack(spacing: 14) {
            WidgetRow {
                emulators.show(device.id)
                window?.open()
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.name).help(device.name)
                        DeviceStateLabel(device: device).font(.callout)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if let message = emulators.message(of: device.id) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .help(message.words)
                            .accessibilityLabel(message.words)
                    }
                }
            }
            PowerButton(device: device)
        }
    }
}

/// Start or Stop. While the device can do nothing else, a spinner is in its place.
private struct PowerButton: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device

    var body: some View {
        let (isBusy, isOff) = (emulators.isBusy(device.id), emulators.state(of: device.id) == .off)

        Button(isOff ? "Start" : "Stop") { Task { if isOff { await emulators.start(device.id) } else { await emulators.stop(device.id) } } }
            .accessibilityLabel("\(isOff ? "Start" : "Stop") \(device.name)")
            .disabled(isBusy)
            .opacity(isBusy ? 0 : 1)
            .overlay { if isBusy { ProgressView() } }
            .controlSize(.small)
    }
}
