import Foundation

enum ReleaseChannel: String, Codable, CaseIterable, Hashable {
    case stable, beta, nightly

    func matches(_ tag: String, prerelease: Bool? = nil, title: String = "", repo: String = "") -> Bool {
        guard !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard title.range(of: #"\b(?:do not use|withdrawn|recalled|yanked)\b"#,
                          options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        let version = String((iTorrentReleaseVersion(tag, repo: repo)?.version ?? VersionParts(tag)?.version ?? tag).prefix(while: { $0 != "+" }))
        let development = #"(?:^|[^a-z])(?:nightly|dev|canary|snapshot|experimental)(?=$|[^a-z])"#
        let preview = #"(?:^|[^a-z])(?:pre[-_. ]?release|preview|alpha|beta|rc|release[-_. ]?candidate|testflight)(?=$|[^a-z])"#
        if String(tag.prefix(while: { $0 != "+" })).range(of: development, options: [.regularExpression, .caseInsensitive]) != nil ||
            title.range(of: development, options: [.regularExpression, .caseInsensitive]) != nil {
            return self == .nightly
        }
        if prerelease == true ||
            String(tag.prefix(while: { $0 != "+" })).range(of: preview, options: [.regularExpression, .caseInsensitive]) != nil ||
            title.range(of: preview, options: [.regularExpression, .caseInsensitive]) != nil ||
            version.range(of: #"^v?\d+(?:\.\d+)*-"#, options: [.regularExpression, .caseInsensitive]) != nil ||
            version.range(of: #"^v?\d+(?:[._]\d+)*[ab]\d*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return self == .beta
        }
        return self == .stable && (prerelease == false ||
            version.range(of: #"^v?\d+(?:[._]\d+)*(?:[a-z]\d*)?$"#, options: [.regularExpression, .caseInsensitive]) != nil)
    }
}

func tubeHausAppReleaseTag(_ tag: String) -> Bool {
    tag.lowercased().hasPrefix("app-v") && VersionParts(String(tag.dropFirst(4))) != nil
}

func releaseTag(_ url: URL, repo: String) -> String? {
    guard githubURL(url),
          let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
          let marker = path.range(of: "/releases/tag/"),
          path[..<marker.lowerBound].lowercased() == "/" + repo,
          let tag = path[marker.upperBound...].removingPercentEncoding, !tag.isEmpty else { return nil }
    return tag
}

struct RateLimit {
    let limited: Bool
    let retryAt: Date

    init?(response: HTTPURLResponse, message: String, now: Date) {
        let exhausted = response.value(forHTTPHeaderField: "X-RateLimit-Remaining")?.trimmingCharacters(in: .whitespaces) == "0"
        let retry = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces)
        let status = response.statusCode
        limited = status == 429 || status == 403 &&
            (exhausted || retry?.isEmpty == false || message.localizedCaseInsensitiveContains("rate limit"))
        guard limited || exhausted else { return nil }
        var dates: [Date] = []
        var resetDate: Date?
        if exhausted, let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
           let seconds = Int64(reset.trimmingCharacters(in: .whitespaces)), seconds > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(seconds))
            resetDate = date
            dates.append(date)
        }
        if let retry {
            if let delay = Int64(retry), delay >= 0 {
                dates.append(now.addingTimeInterval(TimeInterval(delay)))
            } else {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: 0)
                formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
                if let date = formatter.date(from: retry) { dates.append(date) }
            }
        }
        let future = dates.filter { $0 > now }.max()
        if future == nil, !limited, let resetDate, resetDate <= now { return nil }
        retryAt = future ?? now.addingTimeInterval(60)
    }
}

struct ReleaseResult {
    var release: Release? = nil
    var feed: Release? = nil
    var warning: WatchError? = nil
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct GitHubRelease: Decodable {
    let tag: String
    let url: URL
    let name: String?
    let id: Int64?
    let body: String?
    let target: String?
    let published: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Release.Asset]

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case url = "html_url"
        case name, draft, prerelease, assets, id, body
        case target = "target_commitish"
        case published = "published_at"
    }
}

@MainActor
final class ReleaseClient {
    private var token: String?
    private lazy var packages = WebsiteClient(session: session)
    private var comparisons: [String: String] = [:]
    private let session: URLSession
    private let clock: () -> Date
    private var pending: [String: Task<ReleaseResult, Never>] = [:]
    private var lastRequest: Task<ReleaseResult, Never>?
    private var lastRequestID: String?
    var blockedUntil: Date?

    init(session: URLSession = URLSession(configuration: .ephemeral), clock: @escaping () -> Date = Date.init) {
        self.session = session
        self.clock = clock
    }

    func setToken(_ token: String?, anonymousReset: Date?) {
        self.token = token
        blockedUntil = token == nil ? anonymousReset : nil
    }

    struct TokenQuota: Decodable {
        let limit: Int
        let remaining: Int
        let reset: Double
    }

    func testToken() async throws -> TokenQuota {
        guard let token, !token.isEmpty else { throw WatchError.unauthorized }
        struct Resources: Decodable {
            struct Limits: Decodable { let core: TokenQuota }
            let resources: Limits
        }
        let url = URL(string: "https://api.github.com/rate_limit")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url?.host == "api.github.com" else { throw WatchError.failed }
        switch http.statusCode {
        case 200: return try JSONDecoder().decode(Resources.self, from: data).resources.core
        case 401: throw WatchError.unauthorized
        case 429: throw WatchError.limited
        case 403: throw http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" ? WatchError.limited : WatchError.forbidden
        default: throw WatchError.failed
        }
    }

    func check(_ repo: String, cached: Release?, feed: Release?, channel: ReleaseChannel,
               refresh: Bool = false) async -> ReleaseResult {
        guard let repo = repository(repo) else { return ReleaseResult(warning: .missing) }
        let key = repo + ":" + channel.rawValue
        if let existing = pending[key] { return await existing.value }
        let previous = lastRequest
        let task = Task {
            if let previous { _ = await previous.value }
            return await resolve(repo, cached: cached, feed: feed, channel: channel, refresh: refresh)
        }
        pending[key] = task
        lastRequest = task
        lastRequestID = key
        let result = await task.value
        pending[key] = nil
        if lastRequestID == key {
            lastRequest = nil
            lastRequestID = nil
        }
        return result
    }

    private func resolve(_ repo: String, cached: Release?, feed: Release?, channel: ReleaseChannel, refresh: Bool) async -> ReleaseResult {
        let now = clock()
        if let blockedUntil, blockedUntil <= now { self.blockedUntil = nil }
        let current = cached.flatMap { release in
            release.channel == channel && (repo != "biolend83/tubehaus" ||
                tubeHausAppReleaseTag(release.tag) && release.assets.contains { isAppIPA($0.name) }) ? release : nil
        }
        if !refresh, let cached = current, let checked = cached.checked, (0..<900).contains(now.timeIntervalSince(checked)) {
            return ReleaseResult(release: cached)
        }
        let warning: WatchError
        do {
            if let blockedUntil, blockedUntil > now { throw WatchError.limited }
            return ReleaseResult(release: try await fetchRelease(repo, cached: current, channel: channel))
        } catch {
            warning = (error as? WatchError) ?? .failed
            if [.missing, .unauthorized, .forbidden].contains(warning) { return ReleaseResult(warning: warning) }
        }
        if let feed, feed.channel == channel, (repo != "biolend83/tubehaus" || tubeHausAppReleaseTag(feed.tag)),
           let checked = feed.checked, (0..<300).contains(now.timeIntervalSince(checked)) {
            return ReleaseResult(feed: feed, warning: warning)
        }
        let url = URL(string: "https://github.com/\(repo)/releases.atom")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        do {
            let (data, response) = try await session.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 200,
               let feed = AtomRelease.parse(data, repo: repo, checked: clock(), channel: channel) {
                return ReleaseResult(feed: feed, warning: warning)
            }
        } catch {
            // Keep the API warning and the installed app's last cached release.
        }
        if channel == .stable, let redirected = await redirectedRelease(repo) {
            return ReleaseResult(feed: redirected, warning: warning)
        }
        return ReleaseResult(warning: warning)
    }

    private func redirectedRelease(_ repo: String) async -> Release? {
        let url = URL(string: "https://github.com/\(repo)/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url, let tag = releaseTag(finalURL, repo: repo),
              ReleaseChannel.stable.matches(tag, repo: repo),
              repo != "biolend83/tubehaus" || tubeHausAppReleaseTag(tag) else { return nil }
        return Release(tag: tag, url: finalURL, assets: [], checked: clock(), channel: .stable, source: "redirect")
    }

    func verifyNightly(_ release: Release, repo: String, installed: String?) async -> Release {
        guard var rolling = release.rolling, let base = commitHash(installed), let head = commitHash(rolling.commit),
              !sameCommit(base, head), repository(repo) == repo,
              rolling.comparedFrom != base || rolling.relation == nil,
              blockedUntil.map({ $0 <= clock() }) ?? true else { return release }
        let key = repo + ":" + base + ":" + head
        var relation = comparisons[key]
        if relation == nil, let url = URL(string: "https://api.github.com/repos/\(repo)/compare/\(base)...\(head)?per_page=1") {
            var request = URLRequest(url: url, timeoutInterval: 7)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
            if let (data, response) = try? await session.data(for: request, delegate: NoRedirects()),
               let http = response as? HTTPURLResponse {
                if let rate = RateLimit(response: http, message: "", now: clock()) { blockedUntil = rate.retryAt }
                if http.statusCode == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let found = json["status"] as? String, ["ahead", "behind", "diverged", "identical"].contains(found) {
                    comparisons[key] = found
                    relation = found
                }
            }
        }
        guard let relation else { return release }
        rolling.comparedFrom = base
        rolling.relation = relation
        var result = release
        result.rolling = rolling
        return result
    }

    private func fetchRelease(_ repo: String, cached: Release?, channel: ReleaseChannel) async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=100")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(cached?.etag, forHTTPHeaderField: "If-None-Match")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request, delegate: token == nil ? nil : NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw WatchError.failed }
        let message = http.statusCode == 403
            ? ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String ?? "" : ""
        let now = clock()
        if let rate = RateLimit(response: http, message: message, now: now) {
            blockedUntil = rate.retryAt
            if rate.limited { throw WatchError.limited }
        }
        switch http.statusCode {
        case 304:
            guard var cached else { throw WatchError.failed }
            cached.checked = now
            return cached
        case 401: throw WatchError.unauthorized
        case 403: throw WatchError.forbidden
        case 404: throw WatchError.missing
        case 200: break
        default: throw WatchError.failed
        }
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        guard let decoded = releases.first(where: {
            guard !$0.draft, githubURL($0.url),
                  channel.matches($0.tag, prerelease: $0.prerelease, title: $0.name ?? "", repo: repo) else { return false }
            if repo != "biolend83/tubehaus" { return true }
            // This repository releases TV wrappers and iPhone/iPad builds under separate tags.
            return tubeHausAppReleaseTag($0.tag) && $0.assets.contains { isAppIPA($0.name) && githubURL($0.url) }
        }) else { throw WatchError.missing }
        let assets = decoded.assets.filter { isAppIPA($0.name) && githubURL($0.url) }
        let baseVersion = repo == "faroukbmiled/ryukgram" ? ryukGramBase(decoded) : nil
        var rolling: NightlyBuild?
        if channel == .nightly {
            let initial = NightlyBuild.release(repo: repo, id: decoded.id, published: decoded.published,
                                               notes: decoded.body, target: decoded.target,
                                               assets: assets, allAssets: decoded.assets)
            if let previous = cached?.rolling, initial.fingerprint != nil, initial.fingerprint == previous.fingerprint,
               (previous.version != nil && previous.build != nil) ||
               (previous.metadataChecked.map { now.timeIntervalSince($0) < 1800 } ?? false) {
                rolling = previous
            } else {
                var enriched = await packages.enrichNightly(initial)
                enriched.metadataChecked = now
                rolling = enriched
            }
        }
        return Release(tag: decoded.tag, url: decoded.url, assets: assets, checked: now,
                       etag: http.value(forHTTPHeaderField: "ETag"), channel: channel, baseVersion: baseVersion, rolling: rolling)
    }

    private func ryukGramBase(_ release: GitHubRelease) -> String? {
        guard let tweak = VersionParts(release.tag)?.version,
              let regex = try? NSRegularExpression(
                pattern: #"^RyukGram_(\d+(?:\.\d+)+)_IG(\d+(?:\.\d+)+)_(?:rootful|roothide|rootless)\.deb$"#,
                options: [.caseInsensitive]) else { return nil }
        let candidates: Set<String> = Set(release.assets.compactMap { asset in
            guard githubURL(asset.url),
                  let match = regex.firstMatch(in: asset.name, range: NSRange(asset.name.startIndex..., in: asset.name)),
                  let tweakRange = Range(match.range(at: 1), in: asset.name), asset.name[tweakRange] == tweak,
                  let baseRange = Range(match.range(at: 2), in: asset.name) else { return nil }
            return String(asset.name[baseRange])
        })
        return candidates.count == 1 ? candidates.first : nil
    }
}

final class AtomRelease: NSObject, XMLParserDelegate {
    private static let namespace = "http://www.w3.org/2005/Atom"
    private let repo: String
    private let checked: Date
    private let channel: ReleaseChannel
    private var elements: [String] = []
    private var result: Release?
    private var links: [URL] = []
    private var title = ""

    private init(repo: String, checked: Date, channel: ReleaseChannel) {
        self.repo = repo
        self.checked = checked
        self.channel = channel
    }

    static func parse(_ data: Data, repo: String, checked: Date, channel: ReleaseChannel = .stable) -> Release? {
        let parser = XMLParser(data: data)
        let reader = AtomRelease(repo: repo, checked: checked, channel: channel)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        return parser.parse() ? reader.result : nil
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        elements.append(namespaceURI == Self.namespace ? elementName : "")
        if elements == ["feed", "entry"] {
            links.removeAll()
            title = ""
        } else if elements == ["feed", "entry", "link"], result == nil,
                  attributes["rel"] == nil || attributes["rel"] == "alternate",
                  let href = attributes["href"], let url = URL(string: href) {
            links.append(url)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if elements == ["feed", "entry", "title"] { title += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if elements == ["feed", "entry"], result == nil {
            for url in links {
                if let tag = releaseTag(url, repo: repo), channel.matches(tag, title: title, repo: repo),
                   repo != "biolend83/tubehaus" || tubeHausAppReleaseTag(tag) {
                    result = Release(tag: tag, url: url, assets: [], checked: checked, channel: channel, source: "atom")
                    break
                }
            }
        }
        elements.removeLast()
    }
}
