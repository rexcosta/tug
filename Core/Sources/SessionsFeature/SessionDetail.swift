import Shared
import SwiftUI

/// The right side: the selected session, and the way to it.
struct SessionDetail: View {
    @Environment(SessionStore.self) private var sessions

    var body: some View {
        if let session = sessions.selected {
            // "today" stays right while the window is open.
            TimelineView(.everyMinute) { time in
                ScrollView {
                    SessionInside(session: session, now: time.date)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // Another session starts at the top, and nothing of it is copied yet.
            .id(session.id)
        }
    }
}

private struct SessionInside: View {
    @Environment(\.calendar) private var calendar
    @Environment(SessionStore.self) private var sessions
    let session: ClaudeSession
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                Text(line).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                // Above the button: its length changes with each step, and a button must not move away from the pointer.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    GroupMark(group: session.group)
                    Text(sessions.words(of: session))
                }
                if let place = session.place {
                    Button { sessions.show(session) {} } label: { Label(place.showTitle, systemImage: "macwindow") }
                        .controlSize(.large)
                        .keyboardShortcut("o")
                        .help("\(place.showTitle) (⌘O)")
                    // Only Terminal needs the permission.
                    if sessions.isNotAllowed, place.tab != nil { NotAllowed() }
                }
                if let id = session.backgroundID {
                    Text("This is a background session. To see it, run this in Terminal:").foregroundStyle(.secondary)
                    CommandRow(command: "claude attach \(id)").frame(maxWidth: 420)
                }
            }
            HStack(spacing: 10) {
                Text("Folder").foregroundStyle(.secondary)
                Text(session.shownFolder).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(session.folder)
                Button("Show in Finder") { session.showFolder() }.controlSize(.small)
            }
            StepsBox(session: session, now: now)
        }
    }

    /// "app-ios · started today at 10:42"
    private var line: String {
        [session.project, session.startedAt.map { "started \(startedText($0, now: now, calendar: calendar))" }].compactMap(\.self).joined(separator: " · ")
    }
}

/// After the person didn't let Tug control Terminal.
private struct NotAllowed: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(SessionStore.notAllowed, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) { Text("Open System Settings") }
                .buttonStyle(.bordered)
        }
    }
}
