import Shared

extension ActionTarget {
    static func news(_ item: NewsItem) -> ActionTarget {
        ActionTarget(kind: .news, folder: .news) { _ in
            [
                .newsTitle: item.title, .newsURL: item.page.absoluteString, .newsSource: item.source,
                .newsText: String(item.text.prefix(PromptText.limit)),
            ]
        }
    }
}
