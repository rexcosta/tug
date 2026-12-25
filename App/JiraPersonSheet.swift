import DashboardCore
import SwiftUI

/// Asks for a name, and shows the work of that person. When several people have the name, one is to choose.
struct JiraPersonSheet: View {
    @Environment(JiraStore.self) private var jira
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// Those with the name, when there are several.
    @State private var people: [JiraStore.FoundPerson] = []
    @State private var chosen: Tracker.User.ID?
    @State private var problem: String?
    /// Asks Jira. Nothing changes once it is cancelled.
    @State private var looking: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Show Someone Else").font(.headline)
            Text(people.isEmpty
                ? "Tug looks for work that is assigned to this person, or that they reported."
                : "Several people have this name. Choose one.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if people.isEmpty {
                TextField("Full name or email address", text: $name)
                    .onSubmit(look)
            } else {
                List(people, selection: $chosen) { found in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(found.person.name).lineLimit(1)
                        Text("\(found.item.key.description) · \(found.item.summary)")
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(height: 180)
            }
            if let problem {
                Text(problem)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if looking != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) {
                    // Not only when the sheet is gone: an answer that comes while it closes must change nothing.
                    looking?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(people.isEmpty ? "Look Up" : "Show", action: look)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canLook)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onDisappear { looking?.cancel() }
    }

    private var canLook: Bool {
        looking == nil && (people.isEmpty ? !name.trimmingCharacters(in: .whitespaces).isEmpty : chosen != nil)
    }

    private func look() {
        guard canLook else { return }
        if let found = people.first(where: { $0.id == chosen }) { return show(found.person) }
        problem = nil
        looking = Task {
            let answer = await jira.find(name)
            guard !Task.isCancelled else { return }
            looking = nil
            switch answer {
            case .people(let found):
                if found.count == 1 { show(found[0].person) } else { people = found }
            case .nobody(let reason):
                problem = ["Tug found no work of this person. It needs their full name or their email address.", reason]
                    .compactMap(\.self).joined(separator: "\n")
            }
        }
    }

    private func show(_ person: JiraPerson) {
        jira.choose(person)
        dismiss()
    }
}
