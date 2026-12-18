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
    var developerName: String? = nil
    var developerURL: URL? = nil
    var iconURL: URL? = nil
    var iconData: Data? = nil
    var sourceURL: URL? = nil
    var importedVersion: String? = nil
    var importedBuild: String? = nil
    var lastNotified: String? = nil
    var notifiedReleases: [String]? = nil
    var installedBuild: String? = nil
    var installedCommit: String? = nil
    var installedRollingFingerprint: String? = nil
    var importedCommit: String? = nil
    var officialStoreInstallation: Bool? = nil
    var importedName: String? = nil
    var importedBundleId: String? = nil
    var downloadedRolling: NightlyBuild? = nil
    var installedTweak: String? = nil
    var installedTweakBuild: String? = nil
    var versionLayout: String? = nil
    var installationConfirmed: Bool? = nil
    var downloadedBuild: String? = nil
    var downloadedBase: String? = nil
    var downloadedTweak: String? = nil
    var downloadedTweakBuild: String? = nil
    var downloadedVersion: String? = nil
    var inventoryOnly: Bool? = nil
    var monitorUpdates: Bool? = nil
    var trackedExplicit: Bool? = nil
    var catalogID: String? = nil
    var catalogLabel: String? = nil
    var sourceEntryName: String? = nil
    var sourceMissing: Bool? = nil
    var sourceDisplayName: String? = nil
    var sourceIconURL: URL? = nil
    var preferredIPAName: String? = nil
    var ignoredIPAReview: String? = nil
    var downloadedPackageVerified: Bool? = nil
    var sourceAddedBundleID: Bool? = nil
    var websiteDirect: Bool? = nil
    var websiteAsset: Release.Asset? = nil
    var websiteChecked: Date? = nil
    var showcase: AppShowcase? = nil

    var selectedChannel: ReleaseChannel { channel ?? .stable }
    var kind: AppProvider { provider ?? .github }
    var release: Release? { feed ?? latest }
    var isAppStoreSource: Bool { sourceURL.map(isAppStoreURL) == true }
    var canUseImportedVersion: Bool {
        guard officialStoreInstallation != true, let importedVersion else { return false }
        let confirmed = installed.trimmingCharacters(in: .whitespacesAndNewlines)
        if confirmed.isEmpty { return true }
        let sameVersion = (VersionParts(confirmed)?.version ?? confirmed) ==
            (VersionParts(importedVersion)?.version ?? importedVersion)
        return !sameVersion || (importedBuild != nil && importedBuild != installedBuild)
    }
    var canConfirmStoreInstallation: Bool {
        importedVersion == nil && importedBundleId == nil && !tracksTweak
    }
    var comparesOfficialVersion: Bool { officialStoreInstallation == true && canConfirmStoreInstallation }
    var canCheck: Bool { !isLCSign && (kind == .github || sourceURL != nil) }
    var isLCSign: Bool { displayName.lowercased() == "lcsign" }
    static let lcSignSite = URL(string: "https://www.sign.lc/")!
    var untrackedCatalogEntry: TrackedApp? {
        guard catalogGroup != nil else { return nil }
        return TrackedApp(repo: "", installed: "", latest: latest, key: id,
                          provider: .source, name: name, bundleId: bundleId,
                          developerName: developerName, developerURL: developerURL,
                          iconURL: iconURL, iconData: iconData, sourceURL: sourceURL,
                          versionLayout: versionLayout, catalogID: catalogID,
                          catalogLabel: catalogLabel, sourceEntryName: sourceEntryName, showcase: showcase)
    }

    var inMyApps: Bool {
        // sourceMissing means the saved record lost its source, not that the user deleted it.
        isInstalled || trackedExplicit == true || monitorUpdates == true || kind == .github || kind == .website || sourceMissing == true
    }
    var monitorsUpdates: Bool { canCheck && inMyApps && monitorUpdates != false }
    var catalogGroup: String? {
        guard kind == .source, sourceMissing != true else { return nil }
        return catalogID ?? sourceURL?.absoluteString ?? "legacy-local-catalog"
    }
    var catalogTitle: String {
        catalogLabel ?? sourceURL?.host ?? WatchLanguage.text("local-catalog")
    }
    var catalogVariant: String? { bundleId.map { sourceVariant($0, name ?? "") } }

    var trackedRecordID: String? {
        let bundle = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bundle, !bundle.isEmpty { return "bundle:" + bundle.lowercased() }
        switch kind {
        case .github:
            return repo.isEmpty ? nil : "github:" + repo.lowercased()
        case .source:
            if let sourceURL { return "source-url:" + sourceURL.absoluteString.lowercased() }
            return catalogVariant.map { "source-variant:" + $0 }
        case .ipa:
            return catalogVariant.map { "ipa-variant:" + $0 }
        case .website:
            guard let sourceURL else { return nil }
            return "website:" + sourceURL.absoluteString.lowercased()
        }
    }

    func isSameCatalogEntry(as other: TrackedApp) -> Bool {
        guard kind == .source, other.kind == .source,
              let group = catalogGroup, group == other.catalogGroup,
              let variant = catalogVariant else { return false }
        return variant == other.catalogVariant
    }

    func sameTrackedRecord(as other: TrackedApp) -> Bool {
        if !id.isEmpty && id == other.id { return true }
        if let left = trackedRecordID, let right = other.trackedRecordID { return left == right }
        guard let left = catalogVariant, let right = other.catalogVariant else { return false }
        return left == right
    }

    func isDistinctVariant(from other: TrackedApp) -> Bool {
        guard let left = catalogVariant, let right = other.catalogVariant else { return false }
        return left != right
    }

    var displayIconURL: URL? {
        if let iconURL { return iconURL }
        if let sourceIconURL { return sourceIconURL }
        let repositoryIcons = [
            "mengangs/ipadn": "https://raw.githubusercontent.com/mengangs/ipadn/HEAD/iPadn-iOS/iPadn/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
            "openminis/ictrl": "https://raw.githubusercontent.com/OpenMinis/iCTRL/HEAD/iCTRLApp/Assets.xcassets/AppIcon.appiconset/icon_1024x1024.png",
            "sami-wali/ryp0": "https://raw.githubusercontent.com/Sami-Wali/ryP0/HEAD/assets/icons/ryP0-iOS-Dark-1024%401x.png",
            "livecontainer/livecontainer": "https://raw.githubusercontent.com/LiveContainer/LiveContainer/HEAD/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png",
            "sidestore/sidestore": "https://raw.githubusercontent.com/SideStore/SideStore/HEAD/AltStore/Resources/Icons.xcassets/AppIcon.appiconset/1024.png",
            "kolbicz/wqfiles": "https://raw.githubusercontent.com/kolbicz/WQFiles/HEAD/icons/AppIcon1024.png",
            "mchinamd57764/wqtoolkit": "https://raw.githubusercontent.com/MchinaMd57764/WQToolkit/HEAD/worse_query/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
            "huami1314/gestaltx": "https://raw.githubusercontent.com/huami1314/GestaltX/HEAD/GestaltX/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
            "ichitaso/regitela": "https://raw.githubusercontent.com/ichitaso/Regitela/HEAD/Regitela/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
            "nuviomedia/nuviomobile": "https://raw.githubusercontent.com/NuvioMedia/NuvioMobile/HEAD/iosApp/iosApp/Assets.xcassets/AppIcon.appiconset/app-icon-1024.png",
            "huamidev/gestaltx": "https://raw.githubusercontent.com/huami1314/GestaltX/HEAD/GestaltX/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
            "claration/feather": "https://raw.githubusercontent.com/claration/Feather/HEAD/Feather/Resources/Assets.xcassets/AppIcon.appiconset/feather.png",
            "khcrysalis/feather": "https://raw.githubusercontent.com/claration/Feather/HEAD/Feather/Resources/Assets.xcassets/AppIcon.appiconset/feather.png",
            "frizzlem/sideinstaller": "https://raw.githubusercontent.com/FrizzleM/SideInstaller/HEAD/app-icon.png",
            "asjrx/asjtok": "https://ahmadrashed.com/icons/ipa/asjtiktok.png",
            // These tweaks fall back to the icon of the base app.
            "bandarhl/bhtiktok": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/e6/77/89/e67789c8-c97f-af69-019c-499f2f0454be/TikTok_AppIcon26-0-0-1x_U007epad-0-1-0-85-220.png/512x512bb.jpg",
            "bandarhl/bhinstagram": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/81/47/e1/8147e182-6737-ae45-e896-ea87bc7f3954/Prod-0-0-1x_U007epad-0-0-0-1-0-0-sRGB-85-220.png/512x512bb.jpg",
            "bandarhl/bhtwitter": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/73/17/54/731754a1-ab0b-31ef-9392-488629137bd1/ProductionAppIcon-0-0-1x_U007emarketing-0-8-0-0-0-85-220.png/512x512bb.jpg"
        ]
        return repositoryIcons[repo.lowercased()].flatMap { publicURL($0) }
    }

    var installedVersionLabel: String {
        let base = VersionParts(installed)?.version
        let tweak = VersionParts(installedTweak ?? "")?.version
        return [base, tweak].compactMap { $0 }.joined(separator: " / ")
    }

    func notificationVersionLabel(_ release: Release) -> String {
        let versions = releaseVersions(release)
        let base = versions.base?.version
        let tweak = versions.tweak?.version
        let labels = [base, tweak].compactMap { $0 }
        return labels.isEmpty ? release.versionLabel : labels.joined(separator: " / ")
    }
    var displayName: String {
        if let sourceDisplayName, name == nil || name == sourceURL?.host ||
            (sourceURL?.host == "ipa.ameer.app" && name == "IPA_Ameer") { return sourceDisplayName }
        return name ?? repo.split(separator: "/").last?.replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression) ?? bundleId ?? ""
    }
    var isInstalled: Bool { installationConfirmed == true || !installed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || installedTweak?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    func comparison(with release: Release) -> VersionStatus {
        if isLCSign || packageVariantReview(release) != nil { return .unknown }
        if isAppStoreSource {
            return comparesOfficialVersion ? compareVersionParts(VersionParts(installed), VersionParts(release.tag), nil, nil) : .unknown
        }
        if release.channel == .nightly { return rollingComparison(self, release.rolling) }
        let parts = releaseVersions(release)
        let legacyTweak = isRyukGramRepository && versionLayout == nil
        var results: [VersionStatus] = []
        if parts.base != nil || !isRyukGramRepository || (!legacyTweak && !installed.isEmpty) {
            results.append(compareVersionParts(VersionParts(installed), parts.base, installedBuild, release.verifiedPackage?.build ?? release.build))
        }
        if parts.tweak != nil || tracksTweak {
            results.append(compareVersionParts(VersionParts(installedTweak ?? (legacyTweak ? installed : "")),
                                               parts.tweak, legacyTweak ? installedBuild : installedTweakBuild,
                                               release.tweakBuild))
        }
        return [.update, .unknown, .ahead, .buildUnverified, .current].first { results.contains($0) } ?? .unknown
    }
    var isRyukGramRepository: Bool { repo.lowercased() == "faroukbmiled/ryukgram" }
    var isASJTok: Bool { repo.lowercased() == "asjrx/asjtok" || displayName.lowercased() == "asjtok" }
    var isCombinedLiveContainer: Bool {
        let identity = displayName.lowercased()
        return identity.contains("livecontainer") && identity.contains("sidestore") ||
            sourceURL?.lastPathComponent == "apps_ss_lc.json" ||
            preferredIPAName?.lowercased() == "livecontainer+sidestore.ipa"
    }
    var rejectsStandaloneSideStore: Bool {
        isCombinedLiveContainer || bundleId?.lowercased() == "com.kdt.livecontainer"
    }
    static let combinedSource = URL(string: "https://raw.githubusercontent.com/LiveContainer/LiveContainer/main/.github/apps_ss_lc.json")!
    static let combinedNightlyIPA = URL(string: "https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer+SideStore.ipa")!
    static func isCombinedNightlyIPA(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host == "github.com" && url.port == nil &&
            url.path == combinedNightlyIPA.path && url.query == nil && url.fragment == nil
    }

    func selectedPackage(_ release: Release) -> Release.Asset? {
        if isCombinedLiveContainer {
            return release.assets.first { $0.name.lowercased() == "livecontainer+sidestore.ipa" }
        }
        if let name = preferredIPAName {
            if isASJTok, let variant = asjTokAssetVariant(name) {
                return release.assets.first { asjTokAssetVariant($0.name) == variant }
            }
            return release.assets.first { $0.name == name }
        }
        return release.assets.count == 1 && !isASJTok ? release.assets.first : nil
    }

    func packageVariantReview(_ release: Release) -> String? {
        if rejectsStandaloneSideStore && repo.lowercased() == "sidestore/sidestore" { return "combined-source-required" }
        if isCombinedLiveContainer {
            guard let asset = selectedPackage(release), asset.url.host?.lowercased() == "github.com",
                  asset.url.path.lowercased().hasPrefix("/livecontainer/livecontainer/releases/download/"),
                  release.verifiedPackage?.assetURL == asset.url,
                  release.verifiedPackage?.bundleID.lowercased() == "com.kdt.livecontainer",
                  release.channel != .nightly || release.rolling?.assetURL == asset.url else { return "combined-package-unverified" }
        }
        if isASJTok {
            guard let asset = selectedPackage(release) else { return "ipa-package-selection-needed" }
            guard let package = release.verifiedPackage, package.assetURL == asset.url,
                  asset.url.host?.lowercased() == "github.com",
                  asset.url.path.lowercased().hasPrefix("/asjrx/asjtok/releases/download/"),
                  package.bundleID.lowercased() == "com.zhiliaoapp.musically",
                  let expected = asjTokAssetVersions(asset.name),
                  let base = VersionParts(package.version), let tag = VersionParts(release.tag),
                  compareVersionParts(VersionParts(expected.base), base, nil, nil) == .buildUnverified,
                  compareVersionParts(VersionParts(expected.tweak), tag, nil, nil) == .buildUnverified,
                  !isInstalled || (VersionParts(installed) != nil && VersionParts(installedTweak ?? "") != nil)
            else { return "asjtok-versions-unverified" }
        }
        return nil
    }

    var tracksTweak: Bool {
        isRyukGramRepository || isASJTok || installedTweak?.isEmpty == false || release?.tweakVersion != nil ||
            (sourceURL?.host == "source.ryuksign.com" &&
             name?.range(of: #"^RyukGram(?:$|\s*\()"#, options: [.regularExpression, .caseInsensitive]) != nil)
    }

    func releaseVersions(_ release: Release) -> (base: VersionParts?, tweak: VersionParts?) {
        if isASJTok {
            return (release.verifiedPackage.flatMap { VersionParts($0.label) },
                    selectedPackage(release).flatMap { asjTokAssetVersions($0.name) }.flatMap { VersionParts($0.tweak) })
        }
        return (release.verifiedPackage.flatMap { VersionParts($0.label) } ?? iTorrentReleaseVersion(release.tag, repo: repo) ?? VersionParts(release.rolling?.version ?? release.baseVersion ?? (isRyukGramRepository ? "" : release.tag)),
         VersionParts(release.tweakVersion ?? (isRyukGramRepository ? release.tag : "")))
    }

    @discardableResult
    mutating func normalizeInstalled() -> Bool {
        let before = [installed, installedBuild, installedTweak, installedTweakBuild, versionLayout]
        if let parts = VersionParts(installed) {
            installed = parts.version
            installedBuild = buildNumber(installedBuild) ?? parts.build
        }
        if isRyukGramRepository, versionLayout == nil {
            if installedTweak?.isEmpty != false {
                installedTweak = installed.isEmpty ? nil : installed
                installedTweakBuild = installedBuild
            }
            installed = ""
            installedBuild = nil
            versionLayout = "split"
        }
        if let parts = VersionParts(installedTweak ?? "") {
            installedTweak = parts.version
            installedTweakBuild = buildNumber(installedTweakBuild) ?? parts.build
        }
        return before != [installed, installedBuild, installedTweak, installedTweakBuild, versionLayout]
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
        if (kind == .github || (kind == .source && !release.assets.isEmpty)) &&
            release.verifiedPackage == nil && release.rolling == nil { return false }
        if let bundleId, let verified = release.verifiedPackage,
           bundleId.caseInsensitiveCompare(verified.bundleID) != .orderedSame { return false }
        return isInstalled && comparison(with: release) == .update
    }

    func ipaReviewKey(_ reason: String) -> String? {
        guard ["ipa-package-unverified", "ipa-package-server-range", "ipa-package-metadata-missing"].contains(reason),
              let release, !release.assets.isEmpty else { return nil }
        let source = sourceURL?.absoluteString ?? repo
        let assets = release.assets.map { asset in
            [asset.url.absoluteString, asset.digest ?? "", asset.updatedAt ?? "", asset.assetID.map(String.init) ?? ""].joined(separator: "|")
        }
        return ([reason, source, selectedChannel.rawValue, release.tag, preferredIPAName ?? ""] + assets.sorted()).joined(separator: "\n")
    }
}

func asjTokAssetVersions(_ name: String) -> (tweak: String, base: String)? {
    let stem = name.lowercased().replacingOccurrences(of: "-plugins.ipa", with: ".ipa")
    guard stem.hasPrefix("asjtok-"), stem.hasSuffix(".ipa") else { return nil }
    let parts = stem.dropFirst(7).dropLast(4).split(separator: "_").map(String.init)
    guard parts.count == 2, parts.allSatisfy({ $0.range(of: #"^[0-9]+(?:\.[0-9]+)+$"#, options: .regularExpression) != nil }) else { return nil }
    return (parts[0], parts[1])
}

func asjTokAssetVariant(_ name: String) -> Bool? {
    asjTokAssetVersions(name) == nil ? nil : name.lowercased().hasSuffix("-plugins.ipa")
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

struct VerifiedPackage: Codable {
    let bundleID: String
    let version: String
    let build: String
    let assetURL: URL
    var label: String { VersionParts(version)?.version ?? version }
}

struct InstalledVersionChoice: Identifiable {
    let version: String
    let build: String
    let assetName: String
    var id: String { version + ":" + build }

    init?(package: VerifiedPackage, expectedBundle: String, assetName: String) {
        guard !expectedBundle.isEmpty, package.bundleID.caseInsensitiveCompare(expectedBundle) == .orderedSame,
              let version = VersionParts(package.version)?.version, let build = buildNumber(package.build) else { return nil }
        self.version = version
        self.build = build
        self.assetName = assetName
    }
}

struct Release: Codable {
    struct Asset: Codable, Identifiable, Hashable {
        var id: URL { url }
        let name: String
        let url: URL
        var assetID: Int64? = nil
        var digest: String? = nil
        var updatedAt: String? = nil

        enum CodingKeys: String, CodingKey {
            case name
            case url = "browser_download_url"
            case assetID = "id"
            case digest
            case updatedAt = "updated_at"
        }
    }

    let tag: String
    let url: URL
    var assets: [Asset]
    var checked: Date? = nil
    var etag: String? = nil
    var channel: ReleaseChannel? = nil
    var source: String? = nil
    var build: String? = nil
    var baseVersion: String? = nil
    var tweakVersion: String? = nil
    var tweakBuild: String? = nil
    var rolling: NightlyBuild? = nil
    var verifiedPackage: VerifiedPackage? = nil
    var manifestURL: URL? = nil
    var versionLabel: String {
        if let rolling {
            return rolling.version.map { VersionParts($0)?.version ?? $0 }
                ?? WatchLanguage.text("unknown-version")
        }
        return VersionParts(tag)?.version ?? tag
    }

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case url = "html_url"
        case assets, checked, etag, channel, source, build, baseVersion, tweakVersion, tweakBuild, rolling, manifestURL, verifiedPackage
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
    case update, current, ahead, unknown, buildUnverified, nightlyUnverified

    var countsAsUpToDate: Bool { self == .current || self == .buildUnverified }
}

private struct Version {
    let numbers: [String]
    let pre: [String]?
    let revision: String
    let serial: String

    private static let pattern = try! NSRegularExpression(
        pattern: #"^v?([0-9]+(?:\.[0-9]+)*)(?:([a-z])([0-9]*))?(?:-([0-9a-z-]+(?:\.[0-9a-z-]+)*))?(?:\+[0-9a-z-]+(?:\.[0-9a-z-]+)*)?$"#,
        options: [.caseInsensitive])

    init?(_ value: String) {
        guard let match = Self.pattern.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let core = Range(match.range(at: 1), in: value) else { return nil }
        func field(_ index: Int) -> String {
            Range(match.range(at: index), in: value).map { String(value[$0]) } ?? ""
        }
        numbers = value[core].split(separator: ".").map(String.init)
        let letter = field(2).lowercased()
        let number = field(3)
        let suffix = field(4).split(separator: ".").map(String.init)
        let preview = !number.isEmpty && (letter == "a" || letter == "b")
        revision = preview ? "" : letter
        serial = preview || number.isEmpty ? "0" : number
        pre = preview ? [letter == "a" ? "alpha" : "beta", number] + suffix : suffix.isEmpty ? nil : suffix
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
    if left.revision != right.revision { return left.revision < right.revision ? .update : .ahead }
    let serial = compareNumber(left.serial, right.serial)
    if serial != .orderedSame { return serial == .orderedAscending ? .update : .ahead }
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

func iTorrentReleaseVersion(_ tag: String, repo: String) -> VersionParts? {
    guard repo.lowercased() == "xitrix/itorrent",
          tag.range(of: #"^v?\d+\.\d+\.\d+-\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
    return VersionParts("itorrent-" + tag)
}

struct VersionParts {
    let version: String
    let build: String?

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"-release$"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard text.range(of: #"^(?:nightly|dev|canary|snapshot|experimental|preview|alpha|beta|rc|testflight)[-_.]"#,
                         options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let formats = [
            #"^[a-z][a-z0-9_.-]*-v?(\d+(?:\.\d+)+)-(\d+(?:\.\d+)*)$"#,
            #"^v?(\d+(?:\.\d+)+)\s+\((?:build\s+)?(\d+(?:\.\d+)*)\)$"#
        ]
        for pattern in formats {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let version = Range(match.range(at: 1), in: text),
                  let build = Range(match.range(at: 2), in: text) else { continue }
            self.version = String(text[version])
            self.build = String(text[build])
            return
        }
        let candidate = text.range(of: #"^v?\d"#, options: [.regularExpression, .caseInsensitive]) != nil ? text :
            text.replacingOccurrences(of: #"^[a-z][a-z0-9_.-]*?-(?=v?\d+\.)"#, with: "",
                                      options: [.regularExpression, .caseInsensitive])
        let normalized = candidate.replacingOccurrences(of: #"^v(?=\d)"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard Version(normalized) != nil else { return nil }
        version = normalized
        build = nil
    }
}

private func compareVersionParts(_ left: VersionParts?, _ right: VersionParts?,
                                 _ installedBuild: String?, _ latestBuild: String?) -> VersionStatus {
    guard let left, let right else { return .unknown }
    let result = versionStatus(left.version, right.version)
    guard result == .current else { return result }
    let expectedBuild = buildNumber(latestBuild) ?? right.build
    if expectedBuild == nil,
       right.version.range(of: #"^\d+(?:\.\d+)+[a-z](?:\+.*)?$"#,
                           options: [.regularExpression, .caseInsensitive]) != nil { return .current }
    guard let a = buildNumber(installedBuild) ?? left.build, let b = expectedBuild else { return .buildUnverified }
    return versionStatus(a, b)
}

// MARK: - Shared Theme Types

enum WatchTheme: String, CaseIterable, Hashable {
    case system, aurora, snow, lighthouse, glass
}

enum AuroraPalette: String, CaseIterable {
    case aurora, orange, cyan, black, snow, lighthouse
}
