import DashboardCore
import SwiftUI

struct SidebarView: View {
    @Environment(DashboardStore.self) private var store
    @AppStorage("isOthersOpen") private var isOthersOpen = true
    @AppStorage("isWithoutPRsOpen") private var isWithoutPRsOpen = false

    var body: some View {
        @Bindable var store = store

        List(selection: $store.selectedRepositoryID) {
            if let sections = store.sections, let viewer = store.snapshot?.viewer {
                if !sections.pinned.isEmpty {
                    Section("Pinned") { rows(sections.pinned, viewer) }
                }
                if !sections.others.isEmpty {
                    Section(isExpanded: $isOthersOpen) { rows(sections.others, viewer) } header: {
                        SectionHeader(
                            title: sections.pinned.isEmpty ? "With open PRs" : "Others",
                            withYou: sections.others.count { $0.isHighlighted(for: viewer) }, count: sections.others.count
                        )
                    }
                }
                if !sections.withoutPRs.isEmpty {
                    Section(isExpanded: $isWithoutPRsOpen) { rows(sections.withoutPRs, viewer) } header: {
                        SectionHeader(title: "Without open PRs", withYou: 0, count: sections.withoutPRs.count)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if store.snapshot == nil, store.isRefreshing {
                ProgressView()
            } else if store.snapshot?.repositories.isEmpty == true {
                ContentUnavailableView("No repositories", systemImage: "folder")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            AccountMenu()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let error = store.refreshError {
                RefreshErrorBar(message: error, lastGood: store.snapshot?.fetchedAt)
            }
        }
    }

    private func rows(_ repositories: [Repository], _ viewer: String) -> some View {
        ForEach(repositories) { RepositoryRow(repository: $0, isHighlighted: $0.isHighlighted(for: viewer)) }
    }
}

private struct SectionHeader: View {
    let title: String
    let withYou: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Text(count, format: .number).foregroundStyle(.tertiary)
            if withYou > 0 {
                Text("\(withYou) with you").foregroundStyle(.tint)
            }
        }
    }
}

private struct RepositoryRow: View {
    @Environment(DashboardStore.self) private var store
    @Environment(ReminderStore.self) private var reminders
    @Environment(ActionStore.self) private var actions
    @Environment(ActionRunner.self) private var runner
    let repository: Repository
    let isHighlighted: Bool
    @State private var isHovered = false

    private var isPinned: Bool { store.isPinned(repository) }
    private var subject: ReminderSubject? { store.snapshot.map { ReminderSubject(repository, owner: $0.owner) } }

    var body: some View {
        HStack(spacing: 6) {
            Text(repository.name)
                .fontWeight(isHighlighted ? .semibold : .regular)
                .rowColor(isHighlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(isHighlighted ? "\(repository.name): you are an author or reviewer here" : repository.name)
            if let error = repository.loadError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("Could not read the PRs: \(error)")
                    .accessibilityLabel("Could not read the PRs: \(error)")
            }
            if let subject { ReminderMark(reminders: reminders, id: subject.id) }
            Spacer(minLength: 4)
            Button { store.togglePin(repository) } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.borderless)
            .opacity(isPinned || isHovered ? 1 : 0)
            .help(isPinned ? "Unpin" : "Pin to the top")
            .accessibilityLabel(isPinned ? "Unpin \(repository.name)" : "Pin \(repository.name)")
            if repository.openPRCount > 0 {
                Text(repository.openPRCount, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(repository.openPRCount) open PRs")
            }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin") { store.togglePin(repository) }
            if let subject { RemindMenu(reminders: reminders, subject: subject) }
            if let owner = store.snapshot?.owner {
                let target = ActionTarget.repository(owner: owner, name: repository.name, url: repository.url)
                Divider()
                Menu("Run Action") { RunActionItems(target: target, actions: actions, runner: runner) }
                Button("Choose Folder for Actions…") { Task { await runner.chooseFolder(for: target.folder) } }
            }
        }
    }
}

private struct AccountMenu: View {
    @Environment(DashboardStore.self) private var store
    @State private var isAdding = false

    var body: some View {
        Menu {
            Picker("Account", selection: Binding(get: { store.selectedOwner }, set: { $0.map(store.select) })) {
                ForEach(store.owners, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Add Account…") { isAdding = true }
            if let owner = store.selectedOwner, store.addedOwners.contains(owner) {
                Button("Remove \(owner)") { store.removeOwner(owner) }
            }
        } label: {
            Text(store.selectedOwner ?? "Account").fontWeight(.semibold)
        }
        .help("Choose whose repositories to show")
        .sheet(isPresented: $isAdding) { AddAccountSheet() }
    }
}

private struct AddAccountSheet: View {
    @Environment(DashboardStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var isChecking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Account").font(.headline)
            Text("Show the repositories of any GitHub user or organization your login can read.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("User or organization", text: $name)
                .onSubmit(add)
            if let error {
                Text(error).foregroundStyle(.red)
            }
            HStack {
                if isChecking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isChecking)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func add() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            error = await store.addOwner(name)
            isChecking = false
            if error == nil { dismiss() }
        }
    }
}

struct RefreshErrorBar: View {
    let message: String
    let lastGood: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Refresh failed", systemImage: "exclamationmark.triangle.fill")
                .fontWeight(.medium)
            Text(message).lineLimit(3)
            if let lastGood {
                Text("Last good refresh \(clockTime(lastGood))").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.red.opacity(0.12))
        .help(message)
    }
}
