import Shared
import SwiftUI

/// The right side: what the selected device shows and does, what the person can do with it, and what they captured of it.
struct DeviceView: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device
    let notes: any NoteTaking

    var body: some View {
        GeometryReader { area in
            HStack(alignment: .top, spacing: 24) {
                // The captures need some room, too.
                DeviceScreen(device: device, space: CGSize(width: min(360, area.size.width * 0.45), height: area.size.height - 40))
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(device.name)
                            .font(.title2.bold())
                            .textSelection(.enabled)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 8) {
                            DeviceStateLabel(device: device)
                            if emulators.isBusy(device.id) { ProgressView().controlSize(.small) }
                        }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack { DeviceButtons(device: device, emulators: emulators) }
                        VStack(alignment: .leading) { DeviceButtons(device: device, emulators: emulators) }
                    }
                    // The captures may say the same already.
                    if let message = emulators.message(of: device.id), message != emulators.capturesProblem {
                        let view = MessageView(message: message, device: device.id)
                        // An emulator can say a lot. The captures keep half of the room.
                        ViewThatFits(in: .vertical) {
                            view
                            ScrollView { view.frame(maxWidth: .infinity, alignment: .leading) }
                        }
                    }
                    CapturesView(
                        title: "Its Captures", captures: emulators.captures?.filter { $0.isOf(device) } ?? [], showsDevices: false, notes: notes
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
        }
        .task(id: emulators.pictureTrigger) { await emulators.takePicture() }
    }
}

/// What the device showed when Tug took the picture. Under it is the time, because it isn't live.
private struct DeviceScreen: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device
    let space: CGSize
    /// Made once for each picture: the window draws itself again much more often.
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 8) {
            if device.hasTwoScreens {
                Picker("Screen", selection: Binding(get: { emulators.screen(of: device.id) }, set: { emulators.show($0, of: device.id) })) {
                    Text("Outer Screen").tag(Device.Screen.outer)
                    Text("Inner Screen").tag(Device.Screen.inner)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            content
                .frame(width: size.width, height: size.height)
                .background(.black)
                .clipShape(.rect(cornerRadius: size.width * 0.09))
                .padding(5)
                .background(.black, in: .rect(cornerRadius: size.width * 0.09 + 5))
                .overlay { RoundedRectangle(cornerRadius: size.width * 0.09 + 5).strokeBorder(.gray.opacity(0.4)) }
            Text(emulators.picture.map { "At \(time($0.takenAt))" } ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .onChange(of: emulators.picture, initial: true) { image = emulators.picture.flatMap { NSImage(data: $0.png) } }
    }

    @ViewBuilder private var content: some View {
        if emulators.state(of: device.id) == .off {
            Text("Off").foregroundStyle(.gray)
        } else {
            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityLabel("The screen of \(device.name)")
                }
                if let problem = emulators.pictureProblem {
                    // The one from before is under it.
                    Color.black.opacity(0.7)
                    VStack(spacing: 8) {
                        Text("Can’t take a picture").fontWeight(.semibold)
                        Text(problem).font(.callout).multilineTextAlignment(.center)
                        Button("Try Again") { emulators.takePictureAgain() }
                    }
                    .foregroundStyle(.white)
                    .padding(8)
                } else if isWaiting {
                    ProgressView()
                        .controlSize(.small)
                        .padding(8)
                        .background(.regularMaterial, in: .circle)
                }
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private var isWaiting: Bool { emulators.isTakingPicture || emulators.state(of: device.id) == .starting }

    /// As large as it fits, in the shape of the picture. Without one, in that of the device.
    private var size: CGSize {
        let shape = image.map { $0.size.width / $0.size.height } ?? (device.kind == .phone ? 0.46 : device.kind == .tablet ? 0.7 : 1)
        let height = space.height - 26 - (device.hasTwoScreens ? 32 : 0)
        let width = max(60, min(space.width, height * shape) - 10)
        return CGSize(width: width, height: width / shape)
    }

    /// The window can stay open for days.
    private func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? clockTime(date) : date.formatted(date: .abbreviated, time: .shortened)
    }
}

/// What can be done with a device now. The store is passed in, because a menu has no environment.
struct DeviceButtons: View {
    let device: Device
    let emulators: EmulatorStore

    var body: some View {
        switch emulators.state(of: device.id) {
        case .off:
            Button { Task { await emulators.start(device.id) } } label: { Label("Start", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent)
        case .running:
            let isTaking = emulators.isTakingScreenshot(device.id)
            Button { Task { await emulators.takeScreenshot(device.id) } } label: { BusyLabel("Screenshot", systemImage: "camera.fill", isBusy: isTaking) }
                .buttonStyle(.borderedProminent)
                .disabled(isTaking)
            switch emulators.video(of: device.id) {
            case nil, .starting:
                let isStarting = emulators.video(of: device.id) == .starting
                Button { Task { await emulators.startRecording(device.id) } } label: { BusyLabel("Record", systemImage: "record.circle", isBusy: isStarting) }
                    .disabled(isStarting)
                stop
            case .running:
                Button { Task { await emulators.stopRecording(device.id) } } label: { Label("Stop Recording", systemImage: "stop.circle.fill") }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                stop
            case .saving:
                EmptyView()
            }
        case .starting, .stopping:
            EmptyView()
        }
    }

    private var stop: some View {
        Button { Task { await emulators.stop(device.id) } } label: { Label("Stop", systemImage: "power") }
    }
}

/// Of a button whose work can take some seconds. It keeps its width.
private struct BusyLabel: View {
    let title: String
    let systemImage: String
    let isBusy: Bool

    init(_ title: String, systemImage: String, isBusy: Bool) {
        self.title = title
        self.systemImage = systemImage
        self.isBusy = isBusy
    }

    var body: some View {
        Label { Text(title) } icon: {
            Image(systemName: systemImage)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView().controlSize(.mini) } }
        }
    }
}

/// "Running · iOS 27.2" or "Recording 0:42 · iOS 27.2", with a dot in the color of the state.
struct DeviceStateLabel: View {
    @Environment(EmulatorStore.self) private var emulators
    let device: Device

    var body: some View {
        let state = emulators.state(of: device.id)

        HStack(spacing: 5) {
            switch emulators.video(of: device.id) {
            case nil, .starting:
                dot(state.color)
                Text("\(state.title) · \(device.system)")
            case .running(let start):
                dot(.red)
                // It counts by itself.
                Text("Recording \(timerInterval: start...Date.distantFuture, countsDown: false) · \(device.system)").monospacedDigit()
            case .saving:
                dot(.orange)
                Text("Saving… · \(device.system)")
            }
        }
        .foregroundStyle(.secondary)
    }

    private func dot(_ color: Color) -> some View {
        Circle()
            .frame(width: 8, height: 8)
            .rowColor(color)
            .accessibilityHidden(true)
    }
}

/// What went wrong, and what to do about it.
struct MessageView: View {
    @Environment(EmulatorStore.self) private var emulators
    let message: EmulatorStore.Message
    /// Whose message it is. Nil for one about the captures.
    var device: Device.ID?

    var body: some View {
        switch message {
        case .text:
            warning
        case .noAccess:
            VStack(alignment: .leading, spacing: 8) {
                warning
                Link(destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) { Text("Open System Settings") }
                    .buttonStyle(.bordered)
            }
        case .videoElsewhere(let file, _):
            VStack(alignment: .leading, spacing: 8) {
                warning
                let buttons = HStack {
                    saveAgain
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
                // Below each other, the second one would be out of sight in a small window.
                ViewThatFits(in: .horizontal) { buttons; buttons.controlSize(.small) }
            }
        case .videoOnEmulator:
            VStack(alignment: .leading, spacing: 8) {
                warning
                saveAgain
            }
        }
    }

    private var saveAgain: some View {
        Button("Try Again") { if let device { Task { await emulators.saveAgain(device) } } }
            // One at a time: the device records again.
            .disabled(device.map { emulators.video(of: $0) != nil } ?? true)
    }

    private var warning: some View {
        Label(message.words, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension EmulatorStore.Message {
    var words: String {
        switch self {
        case .text(let words): words
        case .noAccess: "Tug can’t save in your Documents folder. You can allow it in System Settings > Privacy & Security > Files and Folders."
        case .videoElsewhere(_, let reason): "Tug couldn’t move the video to Documents/Tug: \(reason) It’s still in a temporary folder."
        case .videoOnEmulator(let reason):
            "The video is still on the emulator. It’s lost when that stops, or when you quit Tug. Tug couldn’t copy it: \(reason)"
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
