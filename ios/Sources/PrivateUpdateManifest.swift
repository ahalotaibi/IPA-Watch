import Foundation

enum PrivateUpdateManifest {
    private struct Manifest: Decodable {
        let items: [Item]
        struct Item: Decodable {
            let assets: [Asset]
            let metadata: Metadata
        }
        struct Asset: Decodable {
            let kind: String
            let url: String
        }
        struct Metadata: Decodable {
            let bundle: String
            let build: String
            let kind: String
            enum CodingKeys: String, CodingKey {
                case bundle = "bundle-identifier"
                case build = "bundle-version"
                case kind
            }
        }
    }

    private static let maximumManifestSize = 32 * 1024

    static func httpsURL(_ value: String, fileType: String) -> URL? {
        guard value.utf8.count <= 2048,
              let parts = URLComponents(string: value), parts.scheme == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              let url = parts.url, url.pathExtension.lowercased() == fileType else { return nil }
        return url
    }

    static func candidate(data: Data, at manifestURL: URL, installedVersion: String, installedBuild: String,
                          currentBundle: String) -> SelfUpdate? {
        guard currentBundle == "org.ipawatch.app",
              data.count <= maximumManifestSize,
              let manifest = try? PropertyListDecoder().decode(Manifest.self, from: data),
              manifest.items.count == 1, let item = manifest.items.first,
              item.metadata.bundle == currentBundle, item.metadata.kind == "software",
              let build = Int(item.metadata.build), let installed = Int(installedBuild), build > installed,
              item.assets.count == 1, let ipa = item.assets.first, ipa.kind == "software-package",
              let packageURL = httpsURL(ipa.url, fileType: "ipa"),
              let verifiedURL = httpsURL(manifestURL.absoluteString, fileType: "plist"),
              packageURL.host?.lowercased() == verifiedURL.host?.lowercased(),
              (packageURL.port ?? 443) == (verifiedURL.port ?? 443),
              packageURL.deletingLastPathComponent().path == verifiedURL.deletingLastPathComponent().path,
              packageURL.lastPathComponent == "IPA-Watch-\(installedVersion)-build-\(build)-signed.ipa",
              let installURL = SelfUpdate.systemInstallLink(httpsManifest: verifiedURL.absoluteString) else { return nil }
        return SelfUpdate(version: installedVersion, build: build, page: verifiedURL,
                          assetURL: nil, installURL: installURL, isPrivateTest: true)
    }

    static func check(url: URL, installedVersion: String, installedBuild: String,
                      currentBundle: String) async throws -> SelfUpdate? {
        guard httpsURL(url.absoluteString, fileType: "plist") != nil else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.expectedContentLength <= Int64(maximumManifestSize) else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumManifestSize else { return nil }
            data.append(byte)
        }
        return candidate(data: data, at: url, installedVersion: installedVersion,
                         installedBuild: installedBuild, currentBundle: currentBundle)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
