import Foundation
import Security

enum PersonalAIProvider: String, CaseIterable {
    case openRouter, gemini, groq, custom

    static let preference = "ipa-watch-ai-provider"
    static let groqModelPreference = "ipa-watch-groq-model"
    static let customBasePreference = "ipa-watch-custom-ai-base"
    static let customModelPreference = "ipa-watch-custom-ai-model"

    var title: String {
        switch self {
        case .openRouter: "OpenRouter"
        case .gemini: "Google AI Studio (Gemini)"
        case .groq: "Groq"
        case .custom: "Custom"
        }
    }

    var models: [String] {
        switch self {
        case .openRouter: ["openrouter/free"]
        case .gemini: ["gemini-3.5-flash-lite"]
        case .groq: ["openai/gpt-oss-20b", "openai/gpt-oss-120b"]
        case .custom: []
        }
    }
}

struct PersonalAIRoute: Equatable {
    let provider: PersonalAIProvider
    let endpoint: URL
    let model: String

    var origin: String { endpoint.host! + (endpoint.port.map { ":\($0)" } ?? "") }
    var requiresConfirmation: Bool { provider != .openRouter }

    init?(provider: PersonalAIProvider, model: String = "", base: String = "") {
        let endpoint: URL
        let selected = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider == .custom {
            guard var parts = URLComponents(string: base.trimmingCharacters(in: .whitespacesAndNewlines)),
                  parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(),
                  !host.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
                  parts.port.map({ (1...65535).contains($0) }) ?? true,
                  parts.percentEncodedPath.range(of: #"^(/[A-Za-z0-9._~-]+)*/?$"#, options: .regularExpression) != nil,
                  !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
                  selected.range(of: #"^[A-Za-z0-9][A-Za-z0-9_./:-]{0,159}$"#, options: .regularExpression) != nil
            else { return nil }
            parts.host = host
            parts.scheme = "https"
            if parts.port == 443 { parts.port = nil }
            parts.path = "/" + (parts.path.split(separator: "/").map(String.init) + ["chat", "completions"]).joined(separator: "/")
            guard let url = parts.url else { return nil }
            endpoint = url
            self.model = selected
        } else {
            guard let fallback = provider.models.first,
                  selected.isEmpty || provider.models.contains(selected) else { return nil }
            self.model = selected.isEmpty ? fallback : selected
            switch provider {
            case .openRouter: endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
            case .gemini: endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(self.model):generateContent")!
            case .groq: endpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
            case .custom: return nil
            }
        }
        self.provider = provider
        self.endpoint = endpoint
    }

    static func load(defaults: UserDefaults) -> PersonalAIRoute? {
        let provider = PersonalAIProvider(rawValue: defaults.string(forKey: PersonalAIProvider.preference) ?? "") ?? .openRouter
        let model = provider == .groq ? defaults.string(forKey: PersonalAIProvider.groqModelPreference) :
            provider == .custom ? defaults.string(forKey: PersonalAIProvider.customModelPreference) : nil
        return PersonalAIRoute(provider: provider, model: model ?? "",
                              base: defaults.string(forKey: PersonalAIProvider.customBasePreference) ?? "")
    }
}

enum PersonalAIKey {
    #if DEBUG
    private static let fixtureLock = NSLock()
    private static var fixtureKeys: [String: String] = [:]

    private static func fixtureID(_ route: PersonalAIRoute) -> String? {
        ProcessInfo.processInfo.environment["IPAWATCH_AI_UI_FIXTURE"].map { $0 + ":" + service(for: route) }
    }
    #endif

    private static func service(for route: PersonalAIRoute) -> String {
        route.provider == .openRouter ? "org.ipawatch.app.openrouter" :
            "org.ipawatch.app.ai." + route.provider.rawValue + (route.provider == .custom ? "." + route.origin : "")
    }

    static func item(_ route: PersonalAIRoute) -> [String: Any] {
        return [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service(for: route),
        kSecAttrAccount as String: "api-key"
    ] }

    static func load(_ route: PersonalAIRoute = PersonalAIRoute(provider: .openRouter)!) -> String? {
        #if DEBUG
        if let id = fixtureID(route) {
            fixtureLock.lock()
            defer { fixtureLock.unlock() }
            return fixtureKeys[id]
        }
        #endif
        var query = item(route)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String?, for route: PersonalAIRoute = PersonalAIRoute(provider: .openRouter)!) -> Bool {
        #if DEBUG
        if let id = fixtureID(route) {
            fixtureLock.lock()
            defer { fixtureLock.unlock() }
            fixtureKeys[id] = key
            return true
        }
        #endif
        let item = item(route)
        guard let key else {
            let status = SecItemDelete(item as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let update = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var attributes = item.merging(update) { _, value in value }
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
}

struct OpenRouterSearch {
    static let enabledKey = "ipa-watch-openrouter-enabled"
    enum Failure: String, Error {
        case key = "openrouter-key-invalid"
        case unavailable = "openrouter-unavailable"
        case limited = "ai-limited"
        case consent = "personal-ai-confirm-required"
        case configuration = "personal-ai-invalid"
        case geminiKey = "gemini-key-invalid"
        case geminiUnavailable = "gemini-unavailable"
    }

    struct Message: Encodable {
        let role: String
        let content: String
    }

    private struct Body: Encodable {
        let model: String
        let max_tokens = 64
        let messages: [Message]
    }

    private struct Reply: Decodable {
        struct Choice: Decodable {
            struct Content: Decodable { let content: String? }
            let message: Content
        }
        let choices: [Choice]
    }

    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private struct GeminiContent: Codable {
        struct Part: Codable { let text: String? }
        let parts: [Part]
    }
    private struct GeminiBody: Encodable {
        struct GenerationConfig: Encodable { let maxOutputTokens = 64 }
        let contents: [GeminiContent]
        let generationConfig = GenerationConfig()
    }
    private struct GeminiReply: Decodable {
        struct Candidate: Decodable { let content: GeminiContent? }
        let candidates: [Candidate]
    }

    let session: URLSession
    let route: PersonalAIRoute

    init(session: URLSession = URLSession(configuration: .ephemeral),
         route: PersonalAIRoute = PersonalAIRoute(provider: .openRouter)!) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["IPAWATCH_AI_UI_FIXTURE"] != nil {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PersonalAIUIFixtureProtocol.self]
            self.session = URLSession(configuration: configuration)
        } else {
            self.session = session
        }
        #else
        self.session = session
        #endif
        self.route = route
    }

    static func cleanKey(_ input: String) -> String? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 512,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return key
    }

    func testConnection(key: String, confirmedRoute: PersonalAIRoute? = nil) async throws {
        _ = try await completion([Message(role: "user", content: "Reply with OK.")], key: key, confirmedRoute: confirmedRoute)
    }

    func suggest(name: String, bundleID: String, evidence: [URL], key: String, confirmedRoute: PersonalAIRoute? = nil) async throws -> [URL] {
        var options: [URL] = []
        for url in evidence {
            guard let repo = repository(url.absoluteString), let canonical = URL(string: "https://github.com/" + repo),
                  !options.contains(canonical) else { continue }
            options.append(canonical)
            if options.count == 8 { break }
        }
        guard !options.isEmpty else { return [] }
        let choices = options.enumerated().map { "\($0.offset + 1). \($0.element.absoluteString)" }.joined(separator: "\n")
        let identity = bundleID.isEmpty ? "" : "\nBundle ID: \(String(bundleID.prefix(180)))"
        let answer = try await completion([
            Message(role: "system", content: "Select at most one likely matching repository from the provided list. Reply with its number only, or 0 if unsure. Never invent a URL."),
            Message(role: "user", content: "Name: \(String(name.prefix(120)))\(identity)\n\(choices)")
        ], key: key, confirmedRoute: confirmedRoute)
        guard let position = Int(answer), (1...options.count).contains(position) else { return [] }
        return [options[position - 1]]
    }

    private func completion(_ messages: [Message], key: String, confirmedRoute: PersonalAIRoute?) async throws -> String {
        let gemini = route.provider == .gemini
        if route.requiresConfirmation && route != confirmedRoute { throw Failure.consent }
        let keyError: Failure = gemini ? .geminiKey : .key
        let unavailable: Failure = gemini ? .geminiUnavailable : .unavailable
        guard let key = Self.cleanKey(key) ?? (route.provider == .custom && key.isEmpty ? "" : nil) else { throw keyError }
        let endpoint = route.endpoint
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if gemini {
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let contents = GeminiContent(parts: messages.map { .init(text: $0.content) })
            request.httpBody = try JSONEncoder().encode(GeminiBody(contents: [contents]))
        } else {
            if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
            request.httpBody = try JSONEncoder().encode(Body(model: route.model, messages: messages))
        }
        guard let (data, response) = try? await session.data(for: request, delegate: NoRedirect()),
              let http = response as? HTTPURLResponse, http.url == endpoint else { throw unavailable }
        if http.statusCode == 401 || http.statusCode == 403 { throw keyError }
        if http.statusCode == 429 { throw Failure.limited }
        guard http.statusCode == 200, data.count < 32_768 else { throw unavailable }
        let content: String?
        if gemini {
            content = (try? JSONDecoder().decode(GeminiReply.self, from: data))?
                .candidates.first?.content?.parts.compactMap(\.text).joined()
        } else {
            content = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first?.message.content
        }
        guard let answer = content?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else { throw unavailable }
        return answer
    }
}


#if DEBUG
private final class PersonalAIUIFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.host == "openrouter.ai",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key",
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"message":{"content":"OK"}}]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
#endif
