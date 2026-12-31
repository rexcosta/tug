import Foundation

/// Something that uses the Mac, as the list shows it.
struct Row: Equatable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        /// By the folder of the app, such as "/Applications/Safari.app".
        case app(String)
        /// By the name of the program, such as "claude".
        case program(String)
        /// By its UDID.
        case simulator(String)
        /// By the name of its AVD.
        case emulator(String)
        /// Docker Desktop, with its helpers, its virtual machine and its window.
        case docker
        case system
        case others
    }

    let id: Kind
    /// How many programs it has.
    let count: Int
    /// In bytes.
    let memory: UInt64
    /// Share of the whole Mac, from 0 to 100. Nil without a reading before.
    let processor: Double?
    /// All its programs, those with the same name as one, the heaviest in memory first. Empty for System and for Other programs.
    let parts: [Part]
}

/// A line of what is inside a row.
struct Part: Equatable, Identifiable, Sendable {
    let name: String
    let count: Int
    let memory: UInt64?
    let processor: Double?
    var id: String { name }
}

/// When a group is large enough for a row of its own.
struct RowLimits: Sendable {
    var memory: UInt64 = 100 * 1024 * 1024
    /// Share of the whole Mac.
    var processor = 0.5
    /// How many lines the inside of a row has, before "12 more".
    var parts = 30

    /// Whether a row of an app or of a program is large enough by itself.
    func isLarge(_ row: Row) -> Bool { row.memory >= memory || (row.processor ?? 0) >= processor }
}

/// What a person starts programs in. A program under one of them is a row by its own name, and not a part of the app around the shell.
let shells: Set<String> = ["sh", "bash", "zsh", "fish", "dash", "ksh", "tcsh", "csh", "nu", "pwsh"]

/// "/Applications/Safari.app" for "/Applications/Safari.app/Contents/MacOS/Safari": the outermost folder that ends in ".app". Nil without one.
func appFolder(in path: String) -> String? {
    let parts = path.split(separator: "/")
    // The last part is the program itself, whatever its name ends in.
    guard let index = parts.dropLast().firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
    return "/" + parts[...index].joined(separator: "/")
}

/// The folder of the app whose own program this is: the innermost folder that ends in ".app". An app can be inside another one, as
/// Device Hub is inside Xcode.
func ownAppFolder(in path: String) -> String? {
    let parts = path.split(separator: "/")
    guard let index = parts.dropLast().lastIndex(where: { $0.hasSuffix(".app") }) else { return nil }
    return "/" + parts[...index].joined(separator: "/")
}

extension Row.Kind {
    /// What it holds. Rows with the same number are in the order of this.
    var text: String {
        switch self {
        case .app(let text), .program(let text), .simulator(let text), .emulator(let text): text
        case .docker: "Docker"
        case .system: "System"
        case .others: "Other programs"
        }
    }
}

/// Whether an app folder is Docker Desktop, or is inside it: one of the parts of its path is `Docker.app`. The window of Docker Desktop
/// is an app of its own in there. OrbStack, colima and the others stay ordinary apps.
func isOfDocker(_ folder: String) -> Bool {
    folder.split(separator: "/").contains("Docker.app")
}

extension Reading {
    /// Where each program of the person belongs. Those of other users are not in it.
    func kinds() -> [Program.ID: Row.Kind] {
        let places = Places(self)
        return Dictionary(programs.filter(\.isOwn).map { ($0.id, places.kind(of: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// The rows, the heaviest in memory first, then by `id`. System and Other programs are among them, also when they are empty.
    /// `keeping` are groups that keep a row although they are small.
    func rows(before: Reading?, limits: RowLimits = RowLimits(), keeping: Set<Row.Kind> = []) -> [Row] {
        let places = Places(self)
        let earlier = before.map { Dictionary($0.programs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        let seconds = before.map { at - $0.at } ?? 0
        let cores = machine?.cores ?? 0
        // Nil for a program that wasn't there before: macOS may have given its number to a new one.
        func share(_ program: Program) -> Double? {
            earlier.flatMap { processorShare(now: program, before: $0[program.id], seconds: seconds, cores: cores) }
        }
        /// With a reading before, it is 0 and not nil when no program has a share yet.
        func processor(_ programs: [Program]) -> Double? { before == nil ? nil : programs.compactMap(share).reduce(0, +) }
        func memory(_ programs: [Program]) -> UInt64 { programs.reduce(0) { $0 + ($1.memory ?? 0) } }

        var groups: [Row.Kind: [Program]] = [:]
        for program in programs where program.isOwn { groups[places.kind(of: program), default: []].append(program) }

        var rows: [Row] = []
        var small = groups[.others] ?? []
        for (kind, programs) in groups where kind != .others {
            let byName = Dictionary(grouping: programs, by: \.name).map { name, same in
                Part(name: name, count: same.count, memory: memory(same), processor: processor(same))
            }
            let row = Row(id: kind, count: programs.count, memory: memory(programs), processor: processor(programs), parts: byName.heaviestFirst())
            switch kind {
            // These always have a row, however small they are.
            case .simulator, .emulator, .docker: rows.append(row)
            default: if limits.isLarge(row) || keeping.contains(kind) { rows.append(row) } else { small += programs }
            }
        }
        rows.append(Row(id: .others, count: small.count, memory: memory(small), processor: processor(small), parts: []))

        // The processor share of System is the rest, so that the shares of the rows add up to the Mac's. Its memory can't be the rest: the
        // number of a program counts what macOS has compressed at its full size, so the rows can have more than the Mac has.
        let used = rows.reduce(0) { $0 + ($1.processor ?? 0) }
        rows.append(Row(
            id: .system, count: programs.count { !$0.isOwn }, memory: machine?.wired ?? 0,
            processor: MacNumbers(self, before: before)?.processor.map { max(0, $0 - used) }, parts: []
        ))
        return rows.sorted { $0.memory != $1.memory ? $0.memory > $1.memory : $0.id.text < $1.id.text }
    }
}

extension [Part] {
    /// The heaviest in memory first, then by name.
    func heaviestFirst() -> [Part] {
        sorted { ($0.memory ?? 0) != ($1.memory ?? 0) ? ($0.memory ?? 0) > ($1.memory ?? 0) : $0.name < $1.name }
    }

    /// As the window lists them: in the order of the list, with those without a share last when that order is the processor. After
    /// `limit` lines, one more holds the rest: "12 more" for 12 programs. A program can be small in memory and the busiest of all, so a
    /// list that is cut by memory alone would never show it.
    func listed(byProcessor: Bool, limit: Int) -> [Part] {
        let sorted = byProcessor ? sorted { first, second in
            // Among equal shares, the memory decides, and then the name.
            let (one, other) = (first.processor ?? -1, second.processor ?? -1)
            if one != other { return one > other }
            return (first.memory ?? 0) != (second.memory ?? 0) ? (first.memory ?? 0) > (second.memory ?? 0) : first.name < second.name
        } : heaviestFirst()
        guard sorted.count > limit else { return sorted }
        let rest = sorted[limit...]
        let shares = rest.compactMap(\.processor)
        return sorted.prefix(limit) + [Part(
            name: "\(rest.reduce(0) { $0 + $1.count }.formatted()) more", count: rest.reduce(0) { $0 + $1.count },
            memory: rest.reduce(0) { $0 + ($1.memory ?? 0) }, processor: shares.isEmpty ? nil : shares.reduce(0, +)
        )]
    }
}

/// The tables of one reading, made once, so that finding the place of each program is one pass.
private struct Places {
    private let byNumber: [Int32: Program]
    /// The folder of each app with an icon in the Dock, by the number of its program.
    private let apps: [Int32: String]
    private let dockFolders: Set<String>
    private let devices: [Program.ID: DeviceFacts]

    init(_ reading: Reading) {
        byNumber = Dictionary(reading.programs.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        apps = Dictionary(reading.dockApps.map { ($0.pid, $0.bundle) }, uniquingKeysWith: { first, _ in first })
        dockFolders = Set(reading.dockApps.map(\.bundle))
        devices = reading.devices
    }

    /// Where a program belongs. Every rule that ends in an app also ends in Docker, when the app is Docker Desktop or is inside it.
    func kind(of program: Program) -> Row.Kind {
        let kind = place(of: program)
        if case .app(let folder) = kind, isOfDocker(folder) { return .docker }
        return kind
    }

    /// The first rule that fits decides.
    private func place(of program: Program) -> Row.Kind {
        // macOS gives no path mostly for a program that is ending. It must never be a row with an empty name.
        guard !program.path.isEmpty else { return .others }
        // A simulator or an emulator, with everything under it. They come before the apps: the emulator that Tug starts has Tug as its
        // parent, and many programs of a simulator are in an app folder of their own.
        var here = program
        for _ in 0..<64 {
            if let device = device(here) { return device }
            guard here.parent > 1, let above = byNumber[here.parent] else { break }
            here = above
        }
        // An app, whoever started it: a game stays apart from its launcher.
        if let app = apps[program.id.pid] { return .app(app) }
        // On the way up, the first shell or app decides. macOS uses numbers again, so parents can go in a circle: the way ends after 64.
        var parent = program.parent
        for _ in 0..<64 {
            guard parent > 1, let above = byNumber[parent] else { break }
            if let app = apps[parent] { return .app(app) }
            if shells.contains(above.name) { return .program(program.name) }
            parent = above.parent
        }
        // A helper that macOS starts for an app, or an app in the menu bar.
        if let folder = folder(holding: program.path) { return .app(folder) }
        // Only macOS knows that a WebKit program belongs to Safari.
        if let responsible = program.responsible, let other = byNumber[responsible], let folder = apps[responsible] ?? folder(holding: other.path) {
            return .app(folder)
        }
        return .program(program.name)
    }

    /// The app folder that a program at this path counts with: the folder of an app in the Dock that holds it, the innermost one first,
    /// and else the outermost app folder. So a helper of Device Hub counts as Device Hub, and not as Xcode, which holds Device Hub.
    private func folder(holding path: String) -> String? {
        let parts = path.split(separator: "/")
        var (folder, inDock, outermost): (String, String?, String?) = ("", nil, nil)
        for part in parts.dropLast() {
            folder += "/\(part)"
            guard part.hasSuffix(".app") else { continue }
            outermost = outermost ?? folder
            if dockFolders.contains(folder) { inDock = folder }
        }
        return inDock ?? outermost
    }

    /// The simulator or the emulator that this program itself is.
    private func device(_ program: Program) -> Row.Kind? {
        switch devices[program.id] {
        case .simulator(let facts): .simulator(facts.udid)
        case .emulator(let avd): .emulator(avd)
        // Without what it was started with, a simulator is still one row, by its number.
        case nil: program.name == "launchd_sim" ? .simulator("\(program.id.pid)") : nil
        }
    }
}
