import Foundation

/// A program that runs, as macOS lists it.
struct Program: Equatable, Sendable {
    /// macOS gives the number of a program that ended to a new one. With the start, it is the same program.
    struct ID: Hashable, Sendable {
        let pid: Int32
        /// In the kernel's ticks. 0 when macOS doesn't say, as for a program of another user.
        let start: UInt64
    }

    let id: ID
    let parent: Int32
    /// Whether it belongs to the person who uses Tug.
    let isOwn: Bool
    /// "" when macOS doesn't say.
    let path: String
    /// In seconds, since it started. Nil for a program of another user.
    let processorTime: Double?
    /// In bytes, as Activity Monitor shows it. Nil for a program of another user.
    let memory: UInt64?
    /// The program that macOS calls responsible for this one. Nil when macOS doesn't say, or says the program itself.
    let responsible: Int32?
    /// The last part of the path. It is kept, because the grouping asks for it many times for each program.
    let name: String

    init(id: ID, parent: Int32, isOwn: Bool, path: String, processorTime: Double?, memory: UInt64?, responsible: Int32?) {
        self.id = id
        self.parent = parent
        self.isOwn = isOwn
        self.path = path
        self.processorTime = processorTime
        self.memory = memory
        self.responsible = responsible
        name = String(path[(path.lastIndex(of: "/").map(path.index(after:)) ?? path.startIndex)...])
    }
}

/// What a program was started with. It can hold secrets, such as a token. So Tug reads it only of the two kinds of programs that
/// `DeviceFacts` names, takes the facts of the device from it, and lets go of the rest at once: no reading has one.
struct Launch: Equatable, Sendable {
    let arguments: [String]
    let environment: [String: String]
}

/// An app with an icon in the Dock.
struct DockApp: Equatable, Sendable {
    let pid: Int32
    /// Its folder, such as "/Applications/Safari.app".
    let bundle: String
}

/// What macOS says about how short the memory is.
enum MemoryPressure: Sendable { case normal, warning, critical }

/// The whole Mac at one moment.
struct Machine: Equatable, Sendable {
    /// All five in bytes.
    let memory: UInt64
    let appMemory: UInt64
    let wired: UInt64
    let compressed: UInt64
    let swapUsed: UInt64
    let pressure: MemoryPressure
    /// Of all cores together, since the Mac started.
    let busyTicks: UInt64
    let idleTicks: UInt64
    let cores: Int
}

/// One look at the Mac.
struct Reading: Equatable, Sendable {
    /// In seconds, on a clock that only goes forward and stands still while the Mac sleeps.
    let at: Double
    /// Nil when macOS didn't answer.
    let machine: Machine?
    let programs: [Program]
    let dockApps: [DockApp]
    /// What the programs that are a simulator or an emulator say about their device.
    let devices: [Program.ID: DeviceFacts]
}

/// The disk with the home folder, in bytes.
struct Disk: Equatable, Sendable {
    let name: String
    let total: Int64
    /// The number that Finder shows.
    let free: Int64
}

/// What doesn't change about this Mac.
struct Mac: Equatable, Sendable {
    /// "MacBook Pro". Nil when macOS doesn't say.
    let model: String?
    /// "M3 Max", without "Apple".
    let chip: String
    let cores: Int
    /// In bytes.
    let memory: UInt64
}

/// The name that Android Studio shows for an AVD.
struct EmulatorName: Equatable, Sendable {
    let name: String
    let apiLevel: Int?
}

extension Launch {
    /// From what `sysctl` gives for KERN_PROCARGS2: how many arguments there are, the path, zeros, the arguments, and the environment.
    init?(procArgs bytes: [UInt8]) {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return nil }
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var index = countSize
        // The path of the program, and the zeros that fill up after it.
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }

        var arguments: [String] = []
        var environment: [String: String] = [:]
        while index < bytes.count {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            let word = String(decoding: bytes[start..<index], as: UTF8.self)
            index += 1
            // An argument can be empty. The environment ends with an empty word.
            if arguments.count < count {
                arguments.append(word)
            } else if word.isEmpty {
                break
            } else if let equals = word.firstIndex(of: "=") {
                environment[String(word[..<equals])] = String(word[word.index(after: equals)...])
            }
        }
        self.init(arguments: arguments, environment: environment)
    }
}
