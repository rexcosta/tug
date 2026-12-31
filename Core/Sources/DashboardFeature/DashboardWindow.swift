import AppKit
import Shared
import SwiftUI

extension DashboardStore {
    /// macOS saves the size and the place of the main window under it. The window is generic, so it can't hold it.
    public static let windowID = "dashboard"
}

/// Tug's main window: a card for each widget. It needs no tool, because each widget says what it misses.
public struct DashboardWindow<Buttons: ToolbarContent>: View {
    let dashboard: DashboardStore
    let openWindow: @MainActor (String) -> Void
    let buttons: Buttons

    /// `openWindow` gets the ID of a window. `buttons` are those of the features, and show before the one that refreshes.
    public init(
        dashboard: DashboardStore, openWindow: @escaping @MainActor (String) -> Void, @ToolbarContentBuilder buttons: () -> Buttons
    ) {
        self.dashboard = dashboard
        self.openWindow = openWindow
        self.buttons = buttons()
    }

    public var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16)], spacing: 16) {
                ForEach(dashboard.widgets, id: \.id) { card($0) }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Tug")
        .background { WindowWatcher(onVisibility: { dashboard.isVisible = $0 }, onFront: { dashboard.cameToFront() }) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in dashboard.cameToFront() }
        .onDisappear { dashboard.isVisible = false }
        .toolbar {
            buttons
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await dashboard.refresh() } } label: {
                    if dashboard.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(dashboard.isRefreshing)
                .help("Refresh (⌘R). While you can see this window, the widgets also refresh by themselves.")
            }
        }
    }

    private func card(_ widget: some DashboardWidget) -> AnyView {
        let id = widget.id
        return AnyView(WidgetCard(
            widget: widget, window: widget.windowID.map { WidgetWindow(id: $0, openWindow: openWindow) },
            isRefreshing: dashboard.isRefreshing(id), refresh: { Task { await dashboard.refresh(id) } }
        ))
    }
}
