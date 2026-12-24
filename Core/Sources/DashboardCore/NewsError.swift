/// Why a website gave no news.
public enum NewsError: Error, Hashable, Sendable {
    case notAnAddress
    case offline
    case noWebsite
    /// The website closed the connection, or the Mac lost it. macOS doesn't say which.
    case connectionLost
    case timedOut
    /// With the status of the answer, as the two below.
    case refused(Int)
    case gone(Int)
    case tooManyRequests
    case websiteError(Int)
    case tooLarge
    /// There was a feed, or there should be one.
    case notAFeed
    /// The person gave the address of a page, and it announces no feed.
    case noFeedFound
    case brokenFeed(line: Int)
    /// Anything else, in the words of macOS.
    case failed(String)

    /// For the person.
    public var message: String {
        switch self {
        case .notAnAddress: "This isn’t the address of a website."
        case .offline: "This Mac has no internet connection."
        case .noWebsite: "There is no website at this address."
        case .connectionLost: "The connection to the website was lost."
        case .timedOut: "The website didn’t answer in time."
        case .refused(let status): "The website refused (\(status)). It may need a login, or not allow apps."
        case .gone(let status): "The website has nothing at this address (\(status))."
        case .tooManyRequests: "The website got too many requests. Try again later."
        case .websiteError(let status): "The website has a problem (\(status))."
        case .tooLarge: "The answer is too large for a feed."
        case .notAFeed: "There is no feed at this address."
        case .noFeedFound: "Tug found no feed on this page. Look on the website for a link named “RSS” or “Feed”, and paste its address."
        case .brokenFeed(let line): "The feed has an error in its XML, on line \(line)."
        case .failed(let reason): reason
        }
    }
}
