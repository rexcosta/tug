import AppKit
import Shared
import SwiftUI

/// The Firebase projects of the person, and the crashes of the selected one. It needs no GitHub, so it works while the dashboard
/// shows the setup steps.
public struct FirebaseWindow: View {
    public static let id = "firebase"

    let firebase: FirebaseStore

    public init(firebase: FirebaseStore) { self.firebase = firebase }

    public var body: some View {
        Group {
            if let problem = firebase.setupProblem {
                FirebaseSetupView(problem: problem)
            } else {
                NavigationSplitView {
                    ProjectList()
                        .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 340)
                } detail: {
                    ProjectDetail()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(firebase.selectedProject?.title ?? "Firebase")
        .navigationSubtitle(firebase.dashboard.map { "Updated \(clockTime($0.readAt))" } ?? "")
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(firebase)
        .task(id: firebase.readTrigger) { await firebase.read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await firebase.recheckSetup() }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { firebase.refresh() } label: {
                    if firebase.isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(firebase.isReading || firebase.setupProblem != nil)
                .help("Refresh (⌘R)")
            }
        }
        .environment(firebase)
    }
}

// MARK: - Projects

private struct ProjectList: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        @Bindable var firebase = firebase

        List(selection: $firebase.selectedProjectID) {
            if let projects = firebase.projects, !projects.isEmpty {
                Section("Projects") {
                    ForEach(projects) { ProjectRow(project: $0) }
                }
            }
        }
        .overlay {
            if firebase.projects == nil, firebase.projectsProblem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // When there is nothing else to show, `NoProject` says it.
            if firebase.projects != nil || firebase.selectedProjectID != nil, let problem = firebase.projectsProblem {
                RefreshErrorBar(message: problem, lastGood: nil)
            }
        }
    }
}

private struct ProjectRow: View {
    let project: Firebase.Project

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(project.title)
            if project.title != project.id {
                Text(project.id).font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .help(project.id)
        .contextMenu { OpenProjectButton(project: project) }
    }
}

/// Opens the page of the project's crashes on the website of Firebase.
struct OpenProjectButton: View {
    let project: Firebase.Project?

    var body: some View {
        Button("Open Project in Browser") {
            if let id = project?.id, let url = URL(string: "https://console.firebase.google.com/project/\(id)/crashlytics") {
                NSWorkspace.shared.open(url)
            }
        }
        .disabled(project == nil)
    }
}

// MARK: - The selected project

/// The crashes of the project, or why there are none to show.
private struct ProjectDetail: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        if firebase.selectedProjectID == nil {
            NoProject()
        } else if let apps = firebase.apps {
            if apps.isEmpty {
                ContentUnavailableView("No Apps", systemImage: "app.dashed", description: Text("This project has no apps."))
            } else if firebase.needsPermission {
                PermissionQuestion()
            } else {
                NavigationStack(path: path) {
                    CrashDashboardView()
                        .navigationDestination(for: Firebase.CrashIssue.ID.self) { _ in
                            if let issue = firebase.openIssue { CrashIssueView(issue: issue).id(issue.id) }
                        }
                }
            }
        } else if let problem = firebase.appsProblem {
            FirebaseProblem(title: "Can’t Read the Apps", problem: problem)
        } else {
            ProgressView("Reading the apps…")
        }
    }

    /// Only IDs, so that new numbers of the open issue don't open it again.
    private var path: Binding<[Firebase.CrashIssue.ID]> {
        Binding(get: { firebase.openIssue.map { [$0.id] } ?? [] }, set: { if $0.isEmpty { firebase.openIssue = nil } })
    }
}

/// Nothing is selected, or there is nothing to select.
private struct NoProject: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        if let projects = firebase.projects {
            if projects.isEmpty {
                ContentUnavailableView {
                    Label("No Projects", systemImage: "flame")
                } description: {
                    Text("""
                        This Google account can’t see any Firebase project. \
                        To use another one, run “firebase logout” in Terminal, and refresh.
                        """)
                }
            } else {
                ContentUnavailableView("No Project Selected", systemImage: "flame", description: Text("Select a project to see its crashes."))
            }
        } else if let problem = firebase.projectsProblem {
            FirebaseProblem(title: "Can’t Read the Projects", problem: problem)
        } else {
            Color.clear
        }
    }
}

/// The first read of a project can change something in it, so the person decides.
private struct PermissionQuestion: View {
    @Environment(FirebaseStore.self) private var firebase

    var body: some View {
        ContentUnavailableView {
            Label("Read the Crashes of This Project?", systemImage: "flame")
        } description: {
            Text("""
                The firebase tool reads them through Google’s Crashlytics API. If that is off in this project, the tool turns it on. \
                Tug changes nothing else in Firebase, and asks only once for each project. The first time can take a minute.
                """)
        } actions: {
            Button("Read Crashes") { firebase.allowReading() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Why something couldn't be read, when there is nothing from before to show.
struct FirebaseProblem: View {
    @Environment(FirebaseStore.self) private var firebase
    let title: String
    let problem: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(problem).textSelection(.enabled)
        } actions: {
            Button("Try Again") { firebase.refresh() }.disabled(firebase.isReading)
        }
    }
}
