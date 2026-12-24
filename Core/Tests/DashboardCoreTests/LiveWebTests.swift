import Foundation
import Testing
@testable import DashboardCore

/// Plays https://example.com for a real `URLSession`, by path. Each test has paths of its own, because they run at the same time.
private final class StubWebsite: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var recorded: [URLRequest] = []

    static func requests(to path: String) -> [URLRequest] { lock.withLock { recorded.filter { $0.url?.path() == path } } }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.lock.withLock { Self.recorded.append(request) }
        let url = request.url!
        switch url.path() {
        case "/moved":
            let target = URL(string: "http://example.com/new")!
            let response = HTTPURLResponse(url: url, statusCode: 301, httpVersion: nil, headerFields: ["Location": target.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        case "/bytes", "/bytes-with-length":
            let count = Int(url.query()!)!
            let headers = url.path() == "/bytes" ? [:] : ["Content-Length": String(count)]
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(repeating: 65, count: count))
        default:
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite struct LiveWebTests {
    private func makeWeb(limit: Int = 10_000) -> LiveWeb {
        let configuration = LiveWeb.configuration
        configuration.protocolClasses = [StubWebsite.self]
        return LiveWeb(configuration: configuration, limit: limit)
    }

    private func request(_ path: String) -> URLRequest { URLRequest(url: URL(string: "https://example.com\(path)")!) }

    @Test func nothingAboutThePersonIsSent() async throws {
        let configuration = LiveWeb.configuration
        #expect(configuration.httpCookieStorage == nil && configuration.urlCredentialStorage == nil && configuration.urlCache == nil)
        #expect(!configuration.httpShouldSetCookies && configuration.timeoutIntervalForResource == 30)

        _ = try await makeWeb().fetch(request("/plain"))
        let sent = try #require(StubWebsite.requests(to: "/plain").first)
        #expect(sent.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Tug") == true)
        #expect(sent.value(forHTTPHeaderField: "Accept-Language") == "*")
    }

    @Test func aRedirectToHTTPStaysOnHTTPS() async throws {
        let (_, response) = try await makeWeb().fetch(request("/moved"))
        #expect(response.statusCode == 200 && response.url?.absoluteString == "https://example.com/new")
        #expect(StubWebsite.requests(to: "/new").map(\.url?.absoluteString) == ["https://example.com/new"])
    }

    @Test(arguments: ["/bytes", "/bytes-with-length"])
    func aLargeAnswerIsStopped(path: String) async throws {
        let web = makeWeb(limit: 1_000)
        #expect(try await web.fetch(request("\(path)?1000")).0.count == 1_000)
        await #expect(throws: NewsError.tooLarge) { try await web.fetch(request("\(path)?1001")) }
    }
}
