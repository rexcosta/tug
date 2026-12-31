import Foundation
import Testing
@testable import ComputerFeature

private let toolchain = "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin"
private let webContent = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"

/// A made-up Mac, with the kinds of programs that the rules have to tell apart.
private let programs: [Program] = [
    program(1, "/sbin/launchd", parent: 0, own: false),
    program(2, "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", own: false),
    // Terminal, and what was started in it.
    program(100, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"),
    program(101, "/usr/bin/login", parent: 100, own: false),
    program(102, "/bin/zsh", parent: 101),
    program(103, "/Users/me/.local/share/claude/versions/1.2.3/claude.app/Contents/MacOS/claude", parent: 102),
    program(104, "/bin/zsh", parent: 103),
    program(105, "\(toolchain)/swift-package", parent: 104),
    program(106, "\(toolchain)/swift-frontend", parent: 105),
    program(107, "/Users/me/.local/share/claude/versions/1.2.3/claude.app/Contents/MacOS/claude", parent: 102),
    // Safari, and what macOS starts for it.
    program(200, "/Applications/Safari.app/Contents/MacOS/Safari"),
    program(201, webContent, responsible: 200),
    program(202, webContent, responsible: 200),
    // A helper that is an app in another folder.
    program(300, "/Applications/Beacon.app/Contents/MacOS/Beacon"),
    program(301, "/Users/Shared/Beacon/Beacon Helper.app/Contents/MacOS/Beacon Helper", parent: 300),
    // A game that its launcher starts.
    program(310, "/Applications/Wide Sea/Wide Sea.app/Contents/MacOS/Wide Sea", parent: 300),
    // Xcode builds, and runs an app.
    program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode"),
    program(401, "/Applications/Xcode.app/Contents/SharedFrameworks/XCBuild.framework/XCBBuildService", parent: 400),
    program(402, "\(toolchain)/swift-frontend", parent: 401),
    program(403, "/Applications/Xcode.app/Contents/SharedFrameworks/LLDB.framework/Resources/debugserver", parent: 400),
    program(404, "/Users/me/Library/Developer/Xcode/DerivedData/Tug/Build/Products/Debug/Tug.app/Contents/MacOS/Tug", parent: 403),
    // An editor with a language server.
    program(500, "/Applications/Visual Studio Code.app/Contents/MacOS/Electron"),
    program(501, "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper", parent: 500),
    program(502, "/Users/me/.vscode/extensions/swift/bin/sourcekit-lsp", parent: 501),
    // An app in the menu bar, and a program of macOS that belongs to the person.
    program(600, "/Applications/Rack.app/Contents/MacOS/Rack"),
    program(700, "/usr/libexec/trustd"),
]
private let dock: [Int32] = [100, 200, 300, 310, 400, 404, 500]
private func id(_ pid: Int32) -> Program.ID { .init(pid: pid, start: 1) }
private let everyGroup = RowLimits(memory: 0, processor: 0)

@Suite struct RowsTests {
    @Test func theAppFolderIsTheOutermostOne() {
        #expect(appFolder(in: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper") == "/Applications/Visual Studio Code.app")
        #expect(appFolder(in: "/usr/libexec/trustd") == nil && appFolder(in: "") == nil && appFolder(in: "/Applications/Notes.application/x") == nil)
    }

    @Test func eachProgramHasItsPlace() {
        let kinds = reading(programs, dock: dock).kinds()
        let terminal = Row.Kind.app("/System/Applications/Utilities/Terminal.app"), xcode = Row.Kind.app("/Applications/Xcode.app")
        let code = Row.Kind.app("/Applications/Visual Studio Code.app"), launcher = Row.Kind.app("/Applications/Beacon.app")
        // Rule 3: an app, whoever started it.
        #expect(kinds[id(100)] == terminal && kinds[id(310)] == .app("/Applications/Wide Sea/Wide Sea.app"))
        #expect(kinds[id(404)] == .app("/Users/me/Library/Developer/Xcode/DerivedData/Tug/Build/Products/Debug/Tug.app"))
        // Rule 4: started in a shell.
        #expect(kinds[id(103)] == .program("claude") && kinds[id(107)] == .program("claude") && kinds[id(104)] == .program("zsh"))
        #expect(kinds[id(105)] == .program("swift-package") && kinds[id(106)] == .program("swift-frontend"))
        // Rule 5.1: the nearest parent that is an app. The shell of Terminal is Terminal.
        #expect(kinds[id(102)] == terminal && kinds[id(301)] == launcher && kinds[id(401)] == xcode && kinds[id(402)] == xcode && kinds[id(403)] == xcode)
        #expect(kinds[id(501)] == code && kinds[id(502)] == code)
        // Rule 5.2: its own app folder.
        #expect(kinds[id(600)] == .app("/Applications/Rack.app"))
        // Rule 5.3: the app of the program that is responsible.
        #expect(kinds[id(201)] == .app("/Applications/Safari.app") && kinds[id(202)] == .app("/Applications/Safari.app"))
        // Rule 6.
        #expect(kinds[id(700)] == .program("trustd"))
        // Those of other users are not in it.
        #expect(kinds[id(1)] == nil && kinds[id(2)] == nil && kinds[id(101)] == nil)
    }

    /// Device Hub and Instruments are apps with an icon in the Dock, and their folders are inside Xcode's.
    @Test func anAppInsideAnotherAppIsARowOfItsOwn() {
        let xcode = "/Applications/Xcode.app"
        let (hub, instruments) = ("\(xcode)/Contents/Applications/DeviceHub.app", "\(xcode)/Contents/Applications/Instruments.app")
        let all = [
            program(400, "\(xcode)/Contents/MacOS/Xcode"),
            program(410, "\(hub)/Contents/MacOS/DeviceHub"),
            // macOS started these two: one for Device Hub, and one for Xcode.
            program(411, "\(hub)/Contents/XPCServices/Helper.xpc/Contents/MacOS/Helper"),
            program(412, "\(xcode)/Contents/SharedFrameworks/DVTKit.framework/XPCServices/Service.xpc/Contents/MacOS/Service"),
            // Only macOS knows that this one works for Device Hub.
            program(413, webContent, responsible: 410),
            program(420, "\(instruments)/Contents/MacOS/Instruments"),
        ]
        let kinds = reading(all, dock: [400, 410, 420]).kinds()
        #expect(kinds[id(400)] == .app(xcode) && kinds[id(412)] == .app(xcode))
        #expect(kinds[id(410)] == .app(hub) && kinds[id(411)] == .app(hub) && kinds[id(413)] == .app(hub))
        #expect(kinds[id(420)] == .app(instruments))
        // Xcode doesn't run: Instruments is still Instruments, and not Xcode.
        #expect(reading([all[5]], dock: [420]).kinds()[id(420)] == .app(instruments))
    }

    @Test func withoutTheCallThatIsNotPublicOnlyThoseProgramsChange() {
        let without = programs.map { program($0.id.pid, $0.path, parent: $0.parent, own: $0.isOwn) }
        let kinds = reading(without, dock: dock).kinds()
        #expect(kinds[id(201)] == .program("com.apple.WebKit.WebContent"))
        #expect(kinds.filter { $0.key != id(201) && $0.key != id(202) } == reading(programs, dock: dock).kinds().filter { $0.key != id(201) && $0.key != id(202) })
    }

    /// Review Focus 4.
    @Test func aProgramWithoutAPathIsNeverARow() {
        let kinds = reading([program(9, "", memory: 500 * MB), program(10, "", parent: 9)]).kinds()
        #expect(kinds[id(9)] == .others && kinds[id(10)] == .others)
    }

    /// Review Focus 5.
    @Test func parentsThatGoInACircleEnd() {
        let kinds = reading([program(20, "/usr/local/bin/a", parent: 21), program(21, "/usr/local/bin/b", parent: 20), program(22, "/usr/local/bin/c", parent: 22)]).kinds()
        #expect(kinds[id(20)] == .program("a") && kinds[id(21)] == .program("b") && kinds[id(22)] == .program("c"))
    }

    @Test func aRowHasTheSumsOfItsPrograms() throws {
        let before = reading(at: 0, [program(200, "/Applications/Safari.app/Contents/MacOS/Safari", memory: 130 * MB, time: 10), program(201, webContent, memory: 400 * MB, time: 5, responsible: 200)], dock: [200])
        let now = reading(at: 2, [
            program(200, "/Applications/Safari.app/Contents/MacOS/Safari", memory: 134 * MB, time: 10.28),
            program(201, webContent, memory: 420 * MB, time: 5.56, responsible: 200), program(202, webContent, memory: 466 * MB, time: 1, responsible: 200),
        ], dock: [200])
        let safari = try #require(now.rows(before: before).first { $0.id == .app("/Applications/Safari.app") })
        #expect(safari.count == 3 && safari.memory == 1020 * MB)
        // 0.28 s and 0.56 s in 2 s on 14 cores. The new program has no share yet.
        #expect(near(safari.processor, 3))
        #expect(safari.parts.map(\.name) == ["com.apple.WebKit.WebContent", "Safari"] && safari.parts.map(\.count) == [2, 1])
        #expect(safari.parts[0].memory == 886 * MB && near(safari.parts[0].processor, 2))
        #expect(now.rows(before: nil).first { $0.id == .app("/Applications/Safari.app") }?.processor == nil)
    }

    @Test func smallGroupsAreOtherPrograms() throws {
        let now = reading([
            program(100, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", memory: 100 * MB),
            program(600, "/Applications/Rack.app/Contents/MacOS/Rack", memory: 99 * MB),
            program(700, "/usr/libexec/trustd", memory: 6 * MB), program(701, "/usr/libexec/secd", memory: 4 * MB),
        ], dock: [100])
        let rows = now.rows(before: nil)
        // Exactly 100 MB is enough for a row. The three smaller ones are 109 MB together.
        #expect(rows.map(\.id) == [.system, .others, .app("/System/Applications/Utilities/Terminal.app")])
        let others = try #require(rows.first { $0.id == .others })
        #expect(others.count == 3 && others.memory == 109 * MB && others.parts.isEmpty)
        // One that is kept, and one that is large by its processor share: 0.15 s in 2 s on 14 cores are more than 0.5%.
        #expect(now.rows(before: nil, keeping: [.program("trustd")]).contains { $0.id == .program("trustd") })
        let busy = reading(at: 2, [program(700, "/usr/libexec/trustd", memory: 6 * MB, time: 0.15)])
        #expect(busy.rows(before: reading(at: 0, [program(700, "/usr/libexec/trustd", memory: 6 * MB, time: 0)])).contains { $0.id == .program("trustd") })
    }

    @Test func systemIsTheRest() throws {
        let before = reading(at: 0, programs, dock: dock, machine: machine(busy: 10_000, idle: 50_000))
        // 26 GB are in use, and 50% of the Mac is busy. Xcode has 6 GB and 14%.
        let heavy = programs.map { $0.id.pid == 400 ? program(400, $0.path, memory: 6 * GB, time: 3.92) : $0 }
        let now = reading(at: 2, heavy, dock: dock, machine: machine(busy: 11_400, idle: 51_400))
        let rows = now.rows(before: before, limits: everyGroup)
        let system = try #require(rows.first { $0.id == .system })
        let rest = rows.filter { $0.id != .system }
        #expect(system.count == 3 && system.parts.isEmpty)
        // The wired memory, whatever the other rows have.
        #expect(system.memory == 4 * GB && !rest.isEmpty)
        #expect(near(system.processor, 36))
        #expect(abs(rows.reduce(0) { $0 + ($1.processor ?? 0) } - 50) < 0.000_001)
        // More processor than the Mac says: never under 0. The memory is still the wired memory.
        let tooMuch = reading(at: 2, [program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode", memory: 40 * GB, time: 100)], dock: [400], machine: machine(busy: 11_400, idle: 51_400))
        let least = try #require(tooMuch.rows(before: reading(at: 0, [program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode", time: 0)], dock: [400], machine: machine(busy: 10_000, idle: 50_000))).first { $0.id == .system })
        #expect(least.memory == 4 * GB && least.processor == 0)
    }

    /// What the window lists of them is another question: that depends on the order of the list.
    @Test func aRowHasAllItsParts() throws {
        let many = (1...45).map { program(1000 + Int32($0), "/Applications/Big.app/Contents/Helpers/helper-\($0)", memory: UInt64($0) * MB) }
        let big = try #require(reading(many).rows(before: nil).first { $0.id == .app("/Applications/Big.app") })
        #expect(big.parts.count == 45 && big.parts.first?.name == "helper-45" && big.parts.last?.name == "helper-1")
    }

    /// A program can be small in memory and the busiest of all. In a list that is cut by memory only, it would never show.
    @Test func theInsideIsInTheOrderOfTheListAndEndsWithTheRest() {
        // The one with the most memory uses the least of the processor.
        let parts = (1...45).map { Part(name: "helper-\($0)", count: 1, memory: UInt64($0) * MB, processor: Double(46 - $0)) }
        let byMemory = parts.listed(byProcessor: false, limit: 30)
        #expect(byMemory.count == 31 && byMemory.first?.name == "helper-45" && byMemory[29].name == "helper-16" && byMemory.last?.name == "15 more")
        #expect(byMemory.last?.count == 15 && byMemory.last?.memory == 120 * MB && byMemory.last?.processor == 570)
        let byProcessor = parts.listed(byProcessor: true, limit: 30)
        #expect(byProcessor.count == 31 && byProcessor.first?.name == "helper-1" && byProcessor[29].name == "helper-30" && byProcessor.last?.name == "15 more")
        #expect(byProcessor.last?.memory == 570 * MB && byProcessor.last?.processor == 120)
        // One without a share comes last, and a short list has no line for the rest.
        let two = [Part(name: "a", count: 1, memory: 3 * MB, processor: nil), Part(name: "b", count: 2, memory: 2 * MB, processor: 0.5)]
        #expect(two.listed(byProcessor: false, limit: 30).map(\.name) == ["a", "b"] && two.listed(byProcessor: true, limit: 30).map(\.name) == ["b", "a"])
        #expect(two.listed(byProcessor: true, limit: 1).map(\.name) == ["b", "1 more"] && two.listed(byProcessor: true, limit: 1).last?.processor == nil)
    }

    @Test func aNumberThatMacOSGivesToANewProgramStartsAgain() throws {
        let before = reading(at: 0, [program(900, "/usr/local/bin/node", memory: 200 * MB, time: 50, start: 1)])
        let now = reading(at: 2, [program(900, "/usr/local/bin/node", memory: 200 * MB, time: 1, start: 2)])
        let node = try #require(now.rows(before: before).first { $0.id == .program("node") })
        #expect(node.processor == 0)
    }

    /// Review Focus 3. The window of Docker Desktop has the icon in the Dock, and is an app inside `Docker.app`.
    @Test func dockerDesktopIsOneRowWithItsMachineAndItsWindow() throws {
        let look = reading(dockerPrograms(), dock: [810])
        #expect(Set(look.kinds().values) == [.docker])
        let rows = look.rows(before: nil)
        let row = try #require(rows.first { $0.id == .docker })
        #expect(row.count == 6 && row.memory == 80 * MB)
        // It holds less than a row needs, and has one all the same, as a simulator has.
        #expect(rows.first { $0.id == .others }?.count == 0)
        #expect(Row.Kind.docker.text == "Docker")
    }

    @Test func withoutTheCallOfMacOSTheMachineOfDockerIsARowOfItsOwn() {
        let programs = dockerPrograms().map { $0.id.pid == 803 ? program(803, $0.path, memory: 30 * MB) : $0 }
        let kinds = reading(programs, dock: [810]).kinds()
        #expect(kinds[id(803)] == .program("com.apple.Virtualization.VirtualMachine"))
        #expect(kinds.values.count { $0 == .docker } == 5)
    }

    @Test func dockerThatThePersonStartsInAShellIsAProgramByItsName() {
        let programs = dockerPrograms() + [
            program(100, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"), program(102, "/bin/zsh", parent: 100),
            program(821, "/Applications/Docker.app/Contents/Resources/bin/docker", parent: 102),
        ]
        #expect(reading(programs, dock: [100, 810]).kinds()[id(821)] == .program("docker"))
    }

    @Test func onlyTheFolderOfDockerDesktopIsDocker() {
        for folder in ["/Applications/Docker.app", "/Users/me/Applications/Docker.app", "/Applications/Docker.app/Contents/MacOS/Docker Desktop.app"] {
            #expect(isOfDocker(folder), "\(folder)")
        }
        for folder in ["/Applications/OrbStack.app", "/Applications/Docker Helper.app", "/Applications/Dockerize.app", "/Applications/Docker", ""] {
            #expect(!isOfDocker(folder), "\(folder)")
        }
    }
}
