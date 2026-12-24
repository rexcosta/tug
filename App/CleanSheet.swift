import DashboardCore
import SwiftUI

/// Asks before Tug deletes, and lists everything that goes.
struct CleanSheet: View {
    @Environment(CleanupStore.self) private var cleanup
    @Environment(\.dismiss) private var dismiss
    let plan: CleanupPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Delete \(fileSize(plan.bytes))?").font(.headline)
            Text("Tug deletes these for good. They don’t go to the Trash.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(plan.rows) { PlannedRow(row: $0) }
                .frame(height: 260)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                // Without the shortcut of a default button, because Return must not delete. The task goes on when the window closes.
                Button("Delete", role: .destructive) { Task { await cleanup.delete(plan) } }
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

/// A row of the list, with its whole note, because that says what to do first, such as "Quit the IDE first".
private struct PlannedRow: View {
    let row: CleanupRow

    var body: some View {
        if row.things.contains(where: { $0.url != nil }) {
            DisclosureGroup {
                ForEach(row.things) { thing in
                    HStack(spacing: 8) {
                        Text(thing.name.withTilde)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(thing.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        CleanupSize(bytes: thing.bytes)
                    }
                }
            } label: {
                label(count: row.things.count)
            }
        } else {
            label(count: nil)
        }
    }

    private func label(count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                Group {
                    if !row.note.isEmpty { Text(markdown: row.note) }
                    if let command = row.command { Text(markdown: "Runs `\(command)`.") }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let count { CleanupCount(count: count) }
            CleanupSize(bytes: row.bytes)
        }
        .padding(.vertical, 2)
    }
}
