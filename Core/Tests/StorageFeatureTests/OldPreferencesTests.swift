import Foundation
import Testing
import TestSupport
@testable import StorageFeature

/// What moves for each feature, and that the feature finds it, is in the tests of the features.
@MainActor @Suite(.oneAtATime) struct OldPreferencesTests {
    private let place = try! Place()
    private var preferences: MemoryDefaults { place.preferences }

    @Test func theyMoveOnceAndAllElseStays() async throws {
        preferences.set("/a/b", forKey: "lastActionFolder")
        preferences.set(["/x"], forKey: "cleanupFolders")
        do { _ = try await place.open() }
        #expect(contents(of: place.file("Data")) == ["actions.json", "tug.json"])
        #expect(place.text("Data/actions.json")?.contains("/a/b") == true)
        #expect(preferences.string(forKey: "lastActionFolder") == nil && preferences.stringArray(forKey: "cleanupFolders") == ["/x"])
    }

    /// As for someone whose Tug is older than the folder.
    @Test func theyMoveTogetherWithTheOldNotes() async throws {
        let note = "Notes/\(UUID().uuidString)/note.json"
        try write("{}", to: place.file(note))
        preferences.set("/a/b", forKey: "lastActionFolder")
        do { _ = try await place.open() }
        #expect(place.text("Data/\(note)") == "{}" && place.text("Data/actions.json")?.contains("/a/b") == true)
        #expect(contents(of: place.url) == ["Data"] && preferences.string(forKey: "lastActionFolder") == nil)
    }

    @Test func withoutAnyNothingIsMade() async throws {
        do { _ = try await place.open() }
        #expect(contents(of: place.file("Data")) == ["tug.json"])
    }

    /// An older Tug saves its first actions as soon as it starts, and would replace those of the person.
    @Test func aFileThatIsThereCountsMoreThanWhatAnOlderTugSavedLater() async throws {
        try write("{}", to: place.file("Data/actions.json"))
        preferences.set("/a/b", forKey: "lastActionFolder")
        preferences.set("Some-Project", forKey: "selectedOwner")
        do { _ = try await place.open() }
        #expect(place.text("Data/actions.json") == "{}" && place.text("Data/github.json")?.contains("Some-Project") == true)
        // It exists nowhere else. The older Tug still finds it.
        #expect(preferences.string(forKey: "lastActionFolder") == "/a/b" && preferences.string(forKey: "selectedOwner") == nil)
    }

    @Test func theyStayUntilTheDiskHasThem() async throws {
        do { _ = try await place.open() }
        preferences.set("/a/b", forKey: "lastActionFolder")
        try setRights(0o500, of: place.file("Data"))
        do {
            let storage = try await place.open()
            #expect(storage.problem != nil && storage.read("actions.json") != nil)
            #expect(preferences.string(forKey: "lastActionFolder") == "/a/b")
        }
        try setRights(0o700, of: place.file("Data"))
        do { #expect(try await place.open().problem == nil) }
        #expect(place.text("Data/actions.json")?.contains("/a/b") == true && preferences.string(forKey: "lastActionFolder") == nil)
    }

    /// Nobody could get it back otherwise. All that is next to it moves, as Tug has always read each key on its own.
    @Test(arguments: [true, false]) func whatCanNotBeUnderstoodStaysWhereItIs(isData: Bool) async throws {
        let damaged = ["jira a.atlassian.net/a@example.com", "pings", "pins", "reminders"]
        for key in damaged { preferences.set(isData ? Data("{ not json".utf8) : 7, forKey: key) }
        preferences.set(["Some-Project"], forKey: "addedOwners")
        preferences.set(Data(#"{"chosen":[],"marks":{"since":0,"marks":{},"openedAt":{}}}"#.utf8), forKey: "jira b.atlassian.net/b@example.com")
        do { _ = try await place.open() }
        #expect(contents(of: place.file("Data")) == ["github.json", "jira.json", "tug.json"])
        #expect(place.text("Data/github.json")?.contains("Some-Project") == true)
        #expect(place.text("Data/jira.json")?.contains("b.atlassian.net/b@example.com") == true)
        #expect(preferences.dictionaryRepresentation().keys.sorted() == damaged)
    }

    /// It would go on writing there, and would save its own over them.
    @Test func whileAnotherTugIsOpenNothingMoves() async throws {
        preferences.set("/a/b", forKey: "lastActionFolder")
        place.isOtherTugOpen = true
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .inUse && preferences.string(forKey: "lastActionFolder") == "/a/b" && contents(of: place.url).isEmpty)
        place.isOtherTugOpen = false
        #expect(await folder.open()?.read("actions.json") != nil)
    }

    /// With `-dataFolder`, as for a try.
    @Test func anotherFolderGetsNothingOfThePerson() async throws {
        preferences.set("/a/b", forKey: "lastActionFolder")
        preferences.set(place.url.path, forKey: "dataFolder")
        do { #expect(await DataFolder(preferences: preferences).open() != nil) }
        #expect(contents(of: place.url) == ["Data", "History"] && contents(of: place.file("Data")) == [".git", "tug.json"])
        #expect(preferences.object(forKey: "folder") == nil && preferences.string(forKey: "lastActionFolder") == "/a/b")
    }
}
