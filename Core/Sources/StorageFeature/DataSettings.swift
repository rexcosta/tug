import Shared
import SwiftUI
import VersionedFolder

/// Where the data is, and its older versions.
public struct DataSettings: View {
    let folder: DataFolder
    @State private var older: OlderVersions
    @State private var isInICloud = false

    public init(folder: DataFolder, storage: FolderStorage) { self.init(folder: folder, older: OlderVersions(storage: storage)) }

    init(folder: DataFolder, older: OlderVersions) {
        self.folder = folder
        _older = State(initialValue: older)
    }

    private var place: URL { folder.place ?? folder.home }

    public var body: some View {
        Form {
            Section("Folder") {
                HStack {
                    Text((place.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(place.path)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([place]) }
                }
                Text(Self.backup(isInICloud: isInICloud)).foregroundStyle(.secondary)
                LabeledContent("Large Files", value: fileSize(older.largeFilesSize))
            }
            Section {
                if let problem = older.problem {
                    Text(problem).foregroundStyle(.secondary)
                } else {
                    VersionList(older: older).frame(height: 260)
                }
            } header: {
                HStack {
                    Text("Older Versions")
                    if older.isReading { ProgressView().controlSize(.small) }
                    Spacer()
                    Text(fileSize(older.olderVersionsSize)).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            await older.read()
            let data = place.appending(path: "Data")
            isInICloud = await (try? onDisk { FileManager.default.isUbiquitousItem(at: data) }) ?? false
        }
    }

    /// Tug can't know about other backups, such as Time Machine.
    static func backup(isInICloud: Bool) -> String {
        isInICloud
            ? "iCloud Drive saves this folder, but not the older versions."
            : "iCloud doesn’t save this folder. Make sure that you have another backup."
    }
}

private struct VersionList: View {
    @Bindable var older: OlderVersions

    var body: some View {
        List(selection: $older.selection) {
            ForEach(older.days) { day in
                Section(day.day.formatted(date: .complete, time: .omitted)) {
                    ForEach(day.versions) { version in
                        HStack {
                            Text(version.date.formatted(date: .omitted, time: .shortened))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 64, alignment: .leading)
                            Text(version.title).lineLimit(1).help(version.title)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if older.hasMore { Button("Show More") { older.showMore() }.buttonStyle(.link) }
        }
    }
}
