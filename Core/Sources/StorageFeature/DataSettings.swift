import Shared
import SwiftUI
import VersionedFolder

/// Where the data is, and its older versions.
public struct DataSettings: View {
    let folder: DataFolder
    @State private var older: OlderVersions
    @State private var isInICloud = false
    /// Why a button didn't work.
    @State private var problem: String?
    private let quit: () -> Void
    private let ask: (Question) -> Bool

    /// `quit` ends Tug as always. After that, it opens again.
    public init(folder: DataFolder, storage: FolderStorage, quit: @escaping () -> Void) {
        self.init(folder: folder, older: OlderVersions(storage: storage), quit: quit, ask: Self.ask)
    }

    init(folder: DataFolder, older: OlderVersions, quit: @escaping () -> Void = {}, ask: @escaping (Question) -> Bool = { _ in false }) {
        (self.folder, self.quit, self.ask) = (folder, quit, ask)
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
                    HStack {
                        Spacer()
                        Button("Go Back…", action: goBack).disabled(older.chosen == nil)
                    }
                }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary) }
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

    /// Here, and not in a task: Tug would hang when it quits from one.
    private func goBack() {
        guard let version = older.chosen, ask(.goBack(to: version.date)) else { return }
        do {
            try folder.plan(.goBack(version: version.id))
            problem = nil
            quit()
        } catch { problem = error.localizedDescription }
    }

    /// What Tug asks before it does something.
    struct Question: Equatable {
        let title: String
        let text: String
        let button: String
        var isDestructive = false

        static func goBack(to date: Date) -> Question {
            Question(
                title: "Go back to \(date.formatted(date: .abbreviated, time: .shortened))?",
                text: "Everything in Tug will be as it was then: notes, reminders, actions, news and what you chose. Tug opens again. What you have now stays in the list.",
                button: "Go Back"
            )
        }
    }

    /// No sheet: Tug can't quit while one is open.
    private static func ask(_ question: Question) -> Bool {
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = (question.title, question.text)
        alert.addButton(withTitle: question.button).hasDestructiveAction = question.isDestructive
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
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
