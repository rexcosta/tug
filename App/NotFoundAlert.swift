import DashboardCore
import SwiftUI

extension View {
    /// The message for a PR or a repository that a reminder asked for, and that the dashboard doesn't have.
    func notFoundAlert(_ dashboard: DashboardStore) -> some View {
        modifier(NotFoundAlert(dashboard: dashboard))
    }
}

private struct NotFoundAlert: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Bindable var dashboard: DashboardStore

    func body(content: Content) -> some View {
        content
            .alert(
                "Can’t find \(dashboard.notFound?.name ?? "")",
                isPresented: Binding(get: { dashboard.notFound != nil }, set: { if !$0 { dashboard.notFound = nil } }),
                presenting: dashboard.notFound
            ) { subject in
                if let url = subject.url { Button("Open in Browser") { openURL(url) } }
                Button("OK", role: .cancel) {}
            } message: { subject in
                Text(subject.number == nil
                    ? "It isn’t among the repositories of \(subject.owner) that you can read. It may be archived or renamed."
                    : "It isn’t among the open PRs of \(subject.repo). It may be merged or closed.")
            }
    }
}
