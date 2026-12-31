import AppKit
import Shared
import SwiftUI

/// What uses this Mac. It needs no tool and no GitHub.
public struct ComputerWindow: View {
    public static let id = "computer"

    let computer: ComputerStore

    public init(computer: ComputerStore) { self.computer = computer }

    public var body: some View {
        NavigationSplitView {
            ComputerList()
                .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 420)
        } detail: {
            ComputerDetail()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Computer")
        .navigationSubtitle(subtitle)
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(computer)
        .background { WindowWatcher(onVisibility: { computer.isVisible = $0 }, onFront: { computer.cameToFront() }) }
        .onAppear { computer.opened() }
        .onDisappear { computer.closed() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { computer.refresh() } label: {
                    if computer.isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(computer.isReading)
                .help("Refresh (⌘R). While you can see this window, Tug also reads every 2 seconds.")
            }
        }
        .environment(computer)
    }

    /// "MacBook Pro · M3 Max", or the chip alone, or nothing until macOS has said.
    private var subtitle: String {
        [computer.mac?.model, computer.mac?.chip].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - The numbers of the Mac, as the window writes them

extension ComputerStore {
    fileprivate var memoryLevel: Meter.Level {
        switch numbers?.pressure {
        case .warning: .warning
        case .critical: .critical
        case .normal, nil: .normal
        }
    }

    /// Red when less than a tenth is free, as in the Disk Space widget of the dashboard: the same disk has the same color in both.
    var diskLevel: Meter.Level { disk.map { $0.free * 10 < $0.total } == true ? .critical : .normal }
    fileprivate var memoryShare: Double { numbers.map { Double($0.memoryInUse) / Double(max($0.memory, 1)) } ?? 0 }
    fileprivate var diskShare: Double { disk.map { 1 - Double($0.free) / Double(max($0.total, 1)) } ?? 0 }
    /// "41%", without a decimal: it is the large number.
    fileprivate var busy: String? { numbers?.processor.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" } }
}

/// "36" for a Mac with 36 GB: the memory of a Mac is a whole number.
private func wholeGigabytes(_ bytes: UInt64) -> String {
    (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(0)))
}

// MARK: - The list

private struct ComputerList: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        @Bindable var computer = computer

        VStack(spacing: 0) {
            ThisMacButton()
            Divider()
            HStack(spacing: 8) {
                Text("Sort by").foregroundStyle(.secondary)
                Picker("Sort by", selection: $computer.order) {
                    Text("Memory").tag(ComputerStore.Order.memory)
                    Text("Processor").tag(ComputerStore.Order.processor)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            List(selection: selection) {
                // Other programs says nothing while it has no program.
                ForEach(computer.rows.filter { $0.id != .others || $0.count > 0 }) { row in
                    ComputerRow(row: row).tag(row.id)
                }
            }
        }
        .overlay { if computer.numbers == nil, computer.problem == nil { ProgressView() } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let problem = computer.problem { RefreshErrorBar(message: problem, lastGood: computer.readAt) }
        }
    }

    /// No row is selected while the right side shows the Mac.
    private var selection: Binding<Row.Kind?> {
        Binding(get: { if case .row(let kind) = computer.selection { kind } else { nil } }, set: { if let kind = $0 { computer.selection = .row(kind) } })
    }
}

/// The first row: the Mac itself, with its three numbers. It is selected when the window opens.
private struct ThisMacButton: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        let isSelected = computer.selection == .mac

        Button { computer.selection = .mac } label: {
            VStack(alignment: .leading, spacing: 7) {
                Label { Text("This Mac").fontWeight(.semibold) } icon: { Image(systemName: "desktopcomputer").accessibilityHidden(true) }
                line("Processor", share: (computer.numbers?.processor ?? 0) / 100, level: .normal, computer.busy.map { "\($0) busy" })
                line("Memory", share: computer.memoryShare, level: computer.memoryLevel, computer.numbers.map { "\(memoryText($0.memoryFree)) free" })
                line("Disk", share: computer.diskShare, level: computer.diskLevel, computer.disk.map { "\(fileSize($0.free)) free" })
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? AnyShapeStyle(.selection.opacity(0.35)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A number that isn't there yet is a dash.
    private func line(_ label: String, share: Double, level: Meter.Level, _ text: String?) -> some View {
        HStack(spacing: 9) {
            Text(label).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            Meter(share: share, level: level, height: 4)
            Text(text ?? "–").monospacedDigit().frame(minWidth: 84, alignment: .trailing)
        }
        .font(.callout)
        .lineLimit(1)
    }
}

private struct ComputerRow: View {
    @Environment(ComputerStore.self) private var computer
    let row: Row

    var body: some View {
        let (title, detail) = (computer.title(of: row.id), computer.detail(of: row))

        HStack(spacing: 8) {
            RowPicture(kind: row.id, size: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            Text(computer.order == .processor ? shareText(row.processor) : memoryText(row.memory))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .help("\(title): \(memoryText(row.memory)) of memory, \(shareText(row.processor)) of the processor")
        .accessibilityElement(children: .combine)
    }
}

/// The icon of an app, or a symbol for what has none.
private struct RowPicture: View {
    let kind: Row.Kind
    let size: CGFloat

    var body: some View {
        Group {
            switch kind {
            case .app(let folder): Image(nsImage: AppIcons.icon(of: folder)).resizable().frame(width: size, height: size)
            case .program: symbol("terminal")
            case .simulator, .emulator: symbol("smartphone")
            case .docker: symbol("shippingbox")
            case .system: symbol("gearshape")
            case .others: symbol("ellipsis")
            }
        }
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: size * 0.85)).foregroundStyle(.secondary).frame(width: size, height: size)
    }
}

/// macOS makes a new picture each time it is asked, and the window draws every 2 seconds. So each app's icon is asked for once.
@MainActor private enum AppIcons {
    private static var icons: [String: NSImage] = [:]

    static func icon(of folder: String) -> NSImage {
        if let icon = icons[folder] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: folder)
        icons[folder] = icon
        return icon
    }
}

// MARK: - The right side

private struct ComputerDetail: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        ScrollView {
            Group {
                if let row = computer.selectedRow { RowInside(row: row) } else { ThisMac() }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Boxes with numbers: side by side while every text in them fits, and else one under the other. So a small window cuts no number.
private struct Boxes<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // As high as the highest of them.
            HStack(alignment: .top, spacing: 12) { content }.fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) { content }
        }
    }
}

/// The head of the right side: a picture, a name, and a line that says what it is.
private struct Head<Picture: View>: View {
    let title: String
    let line: String
    @ViewBuilder let picture: Picture

    var body: some View {
        HStack(spacing: 12) {
            picture
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.title2.weight(.semibold))
                if !line.isEmpty { Text(line).foregroundStyle(.secondary) }
            }
        }
        .padding(.bottom, 16)
    }
}

private struct ThisMac: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Head(title: "This Mac", line: line) {
                Image(systemName: "desktopcomputer").font(.system(size: 26)).foregroundStyle(.secondary).frame(width: 30, height: 30).accessibilityHidden(true)
            }
            Boxes {
                NumberBox(
                    label: "Processor", symbol: "cpu", value: computer.busy ?? "–", word: computer.busy == nil ? "" : "busy",
                    share: (computer.numbers?.processor ?? 0) / 100, lines: computer.numbers.map { ["\($0.cores) cores"] } ?? []
                )
                memory
                disk
            }
            Devices().padding(.top, 12)
            DockerBox().padding(.top, 12)
        }
    }

    /// "MacBook Pro · M3 Max · 14 cores · 36 GB"
    private var line: String {
        guard let mac = computer.mac else { return "" }
        return [mac.model, mac.chip, "\(mac.cores) cores", "\(wholeGigabytes(mac.memory)) GB"].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var memory: some View {
        if let numbers = computer.numbers {
            let inUse = (Double(numbers.memoryInUse) / 1_073_741_824).formatted(.number.precision(.fractionLength(1)))
            let alert: String? = switch numbers.pressure {
            case .normal: nil
            case .warning: "Getting short"
            case .critical: "Nearly out"
            }
            NumberBox(
                label: "Memory", symbol: "memorychip", value: memoryText(numbers.memoryFree), word: "free", share: computer.memoryShare,
                level: computer.memoryLevel,
                lines: ["\(inUse) of \(wholeGigabytes(numbers.memory)) GB in use"] + (alert == nil ? ["Pressure: normal"] : [])
                    + (numbers.swapUsed > 0 ? ["Swap: \(memoryText(numbers.swapUsed))"] : []),
                alert: alert
            )
        } else {
            NumberBox(label: "Memory", symbol: "memorychip", value: "–", word: "", share: 0, lines: [])
        }
    }

    @ViewBuilder private var disk: some View {
        if let disk = computer.disk {
            NumberBox(
                // Written as the Disk Space widget writes it, so that the same disk has the same number in both.
                label: "Disk", symbol: "internaldrive", value: fileSize(disk.free), word: "free", share: computer.diskShare, level: computer.diskLevel,
                lines: ["of \(fileSize(disk.total))"] + (disk.name.isEmpty ? [] : [disk.name]), alert: computer.diskLevel == .normal ? nil : "Almost full"
            )
        } else {
            NumberBox(label: "Disk", symbol: "internaldrive", value: "–", word: "", share: 0, lines: [])
        }
    }
}

/// The simulators and emulators that run. A click on one shows what is inside it.
private struct Devices: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        let devices = computer.devices

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Simulators and emulators").fontWeight(.semibold)
                if !devices.isEmpty { Text(devices.count == 1 ? "1 runs" : "\(devices.count) run").foregroundStyle(.secondary) }
            }
            .font(.callout)
            if devices.isEmpty {
                ListNote("No simulator or emulator runs.")
            } else {
                NumberHeads(hasArrow: true)
                ForEach(devices) { row in
                    Button { computer.selection = .row(row.id) } label: {
                        NumbersLine(name: computer.title(of: row.id), note: computer.detail(of: row), memory: row.memory, processor: row.processor) {
                            RowPicture(kind: row.id, size: 16)
                        } end: {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).frame(width: 10).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show what is inside \(computer.title(of: row.id))")
                }
            }
        }
        .listBox()
    }
}

/// The containers that Docker runs, or one line that says why there are none.
private struct DockerBox: View {
    @Environment(ComputerStore.self) private var computer

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Docker").fontWeight(.semibold)
                if !computer.dockerSummary.isEmpty { Text(computer.dockerSummary).foregroundStyle(.secondary) }
            }
            .font(.callout)
            DockerContent(row: nil)
        }
        .listBox()
    }
}

/// What Docker shows, on This Mac and inside its row: its containers, or one line in their place.
private struct DockerContent: View {
    @Environment(ComputerStore.self) private var computer
    /// The row Docker, for the sentence under its containers. Nil on This Mac.
    let row: Row?

    var body: some View {
        if computer.docker == nil {
            // Docker takes a second or two to answer.
            ProgressView().controlSize(.small)
        } else if let note = computer.dockerNote {
            // What Docker said is the help of the line.
            if let help = computer.dockerHelp { ListNote(note).help(help) } else { ListNote(note) }
        } else {
            NumberHeads(hasArrow: false)
            ForEach(computer.containers) { container in
                NumbersLine(name: container.name, note: container.image ?? "", memory: container.memory, processor: computer.share(of: container)) {
                    RowPicture(kind: .docker, size: 16)
                } end: {
                    EmptyView()
                }
            }
            if let row { ListNote(computer.dockerSentence(row)) }
        }
    }
}

extension View {
    /// The look of a box with a list on This Mac.
    fileprivate func listBox() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// What is inside a row of the list.
private struct RowInside: View {
    @Environment(ComputerStore.self) private var computer
    let row: Row

    var body: some View {
        let total = computer.numbers?.memory ?? 0
        let share = total > 0 ? Double(row.memory) / Double(total) : 0

        VStack(alignment: .leading, spacing: 0) {
            Head(title: computer.title(of: row.id), line: line) { RowPicture(kind: row.id, size: 30) }
            Boxes {
                NumberBox(
                    label: "Memory", symbol: "memorychip", value: memoryText(row.memory), word: "", share: share,
                    // The memory of System is what macOS itself holds and can't give back.
                    lines: [row.id == .system ? "Wired Memory in Activity Monitor" : "\((share * 100).formatted(.number.precision(.fractionLength(0))))% of the Mac’s \(wholeGigabytes(total)) GB"]
                )
                NumberBox(
                    label: "Processor", symbol: "cpu", value: shareText(row.processor), word: "", share: (row.processor ?? 0) / 100, lines: ["of the whole Mac"]
                )
            }
            inside.padding(.top, 18)
        }
    }

    /// "App · 14 processes", "Program", "iOS simulator · iOS 27.0", "macOS itself", "412 processes".
    private var line: String {
        let detail = computer.detail(of: row)
        return switch row.id {
        case .app: ["App", detail].filter { !$0.isEmpty }.joined(separator: " · ")
        case .program: ["Program", detail].filter { !$0.isEmpty }.joined(separator: " · ")
        case .docker: ["Docker Desktop", detail].filter { !$0.isEmpty }.joined(separator: " · ")
        case .simulator, .emulator, .system, .others: detail
        }
    }

    @ViewBuilder private var inside: some View {
        switch row.id {
        case .others:
            ListNote("All the programs that are too small for a row of their own.")
        case .system:
            // Only `ps` can read these programs, and it gives another kind of memory.
            if let problem = computer.systemProblem {
                ListNote(problem, isProblem: true)
            } else if computer.systemParts != nil {
                Parts(parts: computer.inside(row), note: "Memory here is what each program has in memory right now. Activity Monitor counts it in another way.")
            } else {
                ProgressView().controlSize(.small)
            }
        case .docker:
            // Its containers are inside it. Its own programs count in the two numbers above.
            VStack(alignment: .leading, spacing: 4) {
                Text("Containers").font(.callout).fontWeight(.semibold)
                DockerContent(row: row)
            }
        case .app, .program, .simulator, .emulator:
            if row.parts.count == 1, row.parts[0].count == 1 {
                ListNote("One program, with nothing else inside.")
            } else {
                Parts(parts: computer.inside(row), note: nil)
            }
        }
    }
}

private struct Parts: View {
    let parts: [Part]
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("What’s inside").font(.callout).fontWeight(.semibold)
            if let note { ListNote(note) }
            NumberHeads(hasArrow: false)
            ForEach(parts) { part in
                NumbersLine(name: part.name, note: part.count > 1 ? "\(part.count.formatted()) processes" : "", memory: part.memory, processor: part.processor) {
                    EmptyView()
                } end: {
                    EmptyView()
                }
            }
        }
    }
}

/// "Memory" and "Processor" over the two columns of numbers.
private struct NumberHeads: View {
    let hasArrow: Bool

    var body: some View {
        HStack(spacing: 9) {
            Spacer(minLength: 0)
            Text("Memory").frame(width: NumbersLine<EmptyView, EmptyView>.memoryWidth, alignment: .trailing)
            Text("Processor").frame(width: NumbersLine<EmptyView, EmptyView>.processorWidth, alignment: .trailing)
            if hasArrow { Color.clear.frame(width: 10, height: 1) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

/// A name with a small note, and its memory and its processor share in two columns.
private struct NumbersLine<Picture: View, End: View>: View {
    static var memoryWidth: CGFloat { 76 }
    static var processorWidth: CGFloat { 64 }

    let name: String
    let note: String
    let memory: UInt64?
    let processor: Double?
    @ViewBuilder let picture: Picture
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 9) {
            picture
            Text(name).lineLimit(1)
            if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1) }
            Spacer(minLength: 0)
            Text(memory.map { memoryText($0) } ?? "–").frame(width: Self.memoryWidth, alignment: .trailing)
            Text(shareText(processor)).frame(width: Self.processorWidth, alignment: .trailing)
            end
        }
        .monospacedDigit()
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
