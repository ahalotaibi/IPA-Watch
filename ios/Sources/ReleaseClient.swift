import Foundation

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
        if exhausted, let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
           let seconds = Int64(reset.trimmingCharacters(in: .whitespaces)), seconds > 0 {
            dates.append(Date(timeIntervalSince1970: TimeInterval(seconds)))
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
        retryAt = dates.filter { $0 > now }.max() ?? now.addingTimeInterval(60)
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

@MainActor
final class ReleaseClient {
    private var token: String?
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

    func check(_ repo: String, cached: Release?, feed: Release?) async -> ReleaseResult {
        guard let repo = repository(repo) else { return ReleaseResult(warning: .missing) }
        if let existing = pending[repo] { return await existing.value }
        let previous = lastRequest
        let task = Task {
            if let previous { _ = await previous.value }
            return await resolve(repo, cached: cached, feed: feed)
        }
        pending[repo] = task
        lastRequest = task
        lastRequestID = repo
        let result = await task.value
        pending[repo] = nil
        if lastRequestID == repo {
            lastRequest = nil
            lastRequestID = nil
        }
        return result
    }

    private func resolve(_ repo: String, cached: Release?, feed: Release?) async -> ReleaseResult {
        let now = clock()
        if let cached, let checked = cached.checked, (0..<900).contains(now.timeIntervalSince(checked)) {
            return ReleaseResult(release: cached)
        }
        let warning: WatchError
        do {
            if let blockedUntil, blockedUntil > now { throw WatchError.limited }
            return ReleaseResult(release: try await fetchRelease(repo, cached: cached))
        } catch {
            warning = (error as? WatchError) ?? .failed
            if [.missing, .unauthorized, .forbidden].contains(warning) { return ReleaseResult(warning: warning) }
        }
        if let feed, let checked = feed.checked, (0..<300).contains(now.timeIntervalSince(checked)) {
            return ReleaseResult(feed: feed, warning: warning)
        }
        let url = URL(string: "https://github.com/\(repo)/releases.atom")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        do {
            let (data, response) = try await session.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 200,
               let feed = AtomRelease.parse(data, repo: repo, checked: clock()) {
                return ReleaseResult(feed: feed, warning: warning)
            }
        } catch {
            // Keep the API warning and the installed app's last cached release.
        }
        return ReleaseResult(warning: warning)
    }

    private func fetchRelease(_ repo: String, cached: Release?) async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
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
        let decoded = try JSONDecoder().decode(Release.self, from: data)
        guard !decoded.tag.isEmpty, githubURL(decoded.url) else { throw WatchError.failed }
        let assets = decoded.assets.filter { $0.name.lowercased().hasSuffix(".ipa") && githubURL($0.url) }
        return Release(tag: decoded.tag, url: decoded.url, assets: assets, checked: now,
                       etag: http.value(forHTTPHeaderField: "ETag"))
    }
}

final class AtomRelease: NSObject, XMLParserDelegate {
    private static let namespace = "http://www.w3.org/2005/Atom"
    private let repo: String
    private let checked: Date
    private var elements: [String] = []
    private var result: Release?

    private init(repo: String, checked: Date) {
        self.repo = repo
        self.checked = checked
    }

    static func parse(_ data: Data, repo: String, checked: Date) -> Release? {
        let parser = XMLParser(data: data)
        let reader = AtomRelease(repo: repo, checked: checked)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        return parser.parse() ? reader.result : nil
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        elements.append(namespaceURI == Self.namespace ? elementName : "")
        guard elements == ["feed", "entry", "link"], result == nil,
              attributes["rel"] == nil || attributes["rel"] == "alternate",
              let href = attributes["href"], let url = URL(string: href), githubURL(url),
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
              let marker = path.range(of: "/releases/tag/"),
              path[..<marker.lowerBound].lowercased() == "/" + repo,
              let tag = path[marker.upperBound...].removingPercentEncoding, !tag.isEmpty else { return }
        result = Release(tag: tag, url: url, assets: [], checked: checked)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        elements.removeLast()
    }
}
