import AndroidWrapper
import AppKit
import Darwin
import Foundation
import Shared

/// With the system calls of this Mac. Nothing here runs on the main actor, and nothing waits for anything else: a slow `ps` or a slow
/// disk doesn't hold the next look at the programs.
struct LiveComputer: ComputerTools {
    private typealias Responsible = @convention(c) (pid_t) -> pid_t

    private let user = getuid()
    private let timebase: mach_timebase_info_data_t
    /// Which program macOS calls responsible for another one. It isn't a public call, so Tug looks for it by name, and does without it
    /// when a later macOS doesn't have it.
    private let responsible: Responsible?

    init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        self.timebase = timebase
        responsible = dlsym(dlopen(nil, RTLD_NOW), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: Responsible.self) }
    }

    // MARK: The programs

    @concurrent func reading() async -> Reading {
        let at = ProcessInfo.processInfo.systemUptime
        var programs: [Program] = []
        var devices: [Program.ID: DeviceFacts] = [:]
        for pid in Self.numbers() {
            guard let program = program(pid) else { continue }
            programs.append(program)
            // Only of these two kinds, and never of anything else: what a program was started with can hold secrets. The facts of the
            // device are all that is kept of it.
            if program.isOwn, DeviceFacts.mayRead(programNamed: program.name), let launch = Self.launch(of: pid) {
                devices[program.id] = DeviceFacts(programNamed: program.name, launch: launch)
            }
        }
        // This list only changes on the main actor.
        let apps = await MainActor.run {
            NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map { ($0.processIdentifier, $0.bundleURL) }
        }
        let paths = Dictionary(programs.map { ($0.id.pid, $0.path) }, uniquingKeysWith: { first, _ in first })
        // By the path of the program itself, so that an app and its helpers have the same folder, whichever link macOS shows for the app.
        // Its own folder, and not the outermost one: Device Hub is an app inside Xcode's folder.
        let dock = apps.compactMap { pid, bundle -> DockApp? in
            guard let folder = paths[pid].flatMap(ownAppFolder(in:)) ?? bundle?.standardizedFileURL.path else { return nil }
            return DockApp(pid: pid, bundle: folder)
        }
        return Reading(at: at, machine: Self.machine(), programs: programs, dockApps: dock, devices: devices)
    }

    private static func numbers() -> [pid_t] {
        // Some may start between the two calls.
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var numbers = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&numbers, Int32(capacity * MemoryLayout<pid_t>.size)))
        return numbers.prefix(max(count, 0)).filter { $0 > 0 }
    }

    /// Nil for one that ended while Tug read it. Nothing about a program is kept from one look to the next: a program can become another
    /// one and keep its number and its start, as `emulator` does when it turns into the emulator itself.
    private func program(_ pid: pid_t) -> Program? {
        var short = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, size) == size else { return nil }
        let path = Self.path(of: pid)
        // Of a program of another user, macOS gives only the owner, the parent and the path.
        guard short.pbsi_uid == user else {
            return Program(
                id: .init(pid: pid, start: 0), parent: pid_t(short.pbsi_ppid), isOwn: false, path: path, processorTime: nil, memory: nil,
                responsible: nil
            )
        }
        var usage = rusage_info_v4()
        let answer = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard answer == 0 else { return nil }
        let other = responsible?(pid) ?? 0
        return Program(
            id: .init(pid: pid, start: usage.ri_proc_start_abstime), parent: pid_t(short.pbsi_ppid), isOwn: true, path: path,
            // The two times are in ticks of the kernel, not in nanoseconds.
            processorTime: seconds(ofTicks: usage.ri_user_time + usage.ri_system_time, numer: timebase.numer, denom: timebase.denom),
            memory: usage.ri_phys_footprint, responsible: other > 0 && other != pid ? other : nil
        )
    }

    private static func path(of pid: pid_t) -> String {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: 4 * Int(MAXPATHLEN)) { buffer in
            proc_pidpath(pid, buffer.baseAddress, UInt32(buffer.count)) > 0 ? String(cString: buffer.baseAddress!) : ""
        }
    }

    private static func launch(of pid: pid_t) -> Launch? {
        var name: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0 else { return nil }
        return Launch(procArgs: Array(bytes.prefix(size)))
    }

    // MARK: The whole Mac

    private static func machine() -> Machine? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var pages = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let answer = withUnsafeMutablePointer(to: &pages) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        var pageSize: vm_size_t = 0
        guard answer == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS, let memory: UInt64 = number("hw.memsize"),
              let ticks = ticks(host) else { return nil }
        let page = UInt64(pageSize)
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let hasSwap = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let level: Int32 = number("kern.memorystatus_vm_pressure_level") ?? 1
        // What Activity Monitor calls App Memory is the memory of the programs without what macOS may take back at once.
        let (inPrograms, purgeable) = (UInt64(pages.internal_page_count), UInt64(pages.purgeable_count))
        return Machine(
            memory: memory, appMemory: (inPrograms - min(inPrograms, purgeable)) * page, wired: UInt64(pages.wire_count) * page,
            compressed: UInt64(pages.compressor_page_count) * page, swapUsed: hasSwap ? swap.xsu_used : 0,
            pressure: level == 4 ? .critical : level == 2 ? .warning : .normal, busyTicks: ticks.busy, idleTicks: ticks.idle, cores: ticks.cores
        )
    }

    /// The ticks of all cores together, since the Mac started.
    private static func ticks(_ host: mach_port_t) -> (busy: UInt64, idle: UInt64, cores: Int)? {
        var cores: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &info, &count) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(count) * MemoryLayout<integer_t>.size)) }
        var (busy, idle): (UInt64, UInt64) = (0, 0)
        for core in 0..<Int(cores) {
            func ticks(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)])) }
            busy += ticks(CPU_STATE_USER) + ticks(CPU_STATE_SYSTEM) + ticks(CPU_STATE_NICE)
            idle += ticks(CPU_STATE_IDLE)
        }
        return (busy, idle, Int(cores))
    }

    private static func number<Value: FixedWidthInteger>(_ name: String) -> Value? {
        var value: Value = 0
        var size = MemoryLayout<Value>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }

    private static func text(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return bytes.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    @concurrent func mac() async -> Mac {
        let chip = Self.text("machdep.cpu.brand_string") ?? ""
        return Mac(
            model: Self.model(), chip: chip.hasPrefix("Apple ") ? String(chip.dropFirst("Apple ".count)) : chip,
            cores: Int(Self.number("hw.ncpu") ?? Int32(0)), memory: Self.number("hw.memsize") ?? 0
        )
    }

    /// "MacBook Pro". Tug keeps nothing else of this answer: it also has the serial number.
    private static func model() -> String? {
        struct Answer: Decodable {
            struct Hardware: Decodable { let machine_name: String? }
            let SPHardwareDataType: [Hardware]
        }
        guard let text = try? output(of: "/usr/sbin/system_profiler", ["SPHardwareDataType", "-json"], environment: nil, atMost: 10),
              let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)) else { return nil }
        return answer.SPHardwareDataType.first?.machine_name.flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: The disk

    @concurrent func disk() async -> Disk? {
        // A new URL each time, because one keeps what it has read.
        let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeNameKey]
        guard let values = try? home.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, total > 0 else { return nil }
        // The number of Finder also counts what macOS deletes when something needs the room. Some disks don't have it, and say 0.
        let inFinder = values.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
        guard let free = inFinder ?? values.volumeAvailableCapacity.map(Int64.init) else { return nil }
        return Disk(name: values.volumeName ?? "", total: Int64(total), free: free)
    }

    // MARK: Other programs

    @concurrent func psLines() async throws(ComputerError) -> [Int32: PSLine] {
        let lines = ComputerFeature.psLines(try Self.output(of: "/bin/ps", psArguments, environment: psEnvironment, atMost: 5))
        guard !lines.isEmpty else { throw .failed("ps gave no answer") }
        return lines
    }

    @concurrent func emulator(avd: String) async -> EmulatorName? {
        guard let device = try? await Android.client().emulators.list().first(where: { $0.name == avd }) else { return nil }
        return EmulatorName(name: device.displayName ?? device.name, apiLevel: device.apiLevel)
    }

    /// Without the program `docker`, no command runs. Each of its commands gets 10 seconds: after that, Tug ends it, and Docker counts
    /// as not running.
    @concurrent func docker() async -> DockerAnswer {
        guard let path = dockerPlaces(home: NSHomeDirectory()).first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return .missing }
        return await dockerAnswer { arguments in
            await attempt { () async throws(ComputerError) in try Self.output(of: path, arguments, environment: nil, atMost: 10) }
        }
    }

    /// What a program writes. Its arguments go one by one, never through a shell. After `seconds`, Tug asks the program to end. A
    /// program can take that as a request only, as `docker` does, so 2 seconds later Tug ends it.
    static func output(of path: String, _ arguments: [String], environment: [String: String]?, atMost seconds: Double) throws(ComputerError) -> String {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        if let environment { process.environment = environment }
        let (written, complaints) = (Pipe(), Pipe())
        process.standardOutput = written
        process.standardError = complaints
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        let name = URL(filePath: path).lastPathComponent
        do { try process.run() } catch { throw .failed("\(name) didn’t start: \(error.localizedDescription)") }

        // Both pipes are read at once: a program that fills one of them must not wait until Tug has read the other to its end.
        let (answer, complaint) = (PipeText(written), PipeText(complaints))
        if ended.wait(timeout: .now() + seconds) == .timedOut {
            process.terminate()
            // Only while it still runs: after its end, macOS may give its number to another program.
            if ended.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = ended.wait(timeout: .now() + 2)
            }
        }
        // The program has ended, so what it wrote is in the pipes. A child of it can keep a pipe open for long, and must not hold Tug: the
        // rest gets a moment, and no more.
        let moment = DispatchTime.now() + 1
        let (text, words) = (answer.text(until: moment), complaint.text(until: moment))
        guard !process.isRunning, process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw .failed(words.split(separator: "\n").first.map(String.init) ?? "\(name) gave no answer")
        }
        return text
    }
}

/// Reads a pipe to its end, on a thread of its own.
private final class PipeText: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let ended = DispatchSemaphore(value: 0)

    init(_ pipe: Pipe) {
        let handle = pipe.fileHandleForReading
        Thread.detachNewThread { [self] in
            // It waits for more, and gives nothing at the end of the pipe.
            while case let more = handle.availableData, !more.isEmpty { lock.withLock { data.append(more) } }
            ended.signal()
        }
    }

    /// What the pipe had until it ended, or until `moment`.
    func text(until moment: DispatchTime) -> String {
        _ = ended.wait(timeout: moment)
        return lock.withLock { String(decoding: data, as: UTF8.self) }
    }
}
