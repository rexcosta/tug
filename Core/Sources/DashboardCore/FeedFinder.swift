import Foundation

/// A feed that a web page announces.
public struct FoundFeed: Hashable, Identifiable, Sendable {
    /// Many websites give their feeds none.
    public var title: String?
    public var url: URL

    public var id: URL { url }
}

/// Gets from what the person pastes to the address of a feed.
enum FeedFinder {
    /// The address in the text, completed to `https://…`. Nil when the text is no address of a website.
    static func address(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Links for apps that read feeds: "feed://example.com/rss" and "feed:https://example.com/rss".
        if text.lowercased().hasPrefix("feed:") {
            let rest = String(text.dropFirst("feed:".count))
            text = rest.hasPrefix("//") ? "https:\(rest)" : rest
        }
        // Without this check, "example.com:8443" would be an address with the scheme "example.com".
        return URL(string: text.contains("://") ? text : "https://\(text)").flatMap(secured)
    }

    /// The feeds in the `link` tags of a page, each once. `page` completes relative addresses.
    static func feeds(in html: String, from page: URL) -> [FoundFeed] {
        var found: [FoundFeed] = []
        for case .tag("link", false, let attributes) in pieces(of: html) {
            let values = values(of: attributes)
            let type = values["type"]?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
            guard let type, ["application/rss+xml", "application/atom+xml"].contains(type),
                let relations = values["rel"]?.lowercased().split(whereSeparator: \.isWhitespace), relations.contains("alternate"),
                let href = values["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                let url = URL(string: href, relativeTo: page).flatMap(secured), !found.contains(where: { $0.url == url })
            else { continue }
            let title = oneLine(values["title"] ?? "")
            found.append(FoundFeed(title: title.isEmpty ? nil : title, url: url))
        }
        return found
    }

    /// The same address over `https` and without a login. Nil for anything but a website.
    static func secured(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true), let scheme = parts.scheme?.lowercased(),
            ["http", "https"].contains(scheme), parts.host?.isEmpty == false
        else { return nil }
        parts.scheme = "https"
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    /// The attributes of a tag by name, in lower case. As in a browser, the first one counts when a name is there twice.
    private static func values(of attributes: Substring) -> [String: String] {
        // The value is optional, so that a name without one is read as a whole. The search would start again at each of its letters
        // otherwise, and a page with a very long word in a tag could make Tug hang.
        let attribute = /([a-zA-Z][-a-zA-Z0-9:]*+)(?:\s*+=\s*+(?:"([^"]*+)"|'([^']*+)'|([^\s"'>]++)))?+/
        return attributes.matches(of: attribute).reduce(into: [:]) { values, match in
            let name = match.1.lowercased()
            if values[name] == nil { values[name] = decodingEntities(String(match.2 ?? match.3 ?? match.4 ?? "")) }
        }
    }
}
