import DashboardCore
import SwiftUI

/// Shown instead of the list while this Mac has neither the Android Emulator nor Xcode.
struct EmulatorSetupView: View {
    @Environment(EmulatorStore.self) private var emulators

    var body: some View {
        VStack(spacing: 20) {
            StepHeader(
                symbol: "smartphone", title: "Install an emulator",
                text: "Tug runs the emulators of Android Studio and the simulators of Xcode. Neither is on this Mac yet, and one of them is enough."
            )
            HStack(spacing: 20) {
                ToolLink(platform: .android)
                ToolLink(platform: .iOS)
            }
            Button { emulators.refresh() } label: {
                if emulators.isReading {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Check Again")
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(emulators.isReading)
        }
        .frame(maxWidth: 420)
        .padding(40)
    }
}

/// Where to get what a platform needs.
struct ToolLink: View {
    let platform: Device.Platform

    var body: some View {
        switch platform {
        case .android: Link("Get Android Studio", destination: URL(string: "https://developer.android.com/studio")!)
        case .iOS: Link("Get Xcode", destination: URL(string: "https://apps.apple.com/app/xcode/id497799835")!)
        }
    }
}
