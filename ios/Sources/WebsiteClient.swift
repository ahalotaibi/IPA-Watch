import Foundation
import ZIPFoundation

struct WebsiteRelease {
    var name: String?
    var version: String?
    var asset: Release.Asset?
    var iconURL: URL?
    var bundleID: String?
    var manifest: URL?
    var checked = Date()
    var build: String? = nil
    var iconData: Data? = nil
    var verifiedPackage: VerifiedPackage? = nil
}

func isAppStoreURL(_ url: URL) -> Bool {
    url.scheme == "https" && url.host?.lowercased() == "apps.apple.com" && url.port == nil &&
        url.user == nil && url.password == nil
}

enum WebsiteError: Error { case unavailable, invalid, rangeUnavailable, packageMetadata, packageIdentity, combinedAssetMissing }

func ipaVerificationReason(_ error: Error) -> String {
    switch error as? WebsiteError {
    case .rangeUnavailable: return "ipa-package-server-range"
    case .packageMetadata: return "ipa-package-metadata-missing"
    case .packageIdentity: return "ipa-package-mismatch"
    case .combinedAssetMissing: return "combined-nightly-asset-missing"
    case .unavailable: return "website-unavailable"
    default: return "ipa-package-unverified"
    }
}

private func websiteText(_ value: Any?) -> String? {
    guard let string = value as? String else { return nil }
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : String(trimmed.prefix(240))
}

private func declaredVersion(_ value: Any?) -> String? {
    guard let string = websiteText(value),
          string.range(of: #"^[vV]?\d+(?:\.\d+)*(?:[a-zA-Z][0-9]*)?(?:[-+][0-9a-zA-Z.-]+)*$"#, options: .regularExpression) != nil else {
        return nil
    }
    return string
}

private func isIPAURL(_ url: URL) -> Bool { url.pathExtension.lowercased() == "ipa" }

private func websiteAsset(_ value: Any?, base: URL, label: String?) -> Release.Asset? {
    guard let value = value as? String, let url = publicURL(value, base: base) else { return nil }
    if isIPAURL(url) {
        guard isAppIPA(url.lastPathComponent) else { return nil }
        return Release.Asset(name: url.lastPathComponent, url: url)
    }
    let name = (label ?? "App").replacingOccurrences(of: #"[^\p{L}\p{N}._ -]"#, with: "", options: .regularExpression)
    return Release.Asset(name: (name.isEmpty ? "App" : name) + ".ipa", url: url)
}

private func metadataFor(_ item: [String: Any], at url: URL, name fallbackName: String? = nil) -> WebsiteRelease {
    let latest = (item["latest"] ?? item["release"] ?? item["latestRelease"]) as? [String: Any] ?? item
    let name = websiteText(item["name"]) ?? fallbackName
    let downloadKeys = ["ipaURL", "ipaUrl", "ipa", "downloadURL", "downloadUrl"]
    let download = downloadKeys.compactMap { latest[$0] as? String }.first ??
        (item["downloadURL"] as? String ?? item["downloadUrl"] as? String)
    let icon = (item["iconURL"] ?? item["image"]) as? String
    return WebsiteRelease(
        name: name,
        version: declaredVersion(latest["softwareVersion"] ?? latest["version"] ?? latest["latestVersion"]),
        asset: websiteAsset(download, base: url, label: name),
        iconURL: icon.flatMap { publicURL($0, base: url) },
        bundleID: websiteText(item["bundleIdentifier"] ?? item["bundleId"])
    )
}

private func schemaApps(_ values: [Any], url: URL) -> WebsiteRelease? {
    let types: Set<String> = ["SoftwareApplication", "MobileApplication",
                              "https://schema.org/SoftwareApplication", "https://schema.org/MobileApplication"]
    let apps = values.compactMap { $0 as? [String: Any] }.filter { item in
        let declared = item["@type"] as? [String] ?? (item["@type"] as? String).map { [$0] } ?? []
        return declared.contains(where: types.contains)
    }
    return apps.count == 1 ? metadataFor(apps[0], at: url) : nil
}

func publishedWebsiteMetadata(_ data: Data, url: URL, bundleID: String? = nil) throws -> WebsiteRelease? {
    let json = try JSONSerialization.jsonObject(with: data)
    if let array = json as? [Any] { return schemaApps(array, url: url) }
    guard let root = json as? [String: Any] else { return nil }
    if let graph = root["@graph"] as? [Any] { return schemaApps(graph, url: url) }
    if let apps = root["apps"] as? [[String: Any]] {
        let candidate: [String: Any]?
        if let bundleID { candidate = apps.first { $0["bundleIdentifier"] as? String == bundleID } }
        else { candidate = apps.count == 1 ? apps.first : nil }
        guard var app = candidate else { return nil }
        let declared = (app["versions"] as? [[String: Any]])?.first(where: { $0["hidden"] as? Bool != true })
        if let declared { app["latest"] = declared }
        return metadataFor(app, at: url, name: websiteText(root["name"]))
    }
    return metadataFor(root, at: url)
}

private func captures(_ pattern: String, in input: String) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
    return regex.matches(in: input, range: NSRange(input.startIndex..., in: input)).map { match in
        (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: input).map { String(input[$0]) } ?? ""
        }
    }
}

private func decodeHTMLEntities(_ input: String) -> String {
    [("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
        .reduce(input) { value, entry in value.replacingOccurrences(of: entry.0, with: entry.1) }
}

private func htmlAttributes(_ input: String) -> [String: String] {
    var attributes: [String: String] = [:]
    for match in captures(#"([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, in: input) {
        attributes[match[0].lowercased()] = decodeHTMLEntities(match.dropFirst().first { !$0.isEmpty } ?? "")
    }
    return attributes
}

func websitePage(_ html: String, url: URL) -> WebsiteRelease {
    let structured = captures(#"<script\b([^>]*)>([\s\S]*?)</script\s*>"#, in: html).compactMap { match -> WebsiteRelease? in
        let attrs = htmlAttributes(match[0])
        guard let value = try? JSONSerialization.jsonObject(with: Data(match[1].utf8)) else { return nil }
        if attrs["type"]?.lowercased() == "application/json", attrs["id"] == "__NEXT_DATA__",
           let root = value as? [String: Any], let props = root["props"] as? [String: Any],
           let page = props["pageProps"] as? [String: Any],
           let app = (page["app"] ?? page["application"]) as? [String: Any] {
            let metadata = metadataFor(app, at: url)
            return metadata.bundleID != nil && metadata.version != nil ? metadata : nil
        }
        guard attrs["type"]?.lowercased() == "application/ld+json" else { return nil }
        if let object = value as? [String: Any], let graph = object["@graph"] as? [Any] { return schemaApps(graph, url: url) }
        return schemaApps(value as? [Any] ?? [value], url: url)
    }
    let links = captures(#"<(?:a|link)\b([^>]*)>"#, in: html).map { htmlAttributes($0[0]) }
    let metadataLink = links.first { link in
        guard let href = link["href"], let target = publicURL(href, base: url),
              target.host?.lowercased() == url.host?.lowercased(), target.port == url.port else { return false }
        return link["rel"]?.range(of: #"\b(?:update|updates|app-update)\b"#, options: [.regularExpression, .caseInsensitive]) != nil ||
            href.range(of: #"(?:^|/)(?:source|updates?|releases?)\.json(?:[?#]|$)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    let metadata = (metadataLink?["href"]).flatMap { publicURL($0, base: url) }
    let ipas = Set(links.compactMap { item in item["href"].flatMap { publicURL($0, base: url) } }.filter(isIPAURL))
    var result = structured.count == 1 ? structured[0] : WebsiteRelease()
    if structured.isEmpty, url.host?.lowercased() == "ipa.ameer.app", url.port == nil,
       url.path.range(of: #"^/app/\d+/?$"#, options: .regularExpression) != nil,
       let app = captures(#"<h5\b[^>]*>\s*([^<]+?)\s*</h5>(?:(?!<h5\b)[\s\S])*?<p\b[^>]*>\s*(?:الإصدار|version)\s*:\s*([^<]+)</p>\s*<p\b[^>]*>\s*(?:البندل|bundle)\s*:\s*([\w.-]+)\s*</p>"#, in: html).first,
       let version = declaredVersion(app[1]) {
        result = WebsiteRelease(name: websiteText(decodeHTMLEntities(app[0])), version: version, bundleID: app[2])
    }
    result.manifest = metadata
    if result.asset == nil, structured.count < 2, result.bundleID == nil || url.host != "ipa.ameer.app", ipas.count == 1, let url = ipas.first {
        result.asset = websiteAsset(url.absoluteString, base: url, label: result.name)
    }
    return result
}

// Keep bounded archive reads bounded across redirects (e.g. GitLab's latest release link).
private final class PackageRangeRedirects: NSObject, URLSessionTaskDelegate {
    let range: String

    init(_ range: String) { self.range = range }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, publicURL(url.absoluteString) != nil else {
            completionHandler(nil)
            return
        }
        var redirected = request
        redirected.setValue(range, forHTTPHeaderField: "Range")
        redirected.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        redirected.cachePolicy = .reloadIgnoringLocalCacheData
        completionHandler(redirected)
    }
}

@MainActor
final class WebsiteClient {
    private let session: URLSession
    private var cached: [URL: (expires: Date, value: WebsiteRelease)] = [:]
    private var pending: [URL: Task<WebsiteRelease, Error>] = [:]

    init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        self.session = session ?? URLSession(configuration: configuration)
    }

    func check(_ url: URL, direct: Bool, refresh: Bool = false) async throws -> WebsiteRelease {
        if !refresh, let cached = cached[url], cached.expires > .now { return cached.value }
        if let request = pending[url] { return try await request.value }
        let request = Task { try await resolve(url, direct: direct) }
        pending[url] = request
        defer { pending[url] = nil }
        let result = try await request.value
        cached[url] = (Date().addingTimeInterval(result.version != nil ? 900 : 300), result)
        return result
    }

    func appStoreShowcase(_ url: URL, bundleID: String?) async -> AppShowcase? {
        guard isAppStoreURL(url),
              let component = url.pathComponents.last,
              component.hasPrefix("id"), let id = Int(component.dropFirst(2)),
              var lookup = URLComponents(string: "https://itunes.apple.com/lookup") else { return nil }
        let country = url.pathComponents.dropFirst().first.flatMap { $0.count == 2 ? $0 : nil } ?? "us"
        lookup.queryItems = [.init(name: "id", value: String(id)), .init(name: "country", value: country),
                             .init(name: "entity", value: "software")]
        guard let endpoint = lookup.url, let (data, _) = try? await response(endpoint),
              let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let listings = payload["results"] as? [[String: Any]],
              let listing = listings.first(where: {
                  ($0["trackId"] as? Int) == id && $0["kind"] as? String == "software" &&
                      (bundleID == nil || ($0["bundleId"] as? String)?.lowercased() == bundleID?.lowercased())
              }) else { return nil }
        let screenshots = (listing["screenshotUrls"] as? [Any] ?? []) + (listing["ipadScreenshotUrls"] as? [Any] ?? [])
        let item = AppShowcase(description: appShowcaseText(listing["description"], limit: 4000),
                               screenshots: appShowcaseScreenshots(screenshots, base: nil))
        return item.hasContent ? item : nil
    }

    func findAppStorePage(bundleID: String) async throws -> (URL, WebsiteRelease)? {
        guard bundleID.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil,
              var lookup = URLComponents(string: "https://itunes.apple.com/lookup") else { return nil }
        lookup.queryItems = [.init(name: "bundleId", value: bundleID), .init(name: "country", value: "us"),
                             .init(name: "entity", value: "software")]
        guard let endpoint = lookup.url else { return nil }
        let (data, _) = try await response(endpoint)
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let listings = payload["results"] as? [[String: Any]],
              let listing = listings.first(where: {
                  $0["kind"] as? String == "software" &&
                      ($0["bundleId"] as? String)?.lowercased() == bundleID.lowercased()
              }),
              let address = listing["trackViewUrl"] as? String, let page = publicURL(address),
              isAppStoreURL(page), let version = declaredVersion(listing["version"]) else { return nil }
        return (page, WebsiteRelease(name: websiteText(listing["trackName"]), version: version, bundleID: bundleID))
    }

    private var rateLimitedHosts: [String: Date] = [:]

    private func response(_ url: URL, method: String = "GET", range: String? = nil,
                          limit: Int = 2 * 1024 * 1024, skipRedirectedIPA: Bool = false) async throws -> (Data, HTTPURLResponse) {
        if let host = url.host, let retryAt = rateLimitedHosts[host], retryAt > .now {
            throw WebsiteError.unavailable
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = method
        request.setValue(range, forHTTPHeaderField: "Range")
        if range != nil {
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            request.cachePolicy = .reloadIgnoringLocalCacheData
        }
        let (bytes, response) = try await session.bytes(for: request, delegate: range.map { PackageRangeRedirects($0) })
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, let final = http.url,
              publicURL(final.absoluteString) != nil else { throw WebsiteError.unavailable }
        if let host = url.host, let limit = RateLimit(response: http, message: "", now: .now), limit.limited {
            rateLimitedHosts[host] = limit.retryAt
            throw WebsiteError.unavailable
        }
        if range != nil, http.statusCode == 200 || http.statusCode == 416 { throw WebsiteError.rangeUnavailable }
        guard range == nil ? http.statusCode == 200 : http.statusCode == 206 else { throw WebsiteError.unavailable }
        if method == "HEAD" || (skipRedirectedIPA && isIPAURL(final)) { return (Data(), http) }
        guard http.expectedContentLength <= Int64(limit) else { throw WebsiteError.unavailable }
        var data = Data()
        for try await byte in bytes {
            if data.count == limit { throw WebsiteError.unavailable }
            data.append(byte)
        }
        return (data, http)
    }

    private func resolve(_ url: URL, direct: Bool) async throws -> WebsiteRelease {
        guard publicURL(url.absoluteString) != nil else { throw WebsiteError.invalid }
        if isAppStoreURL(url) {
            guard let segment = url.pathComponents.first(where: { $0.range(of: #"^id[0-9]{1,18}$"#, options: .regularExpression) != nil })
            else { throw WebsiteError.invalid }
            let id = String(segment.dropFirst(2))
            let first = url.pathComponents.dropFirst().first ?? ""
            let country = first.range(of: #"^[a-zA-Z]{2}$"#, options: .regularExpression) == nil ? "us" : first
            var lookup = URLComponents()
            lookup.scheme = "https"
            lookup.host = "itunes.apple.com"
            lookup.path = "/lookup"
            lookup.queryItems = [URLQueryItem(name: "id", value: id), URLQueryItem(name: "country", value: country),
                                 URLQueryItem(name: "entity", value: "software")]
            guard let endpoint = lookup.url else { throw WebsiteError.invalid }
            let (data, _) = try await response(endpoint)
            guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = payload["results"] as? [[String: Any]],
                  let app = apps.first(where: { ($0["trackId"] as? NSNumber)?.stringValue == id && $0["kind"] as? String == "software" }),
                  let version = declaredVersion(app["version"]), let bundleID = websiteText(app["bundleId"])
            else { throw WebsiteError.unavailable }
            return WebsiteRelease(name: websiteText(app["trackName"]), version: version, bundleID: bundleID)
        }
        var result: WebsiteRelease?
        if direct || isIPAURL(url) {
            result = WebsiteRelease(asset: websiteAsset(url.absoluteString, base: url, label: nil))
        } else if ["esignreborn.com", "www.esignreborn.com"].contains(url.host?.lowercased() ?? ""), url.port == nil,
                  let official = URL(string: "https://esignreborn.com/source.json"),
                  let (data, _) = try? await response(official) {
            result = try? publishedWebsiteMetadata(data, url: official, bundleID: "dev.esignreborn.app")
        }
        if result == nil {
            let (data, http) = try await response(url, skipRedirectedIPA: true)
            let base = http.url ?? url
            if isIPAURL(base) {
                result = WebsiteRelease(asset: websiteAsset(base.absoluteString, base: url, label: nil))
            } else {
                let raw = String(decoding: data, as: UTF8.self)
                let first = raw.trimmingCharacters(in: .whitespacesAndNewlines).first
                if first == "{" || first == "[" {
                    result = try publishedWebsiteMetadata(data, url: base)
                } else {
                    let page = websitePage(raw, url: base)
                    result = page
                    if let manifest = page.manifest, let (data, http) = try? await response(manifest),
                       let declared = try? publishedWebsiteMetadata(data, url: http.url ?? manifest),
                       page.bundleID == nil || declared.bundleID == nil || page.bundleID?.lowercased() == declared.bundleID?.lowercased() {
                        result = WebsiteRelease(name: declared.name ?? page.name, version: declared.version ?? page.version,
                                                asset: declared.asset ?? page.asset, iconURL: declared.iconURL ?? page.iconURL,
                                                bundleID: declared.bundleID ?? page.bundleID)
                    }
                }
            }
        }
        var found = result ?? WebsiteRelease()
        if found.version == nil || found.bundleID == nil, let asset = found.asset, let info = try? await remotePlist(asset.url) {
            let packageVersion = declaredVersion(info["CFBundleShortVersionString"])
            found.version = found.version ?? packageVersion
            if found.version == packageVersion { found.build = websiteText(info["CFBundleVersion"]) }
            found.name = websiteText(info["CFBundleDisplayName"] ?? info["CFBundleName"]) ?? found.name
            found.bundleID = websiteText(info["CFBundleIdentifier"])
            if let version = packageVersion, version == found.version,
               let build = buildNumber(info["CFBundleVersion"]), let bundle = found.bundleID {
                found.verifiedPackage = VerifiedPackage(bundleID: bundle, version: version, build: build, assetURL: asset.url)
            }
        }
        found.checked = .now
        return found
    }

    func packagePresentation(_ asset: Release.Asset) async throws -> WebsiteRelease {
        let (info, icon) = try await remotePackage(asset.url, includeIcon: true)
        return WebsiteRelease(name: websiteText(info["CFBundleDisplayName"] ?? info["CFBundleName"]),
                              version: declaredVersion(info["CFBundleShortVersionString"]),
                              bundleID: websiteText(info["CFBundleIdentifier"]),
                              build: buildNumber(info["CFBundleVersion"]), iconData: icon)
    }

    func verifyPackage(_ asset: Release.Asset) async throws -> VerifiedPackage {
        let info = try await remotePlist(asset.url)
        guard let bundle = websiteText(info["CFBundleIdentifier"]),
              let version = declaredVersion(info["CFBundleShortVersionString"]),
              let build = buildNumber(info["CFBundleVersion"]) else { throw WebsiteError.packageMetadata }
        return VerifiedPackage(bundleID: bundle, version: version, build: build, assetURL: asset.url)
    }

    func verifyCombinedNightly(_ release: Release) async throws -> Release {
        guard let asset = release.assets.first(where: { TrackedApp.isCombinedNightlyIPA($0.url) }) else {
            throw WebsiteError.combinedAssetMissing
        }
        let info = try await remotePlist(asset.url)
        let sideStore = try await remotePlist(asset.url, nestedPath: "Payload/LiveContainer.app/Frameworks/SideStoreApp.framework/Info.plist")
        guard info["CFBundleIdentifier"] as? String == "com.kdt.livecontainer",
              sideStore["CFBundleIdentifier"] as? String == "com.SideStore.SideStore" else {
            throw WebsiteError.packageIdentity
        }
        guard let version = declaredVersion(info["CFBundleShortVersionString"]),
              let build = buildNumber(info["CFBundleVersion"]) else { throw WebsiteError.packageMetadata }
        var checked = release
        checked.assets = [asset]
        checked.verifiedPackage = VerifiedPackage(bundleID: "com.kdt.livecontainer", version: version, build: build, assetURL: asset.url)
        checked.rolling = NightlyBuild(fingerprint: asset.digest ?? asset.assetID.map(String.init),
                                       commit: packageCommit(info), version: version, build: build, assetURL: asset.url)
        return checked
    }

    func enrichNightly(_ initial: NightlyBuild) async -> NightlyBuild {
        var result = initial
        if let url = result.manifestURL,
           let (data, _) = try? await response(url, limit: 256_000),
           let content = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let apps = content["apps"] as? [[String: Any]],
           let app = apps.first(where: { $0["bundleIdentifier"] as? String == "com.kdt.livecontainer" }),
           let versions = app["versions"] as? [[String: Any]],
           let version = versions.first(where: {
               $0["downloadURL"] as? String == result.assetURL?.absoluteString &&
                   (result.commit == nil || sameCommit(result.commit, $0["commit"] as? String))
           }) {
            result.version = result.version ?? declaredVersion(version["version"])
            result.build = result.build ?? buildNumber(version["buildVersion"])
            result.commit = result.commit ?? commitHash(version["commit"] as? String)
        }
        if let url = result.assetURL, result.version == nil || result.build == nil,
           let info = try? await remotePlist(url) {
            result.version = result.version ?? declaredVersion(info["CFBundleShortVersionString"])
            result.build = result.build ?? buildNumber(info["CFBundleVersion"])
            result.commit = result.commit ?? packageCommit(info)
        }
        return result
    }

    private func remotePlist(_ url: URL, nestedPath: String? = nil) async throws -> [String: Any] {
        let (info, _) = try await remotePackage(url, nestedPath: nestedPath)
        return info
    }

    // Extract only bounded ZIP entries; never fetch the entire package for discovery.
    private func remotePackage(_ url: URL, nestedPath: String? = nil, includeIcon: Bool = false)
      async throws -> ([String: Any], Data?) {
        // Some redirected downloads treat HEAD differently from GET. Read a
        // single byte to establish the bounded archive size and validator.
        let (probe, headers) = try await response(url, range: "bytes=0-0", limit: 1)
        let prefix = "bytes 0-0/"
        guard probe.count == 1,
              let contentRange = headers.value(forHTTPHeaderField: "Content-Range"),
              contentRange.hasPrefix(prefix),
              let size = Int(contentRange.dropFirst(prefix.count)), size >= 22
        else { throw WebsiteError.invalid }
        // Use the same resolved release asset throughout this check, without changing the saved source.
        guard let resolved = headers.url, publicURL(resolved.absoluteString) != nil else { throw WebsiteError.invalid }
        let etag = headers.value(forHTTPHeaderField: "ETag")
        func read(_ offset: Int, _ length: Int) async throws -> Data {
            guard offset >= 0, length > 0, offset <= size - length else { throw WebsiteError.invalid }
            let end = offset + length - 1
            let (data, http) = try await response(resolved, range: "bytes=\(offset)-\(end)", limit: length)
            guard data.count == length, http.value(forHTTPHeaderField: "Content-Range") == "bytes \(offset)-\(end)/\(size)",
                  etag == nil || http.value(forHTTPHeaderField: "ETag") == nil ||
                    etag == http.value(forHTTPHeaderField: "ETag") else { throw WebsiteError.invalid }
            return data
        }
        let tailStart = max(0, size - 65_557)
        let tail = try await read(tailStart, size - tailStart)
        guard let footer = stride(from: tail.count - 22, through: 0, by: -1).first(where: {
            zipNumber(tail, $0, 4) == 0x06054b50 && $0 + 22 + zipNumber(tail, $0 + 20, 2) == tail.count
        }), zipNumber(tail, footer + 4, 4) == 0 else { throw WebsiteError.invalid }
        let count = zipNumber(tail, footer + 10, 2)
        let directorySize = zipNumber(tail, footer + 12, 4)
        let directoryOffset = zipNumber(tail, footer + 16, 4)
        guard count > 0, count <= 30_000, directorySize <= 4 * 1024 * 1024,
              directoryOffset + directorySize <= tailStart + footer else { throw WebsiteError.invalid }
        let directory = try await read(directoryOffset, directorySize)
        func extractEntry(_ filename: String, cursor: Int, end: Int) async throws -> Data {
            let flags = zipNumber(directory, cursor + 8, 2)
            let compressed = zipNumber(directory, cursor + 20, 4)
            let uncompressed = zipNumber(directory, cursor + 24, 4)
            let localOffset = zipNumber(directory, cursor + 42, 4)
            guard flags & 1 == 0, compressed <= 2 * 1024 * 1024, uncompressed <= 2 * 1024 * 1024 else {
                throw WebsiteError.invalid
            }
            let header = try await read(localOffset, 30)
            guard zipNumber(header, 0, 4) == 0x04034b50 else { throw WebsiteError.invalid }
            let length = 30 + zipNumber(header, 26, 2) + zipNumber(header, 28, 2) + compressed + (flags & 8 != 0 ? 16 : 0)
            guard localOffset + length <= directoryOffset + 4 else { throw WebsiteError.invalid }
            var zip = try await read(localOffset, length)
            var entry = directory.subdata(in: cursor..<end)
            zipWrite(0, at: 42, width: 4, to: &entry)
            var footer = Data(repeating: 0, count: 22)
            zipWrite(0x06054b50, at: 0, width: 4, to: &footer)
            zipWrite(1, at: 8, width: 2, to: &footer)
            zipWrite(1, at: 10, width: 2, to: &footer)
            zipWrite(entry.count, at: 12, width: 4, to: &footer)
            zipWrite(zip.count, at: 16, width: 4, to: &footer)
            zip.append(entry)
            zip.append(footer)
            let archive = try Archive(data: zip, accessMode: .read)
            guard let entry = archive[filename] else { throw WebsiteError.invalid }
            return try IPAMetadata.extract(archive, entry, limit: 2 * 1024 * 1024)
        }
        var cursor = 0
        var plist: (filename: String, start: Int, end: Int)?
        var icons: [(filename: String, start: Int, end: Int)] = []
        for _ in 0..<count {
            guard cursor + 46 <= directory.count, zipNumber(directory, cursor, 4) == 0x02014b50 else {
                throw WebsiteError.invalid
            }
            let nameLength = zipNumber(directory, cursor + 28, 2)
            let end = cursor + 46 + nameLength + zipNumber(directory, cursor + 30, 2) + zipNumber(directory, cursor + 32, 2)
            guard end <= directory.count else { throw WebsiteError.invalid }
            let filename = String(decoding: directory[(cursor + 46)..<(cursor + 46 + nameLength)], as: UTF8.self)
            let matches = nestedPath.map { $0 == filename } ??
                (filename.range(of: #"^Payload/[^/]+\.app/Info\.plist$"#, options: [.regularExpression, .caseInsensitive]) != nil)
            if matches && plist == nil {
                plist = (filename, cursor, end)
                if !includeIcon { break }
            } else if includeIcon && filename.lowercased().hasSuffix(".png"),
                      filename.split(separator: "/").count == 3, filename.hasPrefix("Payload/") {
                icons.append((filename, cursor, end))
            }
            cursor = end
        }
        guard let plist else { throw WebsiteError.invalid }
        let data = try await extractEntry(plist.filename, cursor: plist.start, end: plist.end)
        guard let info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any] else { throw WebsiteError.invalid }
        guard includeIcon else { return (info, nil) }
        let folder = String(plist.filename.dropLast("Info.plist".count))
        let primary = (info["CFBundleIcons"] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
        let names = ((info["CFBundleIconFiles"] as? [String] ?? []) +
            (primary?["CFBundleIconFiles"] as? [String] ?? []) +
            [info["CFBundleIconFile"] as? String, primary?["CFBundleIconName"] as? String].compactMap { $0 })
            .map { $0.lowercased().replacingOccurrences(of: ".png", with: "") }
        for icon in icons.lazy.filter({ candidate in
            guard candidate.filename.hasPrefix(folder) else { return false }
            let file = candidate.filename.dropFirst(folder.count).lowercased().dropLast(4)
            return names.contains { file == $0 || file.hasPrefix($0 + "@") || file.hasPrefix($0 + "~") } ||
                file.hasPrefix("appicon")
        }).prefix(3) {
            if let bytes = try? await extractEntry(icon.filename, cursor: icon.start, end: icon.end),
               bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return (info, bytes) }
        }
        return (info, nil)
    }
}

private func zipNumber(_ data: Data, _ offset: Int, _ width: Int) -> Int {
    (0..<width).reduce(0) { $0 | (Int(data[offset + $1]) << ($1 * 8)) }
}

private func zipWrite(_ value: Int, at offset: Int, width: Int, to data: inout Data) {
    for index in 0..<width { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
}
