import Foundation

struct DiscoveryCandidate: Identifiable {
    let kind: AppProvider
    let url: URL
    let name: String
    let developer: String?
    let iconURL: URL?
    let release: Release?
    var repo: String? = nil
    var entry: TrackedApp? = nil
    var direct = false
    var reliable = false
    var bundleID: String? = nil
    var iconData: Data? = nil
    var packageVersion: String? = nil
    var packageAssetURL: URL? = nil
    var id: URL { url }
}

// A catalog URL can represent more than one app variant; URL alone is not a row identity.
private func sourcePickerURL(_ url: URL) -> String {
    guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.absoluteString }
    parts.scheme = parts.scheme?.lowercased()
    parts.host = parts.host?.lowercased()
    if parts.scheme == "https", parts.port == 443 { parts.port = nil }
    if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
    parts.fragment = nil
    return parts.string ?? url.absoluteString
}

extension DiscoveryCandidate {
    var sourcePickerKey: [String] {
        [repo.flatMap { repository($0) } ?? sourcePickerURL(url), String(describing: kind),
         sourceVariant(entry?.bundleId ?? bundleID ?? "", entry?.name ?? name), direct ? "direct" : "indirect"]
    }

    func isCurrentSource(for app: TrackedApp) -> Bool {
        guard app.canCheck, app.kind == kind else { return false }
        if kind == .github {
            guard let candidateRepo = repo.flatMap({ repository($0) }) else { return false }
            return candidateRepo == repository(app.repo)
        }
        guard let current = app.sourceURL, sourcePickerURL(current) == sourcePickerURL(url) else { return false }
        if kind == .website { return direct == (app.websiteDirect == true) }
        guard kind == .source else { return true }
        let candidateBundle = entry?.bundleId ?? bundleID
        if let candidateBundle, let appBundle = app.bundleId,
           candidateBundle.caseInsensitiveCompare(appBundle) != .orderedSame { return false }
        let linkedName = app.sourceEntryName ?? app.name ?? app.displayName
        return sourceVariant("", linkedName) == sourceVariant("", entry?.name ?? name)
    }
}

func sourcePickerRows(_ candidates: [DiscoveryCandidate]) -> [DiscoveryCandidate] {
    var rows: [DiscoveryCandidate] = []
    var positions: [[String]: Int] = [:]
    func score(_ candidate: DiscoveryCandidate) -> Int {
        (candidate.reliable ? 4 : 0) + (candidate.release?.verifiedPackage == nil ? 0 : 2) + (candidate.entry == nil ? 0 : 1)
    }
    for candidate in candidates {
        if let position = positions[candidate.sourcePickerKey] {
            if score(candidate) > score(rows[position]) { rows[position] = candidate }
        } else {
            positions[candidate.sourcePickerKey] = rows.count
            rows.append(candidate)
        }
    }
    return rows
}

func verifiedAutomaticSource(_ app: TrackedApp, candidates: [DiscoveryCandidate]) -> DiscoveryCandidate? {
    guard let id = app.bundleId?.lowercased() else { return nil }
    let matches = candidates.filter {
        $0.reliable && $0.release != nil && $0.bundleID?.lowercased() == id && !isAppStoreURL($0.url)
    }
    return matches.count == 1 ? matches.first : nil
}

func discoveryIdentity(_ name: String?) -> String {
    (name ?? "").precomposedStringWithCanonicalMapping.lowercased()
        .replacingOccurrences(of: #"[\s_.-]+"#, with: "", options: .regularExpression)
}

func matchesDiscoveryIdentity(_ app: TrackedApp, bundle: String?, name: String?, developer: String? = nil) -> Bool {
    guard let id = app.bundleId, id.lowercased() == bundle?.lowercased(),
          !discoveryIdentity(app.name).isEmpty, discoveryIdentity(app.name) == discoveryIdentity(name) else { return false }
    let left = discoveryIdentity(app.developerName)
    let right = discoveryIdentity(developer)
    return left.isEmpty || right.isEmpty || left == right
}

// A catalog label can differ in whitespace or punctuation from the installed name.
func matchingCatalogReleases(_ entries: [TrackedApp], for app: TrackedApp) -> [TrackedApp] {
    var identity = app
    identity.name = app.sourceEntryName ?? app.name
    return entries.filter { entry in
        entry.latest != nil && matchesDiscoveryIdentity(identity, bundle: entry.bundleId,
                                                         name: entry.name, developer: entry.developerName)
    }
}

func matchesAppSearch(_ query: String, fields: [String?]) -> Bool {
    let needle = discoveryIdentity(query.trimmingCharacters(in: .whitespacesAndNewlines))
    return !needle.isEmpty && fields.contains { discoveryIdentity($0).contains(needle) }
}

func matchingCatalogApps(_ apps: [TrackedApp], query: String) -> [TrackedApp] {
    Array(apps.filter { app in
        app.catalogGroup != nil && app.latest != nil &&
            matchesAppSearch(query, fields: [app.displayName, app.bundleId, app.developerName])
    }.sorted { left, right in
        let needle = discoveryIdentity(query)
        let a = discoveryIdentity(left.displayName) == needle || discoveryIdentity(left.bundleId) == needle
        let b = discoveryIdentity(right.displayName) == needle || discoveryIdentity(right.bundleId) == needle
        if a != b { return a }
        if (left.displayIconURL != nil) != (right.displayIconURL != nil) { return left.displayIconURL != nil }
        if left.displayName != right.displayName { return left.displayName.localizedStandardCompare(right.displayName) == .orderedAscending }
        return left.id < right.id
    }.prefix(20))
}

func verifiedAlternatives(_ candidates: [DiscoveryCandidate], to app: TrackedApp,
                          rejecting rejected: Set<URL>) -> [DiscoveryCandidate] {
    candidates.compactMap { candidate in
        guard let bundle = app.bundleId, bundle.caseInsensitiveCompare(candidate.bundleID ?? "") == .orderedSame,
              candidate.release != nil, !rejected.contains(candidate.url), candidate.url != app.sourceURL,
              candidate.repo == nil || candidate.repo?.lowercased() != app.repo.lowercased() else { return nil }
        var result = candidate
        result.reliable = false
        return result
    }
}

@MainActor
final class SourceDiscovery {
    private struct Known {
        let name: String
        var repo: String? = nil
        var catalog: String? = nil
        var website: String? = nil
    }
    private static let stremio = "https://dl.strem.io/apple/altstore/source.json"
    static let stremioCatalog = URL(string: stremio)!

    func combinedNightlyCandidate(_ app: TrackedApp, websites: WebsiteClient, releases: ReleaseClient) async throws -> DiscoveryCandidate {
        guard app.bundleId?.lowercased() == "com.kdt.livecontainer" ||
            app.bundleId == nil && app.isCombinedLiveContainer else { throw WebsiteError.packageIdentity }
        let repo = "livecontainer/livecontainer"
        let checked = await releases.check(repo, cached: nil, feed: nil, channel: .nightly)
        guard let release = checked.release else {
            throw checked.warning == .missing ? WebsiteError.combinedAssetMissing : WebsiteError.unavailable
        }
        let verified = try await websites.verifyCombinedNightly(release)
        return DiscoveryCandidate(kind: .github, url: URL(string: "https://github.com/LiveContainer/LiveContainer")!,
                                  name: "LiveContainer + SideStore", developer: "LiveContainer", iconURL: nil,
                                  release: verified, repo: repo, reliable: true, bundleID: "com.kdt.livecontainer")
    }

    private static let published = [
        "dev.esignreborn.app": Known(name: "esignreborn", catalog: "https://esignreborn.com/source.json"),
        "com.animecloud.rm": Known(name: "animecloud", website: "https://ipa.ameer.app/app/1739"),
        "com.xitrix.itorrent2": Known(name: "itorrent", repo: "xitrix/itorrent"),
        "com.t4mag0.vidgrab": Known(name: "vidgrab", repo: "iamjhe08/vidgrab",
                                  catalog: "https://iamjhe08.github.io/repo/vidgrab-source.json"),
        "com.husk.app": Known(name: "husk", catalog: "https://itslevii.dev/repo.json"),
        "com.mori.downloader": Known(name: "mori", repo: "coflyn/mori"),
        "app.stremioorigin.ios": Known(name: "stremioorigin", repo: "stremio-origin/ios"),
        "com.carcanvas.wq": Known(name: "carcanvas", catalog: "https://linkpass888.github.io/Sideload/source.json"),
        "com.ry0.ryp0": Known(name: "ryp0", repo: "sami-wali/ryp0"),
        "com.kuschqin.madeira.steamui": Known(name: "ideck", repo: "kuscholar/ideck"),
        "app.ish.ish": Known(name: "ish", repo: "ish-app/ish"),
        "com.stremio.pal": Known(name: "stremio", catalog: stremio),
        "app.reiko.zeus": Known(name: "zeus", catalog: "https://repo.getzeus.app/")
    ]

    private struct Repository: Codable {
        struct Owner: Codable {
            let login: String
            var icon: URL? = nil
            enum CodingKeys: String, CodingKey { case login; case icon = "avatar_url" }
        }
        let name: String
        let fullName: String
        let url: URL
        var description: String? = nil
        var homepage: String? = nil
        var privateRepo: Bool? = nil
        var archived: Bool? = nil
        var fork: Bool? = nil
        var owner: Owner? = nil

        enum CodingKeys: String, CodingKey {
            case name, description, homepage, archived, fork, owner
            case fullName = "full_name"
            case url = "html_url"
            case privateRepo = "private"
        }
    }

    private struct SearchResponse: Decodable { let items: [Repository] }
    private struct Cache: Codable {
        let expires: Date
        let values: [Repository]
    }
    private let defaults: UserDefaults
    private let session: URLSession
    private var stored: [String: Cache]
    private var pending: [String: Task<[Repository], Never>] = [:]
    private var releaseCache: [String: ReleaseResult] = [:]
    private var nextSearch = Date.distantPast
    private var blockedUntil = Date.distantPast

    init(defaults: UserDefaults = .standard, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.defaults = defaults
        self.session = session
        self.stored = defaults.data(forKey: "ipa-watch-source-discovery-v1")
            .flatMap { try? JSONDecoder().decode([String: Cache].self, from: $0) } ?? [:]
    }

    private func github(_ path: String) async -> [Repository] {
        if let entry = stored[path], entry.expires > .now { return entry.values }
        if let work = pending[path] { return await work.value }
        guard blockedUntil <= .now, let url = URL(string: "https://api.github.com/" + path) else { return [] }
        let start = max(nextSearch, .now)
        nextSearch = start.addingTimeInterval(6.2)
        let work = Task { [self] () -> [Repository] in
            if start > .now {
                do { try await Task.sleep(for: .seconds(max(0, start.timeIntervalSinceNow))) }
                catch { return [] }
            }
            guard blockedUntil <= .now else { return [] }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 7)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse, http.url?.host == "api.github.com" else { return [] }
            if http.statusCode == 429 || http.statusCode == 403 {
                let reset = http.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init)
                    .map { Date(timeIntervalSince1970: $0) } ?? .distantPast
                let delay = http.value(forHTTPHeaderField: "retry-after").flatMap(Double.init) ?? 60
                blockedUntil = max(Date().addingTimeInterval(delay), reset)
            }
            guard http.statusCode == 200 else { return [] }
            let decoder = JSONDecoder()
            let values: [Repository]
            if let response = try? decoder.decode(SearchResponse.self, from: data) {
                values = Array(response.items.prefix(12))
            } else if let repo = try? decoder.decode(Repository.self, from: data) {
                values = [repo]
            } else { return [] }
            stored = stored.filter { $0.value.expires > .now }
            if stored.count >= 64, let oldest = stored.min(by: { $0.value.expires < $1.value.expires })?.key {
                stored.removeValue(forKey: oldest)
            }
            stored[path] = Cache(expires: Date().addingTimeInterval(values.isEmpty ? 1200 : 43200), values: values)
            defaults.set(try? JSONEncoder().encode(stored), forKey: "ipa-watch-source-discovery-v1")
            return values
        }
        pending[path] = work
        let result = await work.value
        pending[path] = nil
        return result
    }

    private func supports(_ candidate: Repository, for app: TrackedApp, known: Known?) -> Bool {
        guard let repo = repository(candidate.fullName), githubURL(candidate.url),
              repository(candidate.url.absoluteString) == repo,
              candidate.privateRepo != true, candidate.archived != true,
              discoveryIdentity(candidate.name) == discoveryIdentity(app.name) else { return false }
        if let verified = known?.repo { return repo == verified }
        guard candidate.fork != true else { return false }
        guard let bundle = app.bundleId, !bundle.isEmpty else { return false }
        let owner = discoveryIdentity(candidate.owner?.login)
        let vendor = discoveryIdentity(app.bundleId?.split(separator: ".").dropLast().last.map(String.init))
        let description = (candidate.description ?? "").lowercased()
            .components(separatedBy: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789._-").inverted)
        return description.contains(bundle.lowercased()) ||
            !owner.isEmpty && (owner == discoveryIdentity(app.developerName) || vendor.count >= 4 && owner == vendor)
    }

    private func catalogCandidate(_ entry: TrackedApp, for app: TrackedApp) -> DiscoveryCandidate? {
        let officialStremio = (app.bundleId == nil || app.bundleId?.lowercased() == "com.stremio.pal") &&
            discoveryIdentity(app.displayName) == "stremio" && entry.bundleId == "com.stremio.pal" &&
            discoveryIdentity(entry.name) == "stremio" && entry.sourceURL?.absoluteString == Self.stremio
        guard officialStremio || !matchingCatalogReleases([entry], for: app).isEmpty else { return nil }
        guard let release = entry.latest, let url = entry.sourceURL, publicURL(url.absoluteString) != nil else { return nil }
        return DiscoveryCandidate(kind: .source, url: url, name: entry.displayName, developer: entry.developerName,
                                  iconURL: entry.iconURL, release: release, entry: entry, reliable: true, bundleID: entry.bundleId)
    }

    private func inspect(_ url: URL, app: TrackedApp, catalogs: SourceClient, websites: WebsiteClient) async -> [DiscoveryCandidate] {
        let direct = url.pathExtension.lowercased() == "ipa"
        if !direct {
            let matches = (try? await catalogs.read(url))?.compactMap { catalogCandidate($0, for: app) } ?? []
            if url.absoluteString == Self.stremio {
                var validated: [DiscoveryCandidate] = []
                for candidate in matches {
                    if await validStremioManifest(candidate) { validated.append(candidate) }
                }
                return validated
            }
            if !matches.isEmpty || url.pathExtension.lowercased() == "json" { return matches }
        }
        guard let site = try? await websites.check(url, direct: direct), let version = site.version,
              matchesDiscoveryIdentity(app, bundle: site.bundleID, name: site.name) || isAppStoreURL(url) &&
                (app.bundleId.map { $0.lowercased() == site.bundleID?.lowercased() } ??
                 (discoveryIdentity(app.displayName) == discoveryIdentity(site.name))) else { return [] }
        let release = Release(tag: version, url: url, assets: site.asset.map { [$0] } ?? [], checked: site.checked, build: site.build)
        return [DiscoveryCandidate(kind: .website, url: url, name: site.name ?? app.displayName,
                                   developer: app.developerName, iconURL: site.iconURL, release: release,
                                   direct: direct, reliable: true, bundleID: site.bundleID)]
    }

    private func validStremioManifest(_ candidate: DiscoveryCandidate) async -> Bool {
        guard let release = candidate.release, let url = release.manifestURL, url.scheme == "https",
              url.host == "dl.strem.io", url.path.hasPrefix("/apple/altstore/stremio/") else { return false }
        let request = URLRequest(url: url, timeoutInterval: 8)
        guard let (data, response) = try? await session.data(for: request), data.count <= 1024 * 1024,
              let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.host == url.host,
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return manifest["bundleId"] as? String == candidate.bundleID &&
            manifest["shortVersionString"] as? String == release.tag &&
            buildNumber(manifest["bundleVersion"]) == release.build
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    // Configure the publisher HTTPS endpoint once the service is deployed.
    #if IPA_WATCH_BETA_SEARCH
    static let publisherAIEndpoint = URL(string: "https://ipa-watch-search.3amer-al3otaibi-3a7.workers.dev/")
    #else
    static let publisherAIEndpoint: URL? = nil
    #endif

    enum AIRequestError: String, Error {
        case unavailable = "ai-unavailable"
        case limited = "ai-limited"
    }

    func findWithAI(_ app: TrackedApp, items: [TrackedApp], catalogs: SourceClient,
                    websites: WebsiteClient, releases: ReleaseClient, rejected: Set<URL> = [],
                    confirmedRoute: PersonalAIRoute? = nil, appSearch: Bool = false) async throws -> [DiscoveryCandidate] {
        let discovered = await find(app, items: items, catalogs: catalogs, websites: websites,
                                    releases: releases, expanded: true, appSearch: appSearch)
        try Task.checkCancellation()
        var results = appSearch ? discovered : verifiedAlternatives(discovered, to: app, rejecting: rejected)
        guard defaults.bool(forKey: OpenRouterSearch.enabledKey),
              results.contains(where: { $0.kind == .github }) else { return results }
        guard let route = PersonalAIRoute.load(defaults: defaults) else { throw OpenRouterSearch.Failure.configuration }
        if route.requiresConfirmation && route != confirmedRoute { throw OpenRouterSearch.Failure.consent }
        guard let key = PersonalAIKey.load(route) ?? (route.provider == .custom ? "" : nil) else {
            throw route.provider == .gemini ? OpenRouterSearch.Failure.geminiKey : .key
        }
        let evidence = results.filter { $0.kind == .github }.map(\.url)
        let ranked = try await OpenRouterSearch(route: route).suggest(name: app.displayName, bundleID: app.bundleId ?? "",
                                                                      evidence: evidence, key: key,
                                                                      confirmedRoute: confirmedRoute)
        if let first = ranked.first, let index = results.firstIndex(where: { $0.url == first }) {
            let selected = results.remove(at: index)
            results.insert(selected, at: 0)
        }
        return results
    }

    func find(_ app: TrackedApp, items: [TrackedApp], input: String = "", catalogs: SourceClient,
              websites: WebsiteClient, releases: ReleaseClient, expanded: Bool = false, appSearch: Bool = false) async -> [DiscoveryCandidate] {
        let manual = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let releaseURL = manual.replacingOccurrences(
            of: #"^https://github\.com/([^/]+/[^/]+)/releases(?:/tag/[^/?#]+)?/?(?:[?#].*)?$"#,
            with: "$1", options: [.regularExpression, .caseInsensitive]
        )
        let manualRepo = repository(releaseURL)
        if app.rejectsStandaloneSideStore && manualRepo == "sidestore/sidestore" { return [] }
        let explicitCombinedIPA = TrackedApp.isCombinedNightlyIPA(publicURL(manual))
        if explicitCombinedIPA || app.isCombinedLiveContainer &&
            (manualRepo == "livecontainer/livecontainer" || manual.isEmpty && app.selectedChannel == .nightly) {
            return (try? await combinedNightlyCandidate(app, websites: websites, releases: releases)).map { [$0] } ?? []
        }
        if app.isCombinedLiveContainer {
            guard manual.isEmpty || publicURL(manual) == TrackedApp.combinedSource else { return [] }
            var identity = app
            identity.name = "LiveContainer + SideStore"
            return await inspect(TrackedApp.combinedSource, app: identity, catalogs: catalogs, websites: websites)
        }
        let developerRepo = manual.isEmpty && app.developerURL?.host?.lowercased() == "github.com"
            ? app.developerURL.flatMap { repository($0.absoluteString) } : nil
        let name = discoveryIdentity(app.displayName)
        let storedIdentity = Self.published[app.bundleId?.lowercased() ?? ""] ??
            (app.bundleId == nil && name == "stremio" ? Self.published["com.stremio.pal"] : nil)
        let known = storedIdentity?.name == name ? storedIdentity : nil
        if !manual.isEmpty && manualRepo == nil {
            guard let url = publicURL(manual) else { return [] }
            // Repo bundle/id verification is not available here; accept only official catalog matches.
            if url.host?.lowercased() == "repo.getzeus.app" {
                let matches = await inspect(url, app: app, catalogs: catalogs, websites: websites)
                return matches.filter { $0.bundleID?.lowercased() == "app.reiko.zeus" }
            }
            return await inspect(url, app: app, catalogs: catalogs, websites: websites)
        }
        var results: [DiscoveryCandidate] = []
        if appSearch {
            results += matchingCatalogApps(items, query: app.displayName).compactMap { entry in
                guard let url = entry.sourceURL, publicURL(url.absoluteString) != nil else { return nil }
                return DiscoveryCandidate(kind: .source, url: url, name: entry.displayName,
                    developer: entry.developerName, iconURL: entry.displayIconURL,
                    release: entry.latest, entry: entry, bundleID: entry.bundleId)
            }
        }
        if manual.isEmpty {
            results += items.compactMap { catalogCandidate($0, for: app) }
                .filter { $0.url.absoluteString != Self.stremio }
            let catalog = known?.catalog
            var knownURLs = [catalog.flatMap { publicURL($0) }, known?.website.flatMap { publicURL($0) }, app.developerURL].compactMap { $0 }
            if let developer = app.developerURL, publicURL(developer.absoluteString) == nil {
                knownURLs.removeAll { $0 == developer }
            }
            for url in Set(knownURLs) where developerRepo == nil || repository(url.absoluteString) != developerRepo {
                results += await inspect(url, app: app, catalogs: catalogs, websites: websites)
            }
        }
        var repos: [Repository]
        if let knownRepo = known?.repo, manualRepo == nil || manualRepo == knownRepo,
           let url = URL(string: "https://github.com/" + knownRepo) {
            repos = [Repository(name: app.displayName, fullName: knownRepo, url: url,
                                owner: .init(login: String(knownRepo.split(separator: "/")[0])))]
        } else if let selected = manualRepo ?? developerRepo {
            repos = await github("repos/" + selected)
        } else if app.kind == .github, let linked = repository(app.repo) {
            repos = await github("repos/" + linked)
        } else if results.isEmpty {
            let cleaned = app.displayName.replacingOccurrences(of: #"[^\p{L}\p{N} -]"#, with: "", options: .regularExpression)
            var parts = URLComponents()
            parts.queryItems = [.init(name: "q", value: "\"\(cleaned.prefix(60))\" in:name,description,readme"), .init(name: "per_page", value: "12")]
            repos = cleaned.count >= 2 ? await github("search/repositories?" + (parts.percentEncodedQuery ?? "")) : []
        } else { repos = [] }
        if expanded && manual.isEmpty {
            let publicTerms = [app.bundleId, app.name ?? app.displayName].compactMap { value in
                value?.replacingOccurrences(of: #"[^\p{L}\p{N}._ -]"#, with: "", options: .regularExpression)
            }
            var searched = Set<String>()
            for term in publicTerms where term.count >= 2 && searched.insert(term.lowercased()).inserted {
                guard !Task.isCancelled else { return [] }
                var parts = URLComponents()
                parts.queryItems = [.init(name: "q", value: "\"\(term.prefix(80))\" in:name,description,readme"),
                                    .init(name: "per_page", value: "12")]
                repos += await github("search/repositories?" + (parts.percentEncodedQuery ?? ""))
            }
            var seen = Set<String>()
            repos = repos.filter { seen.insert($0.fullName.lowercased()).inserted }
        }
        if manual.isEmpty {
            let homepages = repos.filter {
                $0.privateRepo != true && $0.archived != true &&
                    (discoveryIdentity($0.name) == name || supports($0, for: app, known: known))
            }.compactMap { $0.homepage.flatMap { publicURL($0) } }
            var checked = Set<URL>()
            for homepage in homepages where checked.count < 2 && checked.insert(homepage).inserted {
                results += await inspect(homepage, app: app, catalogs: catalogs, websites: websites)
            }
        }
        let eligible = repos.filter { candidate in
            guard let repo = repository(candidate.fullName), candidate.privateRepo != true, candidate.archived != true,
                  repository(candidate.url.absoluteString) == repo else { return false }
            return supports(candidate, for: app, known: known) || (app.bundleId != nil &&
                (repo == manualRepo || repo == developerRepo || discoveryIdentity(candidate.name) == name))
                || (appSearch && matchesAppSearch(app.displayName, fields: [candidate.name]))
                || ((manualRepo != nil || app.kind == .github) && discoveryIdentity(candidate.name) == name)
        }
        let prioritized = eligible.filter { supports($0, for: app, known: known) } +
            eligible.filter { !supports($0, for: app, known: known) }
        for candidate in prioritized.prefix(expanded ? 5 : 2) {
            guard !Task.isCancelled else { return [] }
            if expanded && candidate.fullName.lowercased() == app.repo.lowercased() { continue }
            guard let repo = repository(candidate.fullName) else { continue }
            let key = repo + ":" + app.selectedChannel.rawValue
            let cached = releaseCache[key]
            let release = await releases.check(repo, cached: cached?.release, feed: cached?.feed, channel: app.selectedChannel)
            releaseCache[key] = release
            let supported = supports(candidate, for: app, known: known)
            var matched: WebsiteRelease?
            var matchedAssetURL: URL?
            if let found = release.release ?? release.feed, expanded || !supported || manualRepo != nil || repo == developerRepo {
                for asset in found.assets.filter({ isAppIPA($0.name) }).prefix(6) {
                    guard !Task.isCancelled else { return [] }
                    if let metadata = try? await websites.packagePresentation(asset),
                       metadata.version != nil, let bundle = metadata.bundleID,
                       (app.bundleId == nil || app.bundleId?.lowercased() == bundle.lowercased()),
                       discoveryIdentity(metadata.name) == name {
                        matched = metadata
                        matchedAssetURL = asset.url
                        break
                    }
                }
            }
            let packageMatched = matched != nil
            if packageMatched || (appSearch && (release.release ?? release.feed) != nil) || (manual.isEmpty && supported && (release.release != nil || release.feed != nil || known?.repo == repo)) {
                results.append(DiscoveryCandidate(kind: .github, url: candidate.url, name: appSearch ? (matched?.name ?? candidate.name) : app.displayName,
                    developer: candidate.owner?.login, iconURL: TrackedApp(repo: repo, installed: "", latest: nil).displayIconURL,
                    release: release.release ?? release.feed, repo: repo,
                    reliable: known?.repo == repo || (packageMatched && repo == developerRepo && candidate.fork != true),
                    bundleID: matched?.bundleID ?? (known?.repo == repo ? app.bundleId : nil), iconData: matched?.iconData,
                    packageVersion: matched?.version.map { version in
                        matched?.build.map { version + " (" + $0 + ")" } ?? version
                    }, packageAssetURL: matchedAssetURL))
            }
        }
        if manual.isEmpty, results.isEmpty, let bundleID = app.bundleId,
           let (url, site) = try? await websites.findAppStorePage(bundleID: bundleID), let version = site.version,
           matchesDiscoveryIdentity(app, bundle: site.bundleID, name: site.name) {
            results.append(DiscoveryCandidate(kind: .website, url: url, name: site.name ?? app.displayName,
                developer: nil, iconURL: nil, release: Release(tag: version, url: url, assets: []),
                reliable: false, bundleID: bundleID))
        }
        if appSearch { return deduplicateAppSearch(results) }
        var seen = Set<URL>()
        let installed = VersionParts(app.installed)?.version
        func score(_ candidate: DiscoveryCandidate) -> Int {
            let version = VersionParts(candidate.release?.tag ?? "")?.version
            return (candidate.reliable ? 4 : 0) + (installed != nil && installed == version ? 1 : 0)
        }
        return results.filter { seen.insert($0.url).inserted }.enumerated()
            .sorted { score($0.element) == score($1.element) ? $0.offset < $1.offset : score($0.element) > score($1.element) }
            .map { $0.element }
    }
}

func deduplicateAppSearch(_ candidates: [DiscoveryCandidate]) -> [DiscoveryCandidate] {
    func packageURL(_ candidate: DiscoveryCandidate) -> URL? {
        if let verified = candidate.packageAssetURL ?? candidate.release?.verifiedPackage?.assetURL { return verified }
        let assets = candidate.release?.assets.filter { isAppIPA($0.name) } ?? []
        return assets.count == 1 ? assets.first?.url : nil
    }
    var results: [DiscoveryCandidate] = []
    for candidate in candidates {
        let variant = candidate.bundleID.map { sourceVariant($0, candidate.name) }
        let asset = packageURL(candidate)
        if let index = results.firstIndex(where: { existing in
            let otherVariant = existing.bundleID.map { sourceVariant($0, existing.name) }
            return (existing.url == candidate.url && variant == otherVariant &&
                discoveryIdentity(existing.name) == discoveryIdentity(candidate.name)) ||
                (variant != nil && variant == otherVariant &&
                    asset != nil && asset == packageURL(existing))
        }) {
            if candidate.kind == .github { results[index] = candidate }
        } else { results.append(candidate) }
    }
    return results
}
