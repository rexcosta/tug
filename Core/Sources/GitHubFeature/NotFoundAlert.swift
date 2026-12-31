import Shared
import SwiftUI

extension View {
    /// The message for a PR or a repository that a reminder or a widget asked for, and that `github` doesn't have.
    func notFoundAlert(_ github: GitHubStore) -> some View {
        modifier(NotFoundAlert(github: github))
    }
}

private struct NotFoundAlert: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Bindable var github: GitHubStore

    func body(content: Content) -> some View {
        content
            .alert(
                "Can’t find \(github.notFound?.name ?? "")",
                isPresented: Binding(get: { github.notFound != nil }, set: { if !$0 { github.notFound = nil } }),
                presenting: github.notFound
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
