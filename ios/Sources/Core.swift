import Foundation

struct TrackedApp: Identifiable, Codable {
    var id: String { repo }
    let repo: String
    var installed: String
    var latest: Release?
}

struct Release: Codable {
    struct Asset: Codable, Identifiable {
        var id: URL { url }
        let name: String
        let url: URL

        enum CodingKeys: String, CodingKey {
            case name
            case url = "browser_download_url"
        }
    }

    let tag: String
    let url: URL
    let assets: [Asset]
    var checked: Date? = nil

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case url = "html_url"
        case assets, checked
    }
}

enum WatchError: Error {
    case missing, limited, failed
}

func githubURL(_ url: URL) -> Bool {
    url.scheme == "https" && url.host == "github.com" && (url.port == nil || url.port == 443)
}

func repository(_ input: String) -> String? {
    var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if path.hasSuffix("/") { path.removeLast() }
    if path.hasPrefix("https://github.com/") { path.removeFirst(19) }
    guard path.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9-]*/[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil else {
        return nil
    }
    path = path.lowercased()
    if path.hasSuffix(".git") { path.removeLast(4) }
    guard !path.hasSuffix("/"), !path.hasSuffix("/."), !path.hasSuffix("/..") else { return nil }
    return path
}

func fetchRelease(_ repo: String, session: URLSession = .shared) async throws -> Release {
    var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!,
                             cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw WatchError.failed }
    switch http.statusCode {
    case 404: throw WatchError.missing
    case 429: throw WatchError.limited
    case 403 where http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0":
        throw WatchError.limited
    case 200: break
    default: throw WatchError.failed
    }
    let decoded = try JSONDecoder().decode(Release.self, from: data)
    guard !decoded.tag.isEmpty, githubURL(decoded.url) else { throw WatchError.failed }
    let assets = decoded.assets.filter { $0.name.lowercased().hasSuffix(".ipa") && githubURL($0.url) }
    return Release(tag: decoded.tag, url: decoded.url, assets: assets, checked: Date())
}

enum VersionStatus: String {
    case update, current, ahead, unknown
}

private struct Version {
    let numbers: [String]
    let pre: [String]?

    init?(_ value: String) {
        guard value.range(of: #"^[vV]?[0-9]+(?:\.[0-9]+)*(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"#,
                          options: .regularExpression) != nil else { return nil }
        var core = String(value.split(separator: "+", maxSplits: 1)[0])
        if core.first?.lowercased() == "v" { core.removeFirst() }
        let parts = core.split(separator: "-", maxSplits: 1)
        numbers = parts[0].split(separator: ".").map(String.init)
        pre = parts.count == 2 ? parts[1].split(separator: ".").map(String.init) : nil
    }
}

private func compareNumber(_ left: String, _ right: String) -> ComparisonResult {
    let a = String(left.drop(while: { $0 == "0" }))
    let b = String(right.drop(while: { $0 == "0" }))
    if a.count != b.count { return a.count < b.count ? .orderedAscending : .orderedDescending }
    if a == b { return .orderedSame }
    return a < b ? .orderedAscending : .orderedDescending
}

func versionStatus(_ installed: String, _ latest: String) -> VersionStatus {
    let a = installed.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = latest.trimmingCharacters(in: .whitespacesAndNewlines)
    if a.isEmpty { return .unknown }
    if a == b { return .current }
    guard let left = Version(a), let right = Version(b) else { return .unknown }
    for i in 0..<max(left.numbers.count, right.numbers.count) {
        let order = compareNumber(i < left.numbers.count ? left.numbers[i] : "0",
                                  i < right.numbers.count ? right.numbers[i] : "0")
        if order != .orderedSame { return order == .orderedAscending ? .update : .ahead }
    }
    switch (left.pre, right.pre) {
    case (nil, nil): return .current
    case (nil, _?): return .ahead
    case (_?, nil): return .update
    case let (a?, b?):
        for (x, y) in zip(a, b) {
            let xNumber = x.allSatisfy { $0.isASCII && $0.isNumber }
            let yNumber = y.allSatisfy { $0.isASCII && $0.isNumber }
            if xNumber && yNumber {
                let order = compareNumber(x, y)
                if order != .orderedSame { return order == .orderedAscending ? .update : .ahead }
            } else if xNumber != yNumber {
                return xNumber ? .update : .ahead
            } else if x != y {
                return x < y ? .update : .ahead
            }
        }
        return a.count == b.count ? .current : a.count < b.count ? .update : .ahead
    }
}
