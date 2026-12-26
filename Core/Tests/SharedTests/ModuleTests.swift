import Foundation
import Testing

/// An import that `Package.swift` doesn't list can still build, with only a warning. So this test keeps the features apart.
@Suite struct ModuleTests {
    @Test func noModuleImportsAnotherOneButShared() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let folders = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        let modules = Set(folders.map(\.lastPathComponent))
        #expect(modules.isSuperset(of: ["Shared", "NotesFeature"]))

        for folder in folders {
            let forbidden = modules.subtracting([folder.lastPathComponent, "Shared"])
            for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) where path.hasSuffix(".swift") {
                let imported = importedNames(in: try String(contentsOf: folder.appending(path: path), encoding: .utf8))
                #expect(forbidden.isDisjoint(with: imported), "\(folder.lastPathComponent)/\(path)")
            }
        }
    }

    /// For "@_exported import struct GHWrapper.Repository", this also has the words around the module.
    private func importedNames(in code: String) -> Set<String> {
        let imports = code.split(separator: "\n").map { $0.split { " .".contains($0) } }
            .filter { $0.contains("import") && $0.first?.hasPrefix("//") == false }
        return Set(imports.joined().map(String.init))
    }
}
