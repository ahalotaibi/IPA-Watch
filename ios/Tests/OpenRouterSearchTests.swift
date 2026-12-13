import XCTest
@testable import IPAWatch

final class OpenRouterSearchTests: XCTestCase {
    func testConnectionUsesOfficialHostAndNoAppData() async throws {
        let client = makeClient()
        try await client.testConnection(key: "fake-key")
    }

    func testSelectionUsesOnlyKnownPublicGitHubEvidence() async throws {
        let evidence = [URL(string: "https://github.com/Owner/Repo")!,
                        URL(string: "https://example.com/private?secret=fixture")!]
        let selected = try await makeClient().suggest(name: "Example", bundleID: "com.example.app",
                                                      evidence: evidence, key: "fake-key")
        XCTAssertEqual(selected.map(\.absoluteString), ["https://github.com/owner/repo"])
    }

    func testNeverUsesInventedLink() async throws {
        let evidence = [URL(string: "https://github.com/Owner/Repo")!]
        let selected = try await makeClient().suggest(name: "Invented", bundleID: "com.example.app",
                                                       evidence: evidence, key: "fake-key")
        XCTAssertTrue(selected.isEmpty)
    }

    private func makeClient() -> OpenRouterSearch {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OpenRouterFixture.self]
        return OpenRouterSearch(session: URLSession(configuration: configuration))
    }
}

private final class OpenRouterFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-key")
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: 4096)
                guard count > 0 else { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "openrouter/free")
        XCTAssertNil(body?["plugins"])
        let message = (body?["messages"] as? [[String: String]])?.last?["content"] ?? ""
        XCTAssertFalse(message.contains("private?"))
        XCTAssertFalse(message.contains("fake-key"))
        let answer: String
        if message.hasPrefix("Name:") {
            XCTAssertTrue(message.contains("https://github.com/owner/repo"))
            answer = message.contains("Invented") ? "https://example.com/invented" : "1"
        } else {
            XCTAssertEqual(message, "Reply with OK.")
            answer = "OK"
        }
        let payload = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": answer]]]])
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
