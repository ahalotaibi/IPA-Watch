import Foundation

struct SelfUpdate: Equatable {
    let version: String
    let build: Int
    let page: URL
    let assetURL: URL?
    let installURL: URL?
    var isPrivateTest = false
    var id: String { "\(version)-\(build)" }

    static let endpoint = URL(string: "https://api.github.com/repos/ahalotaibi/IPA-Watch/releases/latest")!
    private static let releases = "https://github.com/ahalotaibi/IPA-Watch/releases/"

    private struct PublicRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    private static func parts(_ value: String) -> [Int]? {
        let items = value.split(separator: ".", omittingEmptySubsequences: false)
        guard items.count == 3,
              items.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy({ (48...57).contains($0) }) }) else { return nil }
        let numbers = items.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    static func available(in data: Data, installedVersion: String, installedBuild: String) throws -> SelfUpdate? {
        let release = try JSONDecoder().decode(PublicRelease.self, from: data)
        guard !release.draft, !release.prerelease,
              let current = parts(installedVersion), let installed = Int(installedBuild), installed >= 0 else { return nil }
        let tag = release.tag_name
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let newer = parts(version), !newer.lexicographicallyPrecedes(current) else { return nil }
        let prefix = "IPA-Watch-\(version)-build-"
        let downloadRoot = releases + "download/\(tag)/"
        let trustedAssets = Set(release.assets.compactMap { asset -> String? in
            asset.browser_download_url == downloadRoot + asset.name ? asset.name : nil
        })
        let suffix = "-unsigned.ipa"
        let manifestSuffix = "-install.plist"
        let builds = trustedAssets.compactMap { name -> Int? in
            guard name.hasPrefix(prefix) else { return nil }
            let ending: String
            if name.hasSuffix(suffix) { ending = suffix }
            else if name.hasSuffix(manifestSuffix) { ending = manifestSuffix }
            else { return nil }
            let number = name.dropFirst(prefix.count).dropLast(ending.count)
            guard !number.isEmpty, number.utf8.allSatisfy({ (48...57).contains($0) }),
                  let build = Int(number), build > 0, String(build) == number else { return nil }
            if ending == manifestSuffix, !trustedAssets.contains(prefix + String(build) + "-signed.ipa") {
                return nil
            }
            return build
        }
        guard let highest = builds.max(), newer != current || highest > installed,
              let page = URL(string: releases + "tag/" + tag) else { return nil }
        let stem = prefix + String(highest)
        let unsignedAsset = stem + suffix
        let manifest = stem + manifestSuffix
        let assetURL = trustedAssets.contains(unsignedAsset) ? URL(string: downloadRoot + unsignedAsset) : nil
        let installURL = trustedAssets.contains(manifest) && trustedAssets.contains(stem + "-signed.ipa")
            ? systemInstallLink(httpsManifest: downloadRoot + manifest) : nil
        return SelfUpdate(version: version, build: highest, page: page, assetURL: assetURL, installURL: installURL)
    }

    static func systemInstallLink(httpsManifest: String) -> URL? {
        var components = URLComponents()
        components.scheme = "itms-services"
        components.host = ""
        components.queryItems = [
            URLQueryItem(name: "action", value: "download-manifest"),
            URLQueryItem(name: "url", value: httpsManifest)
        ]
        return components.url

    }

    static func check(installedVersion: String, installedBuild: String) async throws -> SelfUpdate? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == endpoint else {
            throw URLError(.badServerResponse)
        }
        return try available(in: data, installedVersion: installedVersion, installedBuild: installedBuild)
    }
}
