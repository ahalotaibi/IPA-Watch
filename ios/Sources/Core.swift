import Foundation

struct TrackedApp: Identifiable, Codable {
    var id: String { key ?? repo }
    var repo: String
    var installed: String
    var latest: Release?
    var feed: Release? = nil
    var channel: ReleaseChannel? = nil
    var retry: Bool? = nil
    var key: String? = nil
    var provider: AppProvider? = nil
    var name: String? = nil
    var bundleId: String? = nil
    var iconURL: URL? = nil
    var iconData: Data? = nil
    var sourceURL: URL? = nil
    var importedVersion: String? = nil
    var importedBuild: String? = nil
    var lastNotified: String? = nil
    var notifiedReleases: [String]? = nil
    var installedBuild: String? = nil
    var installationConfirmed: Bool? = nil
    var downloadedBuild: String? = nil
    var downloadedVersion: String? = nil
    var inventoryOnly: Bool? = nil
    var websiteDirect: Bool? = nil
    var websiteAsset: Release.Asset? = nil
    var websiteChecked: Date? = nil

    var selectedChannel: ReleaseChannel { channel ?? .stable }
    var kind: AppProvider { provider ?? .github }
    var release: Release? { feed ?? latest }
    var canCheck: Bool { kind == .github || sourceURL != nil }
    var displayName: String {
        name ?? repo.split(separator: "/").last?.replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression) ?? bundleId ?? ""
    }
    var isInstalled: Bool { installationConfirmed == true || !installed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    func comparison(with release: Release) -> VersionStatus {
        let result = versionStatus(installed, release.tag)
        guard result == .current, let build = release.build else { return result }
        return versionStatus(installedBuild ?? "", build)
    }
    var origin: AppOrigin {
        switch kind {
        case .github: return .github
        case .source: return .catalog
        case .ipa: return inventoryOnly == true ? .inventory : .file
        case .website: return websiteDirect == true ? .link : .website
        }
    }
    var hasUpdate: Bool {
        guard let release else { return false }
        return isInstalled && comparison(with: release) == .update
    }
}

enum AppOrigin: String, CaseIterable {
    case github, catalog, file, link, website, inventory

    var icon: String {
        switch self {
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .catalog: return "square.grid.2x2"
        case .file: return "doc.zipper"
        case .link: return "link"
        case .website: return "globe"
        case .inventory: return "checklist"
        }
    }
}

enum AppProvider: String, Codable { case github, source, ipa, website }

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
    var etag: String? = nil
    var channel: ReleaseChannel? = nil
    var source: String? = nil
    var build: String? = nil
    var versionLabel: String { build.map { tag + " (" + $0 + ")" } ?? tag }

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case url = "html_url"
        case assets, checked, etag, channel, source, build
    }
}

enum WatchError: String, Error {
    case missing, limited, failed, unauthorized, forbidden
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
