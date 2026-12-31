import EmulatorsFeature
import NewsFeature
import Shared

extension Features {
    /// The widgets of the dashboard, in the order in which they show. A new one needs only its type in the folder of its feature, and a line here.
    var widgets: [any DashboardWidget] {
        [
            UnreadNewsWidget(news: news),
            DevicesWidget(emulators: emulators),
        ]
    }
}
