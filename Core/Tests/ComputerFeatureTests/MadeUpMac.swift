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
