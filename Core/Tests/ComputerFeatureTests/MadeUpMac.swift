import Foundation
@testable import ComputerFeature

let MB: UInt64 = 1024 * 1024
let GB: UInt64 = 1024 * MB
let english = Locale(identifier: "en_US")

/// Whether a number is there, and the same as the wanted one but for the last digits, which a computer doesn't keep.
func near(_ value: Double?, _ wanted: Double) -> Bool { value.map { abs($0 - wanted) < 0.000_001 } ?? false }

/// A program of a made-up Mac. One of another user has no memory and no time, whatever is given.
func program(
    _ pid: Int32, _ path: String, parent: Int32 = 1, own: Bool = true, memory: UInt64 = 10 * MB, time: Double = 0, responsible: Int32? = nil,
    start: UInt64 = 1
) -> Program {
    Program(
        id: .init(pid: pid, start: start), parent: parent, isOwn: own, path: path, processorTime: own ? time : nil, memory: own ? memory : nil,
        responsible: responsible
    )
}

/// A Mac with 14 cores and 36 GB.
func machine(
    busy: UInt64 = 0, idle: UInt64 = 0, app: UInt64 = 20 * GB, wired: UInt64 = 4 * GB, compressed: UInt64 = 2 * GB, swap: UInt64 = 0,
    pressure: MemoryPressure = .normal
) -> Machine {
    Machine(
        memory: 36 * GB, appMemory: app, wired: wired, compressed: compressed, swapUsed: swap, pressure: pressure, busyTicks: busy, idleTicks: idle,
        cores: 14
    )
}

/// `dock` are the numbers of the programs that have an icon in the Dock. `launches` are by the number of the program: as on a real Mac, a
/// reading has only the facts of a device from them.
func reading(at: Double = 0, _ programs: [Program], dock: [Int32] = [], machine: Machine? = machine(), launches: [Int32: Launch] = [:]) -> Reading {
    let byNumber = Dictionary(programs.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
    return Reading(
        at: at, machine: machine, programs: programs,
        dockApps: dock.compactMap { pid in byNumber[pid].flatMap { ownAppFolder(in: $0.path) }.map { DockApp(pid: pid, bundle: $0) } },
        devices: Dictionary(uniqueKeysWithValues: launches.compactMap { pid, launch in
            byNumber[pid].flatMap { program in DeviceFacts(programNamed: program.name, launch: launch).map { (program.id, $0) } }
        })
    )
}

/// A made-up Docker Desktop. 800 to 802 are its helpers. 803 is its virtual machine: a program of macOS, which only macOS ties to
/// Docker. 810 is its window, an app of its own inside `Docker.app`, and 811 is a helper of that. Together they hold 80 MB.
func dockerPrograms() -> [Program] {
    let folder = "/Applications/Docker.app/Contents/MacOS"
    let machine = "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine"
    return [
        program(800, "\(folder)/com.docker.backend"), program(801, "\(folder)/com.docker.backend", parent: 800),
        program(802, "\(folder)/com.docker.virtualization", parent: 800), program(803, machine, memory: 30 * MB, responsible: 802),
        program(810, "\(folder)/Docker Desktop.app/Contents/MacOS/Docker Desktop", parent: 800),
        program(811, "\(folder)/Docker Desktop.app/Contents/Frameworks/Docker Desktop Helper.app/Contents/MacOS/Docker Desktop Helper", parent: 810),
    ]
}

/// Three containers. By memory they are api, postgres-dev, redis. By processor they are postgres-dev, api, redis.
let apiContainer = Container(id: "1a2b3c4d5e6f", name: "api", image: "node:22", memory: 640 * MB, processor: 5.6)
let postgresContainer = Container(id: "2b3c4d5e6f7a", name: "postgres-dev", image: "postgres:17", memory: 212 * MB, processor: 70)
let redisContainer = Container(id: "3c4d5e6f7a8b", name: "redis", image: "redis:8", memory: 18 * MB, processor: nil)
