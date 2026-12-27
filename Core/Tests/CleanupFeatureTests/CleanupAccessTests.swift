import DevSweepKit
import Foundation
import Testing
import TestSupport
@testable import CleanupFeature

@MainActor @Suite struct CleanupAccessTests {
    private let defaults = MemoryDefaults()
    private let home = try! temporaryFolder()

    private func access() -> CleanupAccess { CleanupAccess(defaults: defaults, home: home) }
    private func folder(_ path: String) throws -> URL {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func theCatalogHasWhatDevSweepKnows() throws {
        let catalog = CleanupCatalog.builtIn
        #expect(catalog.projectPlaces.count == 10)
        #expect(catalog.projectPlaces.first?.place == ".build/ next to Package.swift in your projects")
        #expect(catalog.tools.map(\.name) == [
            "Xcode & iOS", "Android & Gradle", "Kotlin Multiplatform", "Docker", "Ruby & Rails", "Postgres", "Node",
            "Android Studio & JetBrains", "Homebrew",
        ])
        #expect(catalog.projectPlaces.count + catalog.tools.flatMap(\.places).count == BuiltInRules().rules().count)
        let archives = try #require(catalog.tools[0].places.first { $0.id == "xcode-archives" })
        #expect(archives.isOnlyShown && archives.place == "~/Library/Developer/Xcode/Archives")
        let images = try #require(catalog.tools[3].places.first { $0.id == "docker-images" })
        #expect(!images.isOnlyShown && images.place.contains("docker image prune --all --force"))
    }

    /// dev-sweep can remove stopped Docker containers with a command, but Tug never runs it.
    @Test func whatIsOnlyShownNamesNoCommand() throws {
        let places = CleanupCatalog.builtIn.tools.flatMap(\.places)
        let containers = try #require(places.first { $0.id == "docker-containers" })
        #expect(containers.isOnlyShown && containers.place == "asks the tool that owns it")
    }

    @Test func everythingStartsOff() {
        let access = access()
        #expect(access.folders.isEmpty && access.isEmpty && access.options == nil)
        #expect(!access.catalog.tools.contains { access.isOn($0.id) })
    }

    @Test func devSweepAlwaysGetsBothLists() throws {
        let access = access()
        access.set(true, "node")
        #expect(access.options?.projectRoots == [])
        #expect(access.options?.ruleIDs == ["npm-cache", "yarn-cache", "node-versions"])
        access.set(false, "node")
        #expect(access.options == nil)
        access.add([try folder("Projects")])
        #expect(access.options?.projectRoots?.map(\.path) == [home.appending(path: "Projects").path])
        #expect(access.options?.ruleIDs == Set(access.catalog.projectPlaces.map(\.id)))
    }

    @Test func whatIsAllowedIsSaved() throws {
        let first = access()
        first.add([try folder("Projects"), try folder("Old")])
        first.set(true, "docker")
        let second = access()
        #expect(second.folders == first.folders && second.folders.count == 2)
        #expect(second.isOn("docker") && !second.isOn("xcode"))
        second.remove(second.folders[0].id)
        #expect(access().folders.map(\.path) == [home.appending(path: "Old").path])
    }

    @Test(arguments: [".", "..", "Library", "link"])
    func foldersThatWouldAllowAlmostEverythingAreRefused(_ path: String) throws {
        try FileManager.default.createSymbolicLink(at: home.appending(path: "link"), withDestinationURL: home)
        let access = access()
        let good = try folder("Projects")
        #expect(!access.add([try folder(path), good]))
        #expect(access.folders.map(\.path) == [good.path])
        #expect(!access.replace(good.path, with: try folder(path)))
        #expect(access.folders.map(\.path) == [good.path])
        #expect(access.add([try folder("Library/Mobile Documents/Projects")]))
    }

    @Test func theRootOfTheDiskIsRefused() { #expect(!access().add([URL(filePath: "/")])) }

    @Test func aFolderCountsOnceUnderItsRealPath() throws {
        let access = access()
        let projects = try folder("Projects")
        try FileManager.default.createSymbolicLink(at: home.appending(path: "code"), withDestinationURL: projects)
        access.add([projects, home.appending(path: "code"), try folder("Projects/shop")])
        #expect(access.folders.map(\.path) == [projects.path, projects.appending(path: "shop").path])
        access.remove(projects.path)
        #expect(access.folders.map(\.path) == [projects.appending(path: "shop").path])
    }

    @Test func whatIsChosenAgainTakesThePlaceOfTheFolder() throws {
        let access = access()
        let (a, b, c) = (try folder("a"), try folder("b"), try folder("c"))
        access.add([a, b])
        #expect(access.replace(a.path, with: c))
        #expect(access.folders.map(\.path) == [c.path, b.path])
        #expect(access.replace(c.path, with: b))
        #expect(access.folders.map(\.path) == [b.path])
    }

    /// macOS may let Tug read a folder once the person chose it, so the same folder is news too.
    @Test func theSameFolderChosenAgainIsAChange() throws {
        let access = access()
        let projects = try folder("Projects")
        access.add([projects])
        #expect(access.note([UnreadFolder(url: projects, reason: .noPermission)]).isEmpty)
        #expect(access.folders.first?.problem == .noPermission)
        let changes = access.changes
        #expect(access.replace(projects.path, with: projects))
        #expect(access.folders.first?.problem == nil && access.changes > changes)
    }

    @Test func toolsThatThisVersionDoesntKnowStaySaved() {
        defaults.set(["fax", "node"], forKey: "cleanupTools")
        let access = access()
        #expect(access.options?.ruleIDs == ["npm-cache", "yarn-cache", "node-versions"])
        access.set(false, "node")
        #expect(access.isEmpty)
        #expect(defaults.stringArray(forKey: "cleanupTools") == ["fax"])
    }

    /// What a Tug from before this module saved. If a key changes, people lose what they allowed.
    @Test func whatWasAllowedBeforeStaysAllowed() {
        defaults.set(["/Users/me/Projects"], forKey: "cleanupFolders")
        defaults.set(["docker"], forKey: "cleanupTools")
        let access = access()
        #expect(access.folders.map(\.path) == ["/Users/me/Projects"] && access.isOn("docker"))
    }
}
