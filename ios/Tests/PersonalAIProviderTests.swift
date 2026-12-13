import XCTest
import Security
@testable import IPAWatch

final class PersonalAIProviderTests: XCTestCase {
    func testOnlyApprovedHostedModelsAreAccepted() {
        XCTAssertEqual(PersonalAIRoute(provider: .gemini)?.model, "gemini-3.5-flash-lite")
        XCTAssertEqual(PersonalAIRoute(provider: .groq, model: "openai/gpt-oss-120b")?.model, "openai/gpt-oss-120b")
        XCTAssertNil(PersonalAIRoute(provider: .openRouter, model: "paid/model"))
        XCTAssertNil(PersonalAIRoute(provider: .gemini, model: "gemini-pro"))
        XCTAssertNil(PersonalAIRoute(provider: .groq, model: "unknown/model"))
    }

    func testCustomURLRejectsCredentialAndRedirectTricksAndIsolatesKeychainItems() throws {
        let corrupt = ["http://example.org/v1", "https://test@example.org/v1", "https://example.org/v1?key=abc",
                       "https://example.org/v1#fragment", "https://example.org/../v1", "https://example.org/%2fpath"]
        for url in corrupt { XCTAssertNil(PersonalAIRoute(provider: .custom, model: "example", base: url), url) }
        let custom = try XCTUnwrap(PersonalAIRoute(provider: .custom, model: "example", base: "https://example.org/v1"))
        let changed = try XCTUnwrap(PersonalAIRoute(provider: .custom, model: "example", base: "https://second.example.org/v1"))
        XCTAssertEqual(custom.endpoint.absoluteString, "https://example.org/v1/chat/completions")
        let services = PersonalAIProvider.allCases.compactMap { provider in
            PersonalAIRoute(provider: provider, model: provider == .custom ? "example" : "", base: "https://example.org/v1")
        }.map { PersonalAIKey.item($0)[kSecAttrService as String] as? String }
        XCTAssertEqual(Set(services).count, 4)
        XCTAssertNotEqual(PersonalAIKey.item(custom)[kSecAttrService as String] as? String,
                          PersonalAIKey.item(changed)[kSecAttrService as String] as? String)
    }

    func testRefusesRequestsWithoutMatchingConfirmation() async throws {
        let original = try XCTUnwrap(PersonalAIRoute(provider: .custom, model: "example", base: "https://example.org/v1"))
        for route in [PersonalAIRoute(provider: .gemini)!, PersonalAIRoute(provider: .groq)!,
                      PersonalAIRoute(provider: .custom, model: "example", base: "https://second.example.org/v1")!] {
            do {
                try await client(route).testConnection(key: "fake-key", confirmedRoute: original)
                XCTFail("Unexpected request without matching approval")
            } catch let failure as OpenRouterSearch.Failure {
                XCTAssertEqual(failure, .consent)
            }
        }
    }

    func testGeminiRoutingAndHeader() async throws {
        let route = try XCTUnwrap(PersonalAIRoute(provider: .gemini))
        try await client(route).testConnection(key: "fake-key", confirmedRoute: route)
    }

    func testGroqLimitDoesNotFallBack() async throws {
        let route = try XCTUnwrap(PersonalAIRoute(provider: .groq, model: "openai/gpt-oss-120b"))
        do {
            try await client(route).testConnection(key: "fake-key", confirmedRoute: route)
            XCTFail("Expected rate limit")
        } catch let failure as OpenRouterSearch.Failure {
            XCTAssertEqual(failure, .limited)
        }
    }

    func testCustomAllowsOmittingKeyAndNeverFollowsRedirect() async throws {
        let route = try XCTUnwrap(PersonalAIRoute(provider: .custom, model: "example", base: "https://example.org/v1"))
        try await client(route).testConnection(key: "", confirmedRoute: route)
        let url = URL(string: "https://other.example.org")!
        let response = HTTPURLResponse(url: route.endpoint, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: route.endpoint)
        OpenRouterSearch.NoRedirect().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                                  newRequest: URLRequest(url: url)) { XCTAssertNil($0) }
        task.cancel()
        session.invalidateAndCancel()
    }

    private func client(_ route: PersonalAIRoute) -> OpenRouterSearch {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PersonalAIFixture.self]
        return OpenRouterSearch(session: URLSession(configuration: configuration), route: route)
    }
}

private final class PersonalAIFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertNil(request.url?.query)
        XCTAssertEqual(request.httpMethod, "POST")
        var bytes = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: 4096)
                guard count > 0 else { break }
                bytes.append(contentsOf: buffer.prefix(count))
            }
        }
        let body = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
        for forbidden in ["tools", "plugins", "tool_choice"] { XCTAssertNil(body?[forbidden]) }
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("fake-key"))
        var status = 200
        var payload = #"{"choices":[{"message":{"content":"OK"}}]}"#
        switch host {
        case "generativelanguage.googleapis.com":
            XCTAssertEqual(request.url?.path, "/v1beta/models/gemini-3.5-flash-lite:generateContent")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "fake-key")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let contents = body?["contents"] as? [[String: Any]]
            XCTAssertEqual((contents?.first?["parts"] as? [[String: String]])?.first?["text"], "Reply with OK.")
            payload = #"{"candidates":[{"content":{"parts":[{"text":"OK"}]}}]}"#
        case "api.groq.com":
            XCTAssertEqual(request.url?.path, "/openai/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-key")
            XCTAssertNil(request.value(forHTTPHeaderField: "x-goog-api-key"))
            XCTAssertEqual(body?["model"] as? String, "openai/gpt-oss-120b")
            status = 429
        case "example.org":
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "x-goog-api-key"))
            XCTAssertEqual(body?["model"] as? String, "example")
        default:
            XCTFail("Unexpected host")
            status = 400
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
