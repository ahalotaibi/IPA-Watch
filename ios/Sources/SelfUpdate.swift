import Foundation

struct SelfUpdate: Equatable {
    let version: String
    let build: Int
    let page: URL
    let assetURL: URL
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
        let suffix = "-unsigned.ipa"
        let builds = release.assets.compactMap { asset -> Int? in
            guard asset.name.hasPrefix(prefix), asset.name.hasSuffix(suffix),
                  asset.name.count > prefix.count + suffix.count,
                  asset.browser_download_url == releases + "download/\(tag)/\(asset.name)" else { return nil }
            let number = asset.name.dropFirst(prefix.count).dropLast(suffix.count)
            guard !number.isEmpty, number.utf8.allSatisfy({ (48...57).contains($0) }),
                  let build = Int(number), build > 0 else { return nil }
            return build
        }
        guard let highest = builds.max(), newer != current || highest > installed,
              let page = URL(string: releases + "tag/" + tag),
              let assetURL = URL(string: releases + "download/\(tag)/\(prefix)\(highest)\(suffix)") else { return nil }
        return SelfUpdate(version: version, build: highest, page: page, assetURL: assetURL)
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
