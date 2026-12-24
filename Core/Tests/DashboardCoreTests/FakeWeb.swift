import Foundation
@testable import DashboardCore

/// Answers in place of websites, by address, and records what was asked. An address without an answer is no website.
final class FakeWeb: WebFetcher, @unchecked Sendable {
    struct Answer: Sendable {
        var status = 200
        var body = Data()
        var headers: [String: String] = [:]
        /// Where the redirects end.
        var movedTo: String?
    }

    private let lock = NSLock()
    private var answers: [String: @Sendable () async throws -> Answer] = [:]
    private var recorded: [URLRequest] = []

    var requests: [URLRequest] { lock.withLock { recorded } }

    func answer(_ address: String, _ answer: @escaping @Sendable () async throws -> Answer) {
        lock.withLock { answers[address] = answer }
    }

    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let answer = lock.withLock {
            recorded.append(request)
            return answers[url.absoluteString]
        }
        guard let answer = try await answer?() else { throw URLError(.cannotFindHost) }
        let end = answer.movedTo.flatMap { URL(string: $0) } ?? url
        return (answer.body, HTTPURLResponse(url: end, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
    }
}
