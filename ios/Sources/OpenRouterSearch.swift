import Foundation
import Security

enum PersonalAIKey {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "org.ipawatch.app.openrouter",
        kSecAttrAccount as String: "api-key"
    ]

    static func load() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String?) -> Bool {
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
    static let model = "openrouter/free"
    private static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    enum Failure: String, Error {
        case key = "openrouter-key-invalid"
        case unavailable = "openrouter-unavailable"
        case limited = "ai-limited"
    }

    struct Message: Encodable {
        let role: String
        let content: String
    }

    private struct Body: Encodable {
        let model = OpenRouterSearch.model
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

    let session: URLSession

    init(session: URLSession = URLSession(configuration: .ephemeral)) { self.session = session }

    static func cleanKey(_ input: String) -> String? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 512,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return key
    }

    func testConnection(key: String) async throws {
        _ = try await completion([Message(role: "user", content: "Reply with OK.")], key: key)
    }

    func suggest(name: String, bundleID: String, evidence: [URL], key: String) async throws -> [URL] {
        var options: [URL] = []
        for url in evidence {
            guard let repo = repository(url.absoluteString), let canonical = URL(string: "https://github.com/" + repo),
                  !options.contains(canonical) else { continue }
            options.append(canonical)
            if options.count == 8 { break }
        }
        guard !options.isEmpty else { return [] }
        let choices = options.enumerated().map { "\($0.offset + 1). \($0.element.absoluteString)" }.joined(separator: "\n")
        let answer = try await completion([
            Message(role: "system", content: "Select at most one likely matching repository from the provided list. Reply with its number only, or 0 if unsure. Never invent a URL."),
            Message(role: "user", content: "Name: \(String(name.prefix(120)))\nBundle ID: \(String(bundleID.prefix(180)))\n\(choices)")
        ], key: key)
        guard let position = Int(answer), (1...options.count).contains(position) else { return [] }
        return [options[position - 1]]
    }

    private func completion(_ messages: [Message], key: String) async throws -> String {
        guard let key = Self.cleanKey(key) else { throw Failure.key }
        var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(messages: messages))
        guard let (data, response) = try? await session.data(for: request, delegate: NoRedirect()),
              let http = response as? HTTPURLResponse, http.url == Self.endpoint else { throw Failure.unavailable }
        if http.statusCode == 401 || http.statusCode == 403 { throw Failure.key }
        if http.statusCode == 429 { throw Failure.limited }
        guard http.statusCode == 200, data.count < 32_768,
              let content = try? JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content,
              !content.isEmpty else { throw Failure.unavailable }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
