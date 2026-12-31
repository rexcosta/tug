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
    /// What **Bring Back Notes…** found.
    @State private var found: FoundNotes?
    @State private var isBusy = false
    private let noteTitle: (Data) -> String?
    private let showNotes: (Set<UUID>) -> Void
    private let quit: () -> Bool
    private let ask: (Question) -> Bool
    private let chooseFolder: @MainActor () -> URL?
    /// Tug would hang when it asks or quits from a task.
    private let outsideTask: (@escaping @MainActor () -> Void) -> Void

    /// `noteTitle` reads a `note.json`, and gives nil when Tug can't show that note. `showNotes` gets the notes that came back.
    /// `quit` ends Tug as always. After that, it opens again. False when Tug stays: macOS doesn't even ask while any window has a sheet open.
    public init(
        folder: DataFolder, storage: FolderStorage, noteTitle: @escaping (Data) -> String?, showNotes: @escaping (Set<UUID>) -> Void,
        quit: @escaping () -> Bool
    ) {
        self.init(folder: folder, older: OlderVersions(storage: storage), noteTitle: noteTitle, showNotes: showNotes, quit: quit, ask: Self.ask)
    }

    init(
        folder: DataFolder, older: OlderVersions, noteTitle: @escaping (Data) -> String? = { String(decoding: $0, as: UTF8.self) },
        showNotes: @escaping (Set<UUID>) -> Void = { _ in }, quit: @escaping () -> Bool = { false }, ask: @escaping (Question) -> Bool = { _ in false },
        chooseFolder: @escaping @MainActor () -> URL? = DataFolderView.askForFolder,
        outsideTask: @escaping (@escaping @MainActor () -> Void) -> Void = { step in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated(step) }
        }
    ) {
        (self.chooseFolder, self.outsideTask) = (chooseFolder, outsideTask)
        (self.folder, self.noteTitle, self.showNotes, self.quit, self.ask) = (folder, noteTitle, showNotes, quit, ask)
        _older = State(initialValue: older)
    }

    @Environment(\.controlActiveState) private var windowState

    private var place: URL { folder.place ?? folder.home }

    public var body: some View {
        Form {
            Section("Folder") {
                HStack {
                    Text((place.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(place.path)
                    Spacer()
                    if folder.canChange { Button("Change…", action: changeFolder).disabled(isBusy) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([place]) }
                }
                Text(Self.backup(isInICloud: isInICloud)).foregroundStyle(.secondary)
                LabeledContent("Large Files", value: fileSize(older.largeFilesSize))
            }
            Section {
                @Bindable var storage = older.storage
                Picker("For attachments over", selection: $storage.largeFiles.over) {
                    ForEach(LargeFileRule.limits, id: \.self) { Text(fileSize($0)).tag($0) }
                }
                Picker("Tug does this", selection: $storage.largeFiles.choice) {
                    Text("Ask each time").tag(LargeFileRule.Choice.ask)
                    Text("Keep in Large Files").tag(LargeFileRule.Choice.apart)
                    Text("Keep in git").tag(LargeFileRule.Choice.versions)
                }
            } header: {
                Text("Large Attachments")
            } footer: {
                Text("This counts for files that you attach from now on. In Large Files, a file has no older versions. In git, it takes its size a second time, and again with each change. Files over \(fileSize(LargeFileRule.most)) are always in Large Files.")
                    .foregroundStyle(.secondary)
            }
            Section {
                if let problem = older.problem {
                    Text(problem).foregroundStyle(.secondary)
                } else {
                    VersionList(older: older).frame(height: 260)
                    HStack {
                        if isBusy { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Bring Back Notes…", action: findNotes).disabled(older.selection == nil || isBusy)
                            .help("Shows the deleted notes of the selected version.")
                        Button("Go Back…", action: goBack).disabled(older.chosen == nil || isBusy)
                    }
                }
                HStack {
                    Spacer()
                    Button("Delete Older Versions…", action: deleteOlderVersions).disabled(isBusy)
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
        .sheet(item: $found) { found in FoundNotesView(found: found) { bringBack($0, of: found) } }
        // The person deletes a note in another window, and comes back here for it.
        .onChange(of: windowState) { if windowState == .key { Task { await older.read() } } }
        .task {
            await older.read()
            let data = place.appending(path: "Data")
            isInICloud = await (try? onDisk { FileManager.default.isUbiquitousItem(at: data) }) ?? false
        }
    }

    /// Here, and not in a task: Tug would hang when it quits from one.
    private func goBack() {
        guard let version = older.chosen, ask(.goBack(to: version.date)) else { return }
        quit(and: .goBack(version: version.id))
    }

    private func quit(and step: NextStep) {
        do {
            try folder.plan(step)
            problem = nil
            guard !quit() else { return }
            folder.forgetPlan()
            problem = "Tug didn’t quit, so nothing has changed. If another window has a question open, answer it, and try again."
        } catch { problem = error.localizedDescription }
    }

    private func changeFolder() {
        guard let chosen = chooseFolder() else { return }
        work {
            let change = await folder.change(to: chosen)
            outsideTask { follow(change) }
        }
    }

    private func follow(_ change: DataFolder.Change?) {
        switch change {
        case .move(let place): if ask(.move(to: place)) { quit(and: .move(to: place)) }
        case .use(let other, let changed): if ask(.use(other, changed: changed, insteadOf: place)) { quit(and: .use(other)) }
        case .same: problem = "Tug uses this folder already."
        case .taken(let place): problem = "\(DataFolder.name(place)) has a folder named “Data” or “Large Files” that isn’t Tug’s. Choose another one."
        case .failed(let reason): problem = reason
        case nil: break
        }
    }

    /// What it asks can't wait for the size of the large files: see `goBack`.
    private func deleteOlderVersions() {
        guard ask(.deleteOlderVersions(unused: older.unusedSize)) else { return }
        work { try await older.deleteAll() }
    }

    private func findNotes() {
        guard let version = older.selection else { return }
        work {
            let deleted = try await older.storage.deletedNotes(in: version)
            found = FoundNotes(deleted: deleted, titles: deleted.notes.compactMap { note in noteTitle(note.text).map { (note.id, $0) } })
        }
    }

    private func bringBack(_ ids: Set<UUID>, of found: FoundNotes) {
        work {
            let notes = found.deleted.notes.filter { ids.contains($0.id) }
            // Also when one of them fails: the ones before it are back.
            let missing = try await {
                defer { showNotes(Set(notes.map(\.id).filter(older.storage.hasNote))) }
                return try await older.storage.bringBack(notes)
            }()
            if !missing.isEmpty { problem = "These attachments aren’t there anymore: \(missing.map { "“\($0)”" }.joined(separator: ", "))" }
            await older.read()
        }
    }

    private func work(_ body: @escaping () async throws -> Void) {
        (isBusy, problem) = (true, nil)
        Task {
            do { try await body() } catch { problem = error.localizedDescription }
            isBusy = false
        }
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

        static func move(to place: URL) -> Question {
            Question(
                title: "Move your data to \(DataFolder.name(place))?",
                text: "Tug quits, copies your data, puts the original in the Trash, and opens again. The older versions stay on this Mac, and go on.",
                button: "Move"
            )
        }

        static func use(_ other: URL, changed: Date, insteadOf old: URL) -> Question {
            Question(
                title: "Use the data in this folder?",
                text: "\(DataFolder.name(other)) has data of Tug, last changed on \(changed.formatted(date: .long, time: .shortened)). What you use now stays in \(DataFolder.name(old)). Tug opens again.",
                button: "Use This Data"
            )
        }

        /// `unused`: the size of the large files that only older versions had when the list was read.
        static func deleteOlderVersions(unused: Int64) -> Question {
            let size = unused > 0 ? " (about \(fileSize(unused)))" : ""
            return Question(
                title: "Delete all older versions?",
                text: "You can’t go back anymore, and deleted notes are gone for good. Your data of now stays. Large attachments that no note has anymore go to the Trash\(size).",
                button: "Delete", isDestructive: true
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

struct FoundNotes: Identifiable {
    let id = UUID()
    let deleted: DeletedNotes
    let titles: [(id: UUID, title: String)]
}

struct FoundNotesView: View {
    let found: FoundNotes
    let bringBack: (Set<UUID>) -> Void
    @State private var chosen: Set<UUID> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if found.titles.isEmpty {
                Text("No deleted notes").font(.headline)
                Text("Tug found none in this version, nor in the one before it.").foregroundStyle(.secondary)
            } else {
                Text("Which notes do you want back?").font(.headline)
                List(found.titles, id: \.id) { note in
                    Toggle(note.title, isOn: Binding {
                        chosen.contains(note.id)
                    } set: { isOn in
                        if isOn { chosen.insert(note.id) } else { chosen.remove(note.id) }
                    })
                    .lineLimit(1)
                }
                .frame(height: 200)
                Text("Everything else stays as it is. Their reminders don’t come back.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(found.titles.isEmpty ? "OK" : "Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if !found.titles.isEmpty {
                    Button("Bring Back") {
                        bringBack(chosen)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
        // One note is most often the one that the person looks for.
        .onAppear { if found.titles.count == 1 { chosen = Set(found.titles.map(\.id)) } }
    }
}
