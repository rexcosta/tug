import Shared
import Testing

@Suite struct FileNameTests {
    @Test(arguments: [
        ("crash.png", [String](), "crash.png"), ("crash.png", ["crash.png"], "crash 2.png"),
        ("crash.png", ["crash.png", "crash 2.png"], "crash 3.png"), ("crash.png", ["Crash.png"], "crash 2.png"), ("README", ["README"], "README 2"),
    ])
    func aTakenNameGetsANumberWithCaseIgnored(name: String, taken: [String], expected: String) {
        #expect(uniqueFileName(name, taken: Set(taken)) == expected)
    }

    @Test(arguments: [("Bug: login/logout", "Bug- login-logout"), ("  .hidden title ", "hidden title"), ("", "New Note"), ("...", "New Note")])
    func aTitleBecomesASafeFileName(title: String, name: String) {
        #expect(fileSafeName(title) == name)
    }

    @Test func aLongTitleIsCutAt100Characters() {
        #expect(fileSafeName(String(repeating: "a", count: 300)) == String(repeating: "a", count: 100))
    }
}
