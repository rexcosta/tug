import DashboardCore
import SwiftUI

/// The right side: what the selected device does, and what the person can do with it.
struct DeviceView: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(device.name)
                        .font(.title2.bold())
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        DeviceStateLabel(device: device)
                        if state == .starting || state == .stopping { ProgressView().controlSize(.small) }
                    }
                }
                HStack { DeviceButtons(device: device, emulators: emulators) }
                if case .text(let words) = emulators.message(of: device.id) {
                    Label(words, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }

    private var state: EmulatorStore.State { emulators.state(of: device.id) }
}

/// What can be done with a device now. The store is passed in, because a menu has no environment.
struct DeviceButtons: View {
    let device: Device
    let emulators: EmulatorStore

    var body: some View {
        switch emulators.state(of: device.id) {
        case .off: Button("Start") { Task { await emulators.start(device.id) } }
        case .running: Button("Stop") { Task { await emulators.stop(device.id) } }
        case .starting, .stopping: EmptyView()
        }
    }
}

/// "Running · iOS 27.2", with a dot in the color of the state.
struct DeviceStateLabel: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device

    var body: some View {
        let state = emulators.state(of: device.id)

        HStack(spacing: 5) {
            Circle()
                .frame(width: 8, height: 8)
                .rowColor(state.color)
                .accessibilityHidden(true)
            Text("\(state.title) · \(device.system)").foregroundStyle(.secondary)
        }
    }
}

extension EmulatorStore.State {
    fileprivate var title: String {
        switch self {
        case .off: "Off"
        case .starting: "Starting…"
        case .running: "Running"
        case .stopping: "Stopping…"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .off: .gray
        case .starting, .stopping: .orange
        case .running: .green
        }
    }
}

extension Device {
    var symbol: String {
        switch (id.platform, kind) {
        case (.android, _): "smartphone"
        case (.iOS, .phone): "iphone"
        case (.iOS, .tablet): "ipad"
        case (.iOS, .other): "display"
        }
    }
}
