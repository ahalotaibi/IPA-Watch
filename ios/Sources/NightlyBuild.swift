import Foundation

struct NightlyBuild: Codable {
    var fingerprint: String? = nil
    var commit: String? = nil
    var version: String? = nil
    var build: String? = nil
    var assetURL: URL? = nil
    var manifestURL: URL? = nil
    var comparedFrom: String? = nil
    var relation: String? = nil
    var metadataChecked: Date? = nil

    static func release(repo: String, id: Int64?, published: String?, notes: String?, target: String?,
                        assets: [Release.Asset], allAssets: [Release.Asset]) -> Self {
        let asset = assets.count == 1 ? assets.first : repo == "livecontainer/livecontainer" ?
            assets.first { $0.name.lowercased() == "livecontainer.ipa" } : nil
        let manifest = repo == "livecontainer/livecontainer" ?
            allAssets.first { $0.name == "apps_nightly.json" && githubURL($0.url) } : nil
        let hash = commitHash(field(notes, "Commit", #"^\[?([a-f0-9]{7,40})\]?(?:\(|\s|$)"#)) ?? commitHash(target)
        let pieces: [String?] = [id.map(String.init), asset?.assetID.map(String.init), asset?.digest,
                                 asset?.updatedAt, manifest?.assetID.map(String.init), published, hash]
        let key = pieces.compactMap { $0 }.joined(separator: "|")
        return NightlyBuild(fingerprint: key.isEmpty ? nil : key, commit: hash,
            version: field(notes, "Version", #"^(v?\d+(?:\.\d+)+)(?:\s|$)"#),
            build: field(notes, "Build", #"^(\d+(?:\.\d+)*)(?:\s|$)"#),
            assetURL: asset?.url, manifestURL: manifest?.url)
    }

    private static func field(_ notes: String?, _ label: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let marker = label.lowercased() + ":"
        for line in (notes ?? "").split(whereSeparator: \.isNewline) {
            let text = line.filter { !"*_\u{60}".contains($0) }.trimmingCharacters(in: .whitespaces)
            guard text.lowercased().hasPrefix(marker) else { continue }
            let value = text.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
            if let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
               let range = Range(match.range(at: 1), in: value) { return String(value[range]) }
        }
        return nil
    }
}

func commitHash(_ value: String?) -> String? {
    let hash = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    return hash.range(of: #"^[a-f0-9]{7,40}$"#, options: .regularExpression) == nil ? nil : hash
}

func sameCommit(_ a: String?, _ b: String?) -> Bool {
    guard let a = commitHash(a), let b = commitHash(b) else { return false }
    return a.hasPrefix(b) || b.hasPrefix(a)
}

func packageCommit(_ info: [String: Any]) -> String? {
    if let entry = info["LCVersionInfo"] as? String,
       let range = entry.range(of: #"(?<=/)[a-f0-9]{7,40}(?=\))"#, options: [.regularExpression, .caseInsensitive]) {
        return commitHash(String(entry[range]))
    }
    return ["GitCommit", "GIT_COMMIT", "CommitHash"].compactMap { commitHash(info[$0] as? String) }.first
}

func rollingComparison(_ app: TrackedApp, _ rolling: NightlyBuild?) -> VersionStatus {
    guard let rolling else { return .nightlyUnverified }
    if sameCommit(app.installedCommit, rolling.commit) ||
        (app.installedRollingFingerprint != nil && app.installedRollingFingerprint == rolling.fingerprint) { return .current }
    if let base = commitHash(app.installedCommit), base == rolling.comparedFrom, let relation = rolling.relation {
        switch relation {
        case "ahead": return .update
        case "behind": return .ahead
        case "identical": return .current
        default: return .nightlyUnverified
        }
    }
    if commitHash(app.installedCommit) != nil, commitHash(rolling.commit) != nil { return .nightlyUnverified }
    guard let left = VersionParts(app.installed.replacingOccurrences(of: #"-(?:release|nightly)$"#, with: "",
                                                                   options: [.regularExpression, .caseInsensitive])),
          let right = VersionParts(rolling.version ?? "") else { return .nightlyUnverified }
    let marketing = versionStatus(left.version, right.version)
    if marketing != .current { return marketing }
    guard let a = buildNumber(app.installedBuild) ?? left.build,
          let b = buildNumber(rolling.build) ?? right.build else { return .nightlyUnverified }
    return versionStatus(a, b)
}
