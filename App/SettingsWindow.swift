import AppKit
import DashboardCore
import SwiftUI

/// Tug's settings (⌘,). So far, only Cleanup has any.
struct SettingsWindow: View {
    var body: some View {
        TabView {
            CleanupSettings()
                .tabItem { Label("Cleanup", systemImage: "internaldrive") }
        }
        .frame(width: 560, height: 600)
    }
}

// MARK: - Cleanup

/// Where Tug may look and delete. The person sees what each switch covers before they turn it on.
private struct CleanupSettings: View {
    @Environment(CleanupStore.self) private var cleanup

    var body: some View {
        let access = cleanup.access
        let isDeleting = cleanup.progress != nil

        Form {
            Section {
                Text("Tug looks and deletes only in what you allow here, and never by itself.")
                if isDeleting { Text("Tug is deleting. You can change this when it’s done.") }
            }
            Section("Your Projects") {
                if access.folders.isEmpty {
                    Text("No folders yet").foregroundStyle(.secondary)
                }
                ForEach(access.folders) { FolderRow(access: access, folder: $0) }
                Button("Add Folder…") { access.chooseFolders() }
                DisclosureGroup("What Tug looks for in them") { PlaceList(places: access.catalog.projectPlaces) }
            }
            .disabled(isDeleting)
            Section("Tools") {
                ForEach(access.catalog.tools) { tool in
                    DisclosureGroup { PlaceList(places: tool.places) } label: {
                        Toggle(tool.name, isOn: Binding { access.isOn(tool.id) } set: { access.set($0, tool.id) })
                    }
                }
            }
            .disabled(isDeleting)
        }
        .formStyle(.grouped)
    }
}

private struct FolderRow: View {
    let access: CleanupAccess
    let folder: CleanupFolder

    var body: some View {
        HStack {
            Text(folder.path.withTilde)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folder.path)
            Spacer()
            if let problem = folder.problem {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                Text(problem.text).foregroundStyle(.secondary)
                Button("Choose Again…") { access.chooseAgain(folder) }
            }
            Button { access.remove(folder.id) } label: {
                Image(systemName: "minus")
            }
            .buttonStyle(.borderless)
            .help("Remove")
            .accessibilityLabel("Remove \(folder.path.withTilde)")
        }
    }
}

private struct PlaceList: View {
    let places: [CleanupPlace]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(places) { PlaceRow(place: $0) }
        }
        // In line with the name above, and not with its triangle.
        .padding(.leading, 12)
        .padding(.top, 6)
    }
}

private struct PlaceRow: View {
    let place: CleanupPlace

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                Text(place.place)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if place.isOnlyShown {
                Text("Only shown")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("Tug shows its size, and never deletes it.")
            }
        }
    }
}

// MARK: - The folder panel

extension CleanupAccess {
    /// Asks for the folders that have the person's projects, and allows them.
    func chooseFolders() {
        let panel = Self.panel("Choose the folders that have your projects")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        if !add(panel.urls) { Self.explainRefusal() }
    }

    /// Asks for a folder that Tug can't read. Choosing it in the panel is how macOS lets an app read it, so the same one helps too.
    func chooseAgain(_ folder: CleanupFolder) {
        let panel = Self.panel("Choose the folder again, so that Tug can read it")
        panel.directoryURL = URL(filePath: folder.path, directoryHint: .isDirectory)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !replace(folder.id, with: url) { Self.explainRefusal() }
    }

    private static func panel(_ message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = message
        panel.prompt = "Allow"
        return panel
    }

    private static func explainRefusal() {
        let alert = NSAlert()
        alert.messageText = "That folder holds too much"
        alert.informativeText = """
            Tug can’t take your home folder, a folder that holds it, or your Library, because that would allow almost everything. \
            Choose the folder that has your projects.
            """
        alert.runModal()
    }
}

extension String {
    /// A path the way people write it, with ~ for the home folder.
    var withTilde: String { (self as NSString).abbreviatingWithTildeInPath }
}
