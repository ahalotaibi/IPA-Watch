import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation

enum ImportError: Error { case invalidSource, invalidIPA, invalidDownload, sourceTooLarge, sourceFormat, sourceUnavailable }

func publicURL(_ input: String, base: URL? = nil) -> URL? {
    guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let url = URL(string: input, relativeTo: base)?.absoluteURL,
          url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
          url.user == nil, url.password == nil else { return nil }
    return url
}

/// One catalog URL per line, deduplicated after normalization. Each URL is
/// validated independently so one bad line cannot block the rest.
func bulkSourceURLs(_ input: String) -> [URL] {
    var seen: Set<String> = []
    return input.components(separatedBy: .newlines).compactMap { line in
        guard let url = publicURL(line.trimmingCharacters(in: .whitespacesAndNewlines)),
              seen.insert(url.absoluteString).inserted else { return nil }
        return url
    }
}

func isAppIPA(_ name: String) -> Bool {
    guard name.lowercased().hasSuffix(".ipa") else { return false }
    let stem = String(name.dropLast(4))
    // Exclude test bundles and platform-specific builds that are not iPhone/iPad app IPAs.
    return stem.range(of: #"(?:ui[-_. ]?tests?|unit[-_. ]?tests?|test[-_. ]?runner|xctest)"#,
                      options: [.regularExpression, .caseInsensitive]) == nil &&
        stem.range(of: #"(?:^|[-_. ])(?:runner|tests?)(?=$|[-_. ])"#,
                   options: [.regularExpression, .caseInsensitive]) == nil &&
        stem.range(of: #"Tests(?:Runner)?$"#, options: .regularExpression) == nil &&
        stem.range(of: #"(?:^|[-_. ])(?:tvos|appletv|apple[-_. ]?tv)(?=$|[-_. ])"#,
                   options: [.regularExpression, .caseInsensitive]) == nil
}

func bulkRepositories(_ input: String) -> [String] {
    var seen: Set<String> = []
    return input.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" })
        .compactMap { repository(String($0)) }
        .filter { seen.insert($0).inserted }
}

func sourceVariant(_ bundleID: String, _ label: String) -> String {
    bundleID.lowercased() + "|" + label.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
}

func sourceApps(_ data: Data, url: URL? = nil, filename: String? = nil) throws -> [TrackedApp] {
    guard data.count <= 8 * 1024 * 1024 else { throw ImportError.sourceTooLarge }
    guard let object = try? JSONSerialization.jsonObject(with: data),
          let json = object as? [String: Any],
          let apps = json["apps"] as? [Any] else { throw ImportError.sourceFormat }
    guard apps.count <= 500 else { throw ImportError.sourceTooLarge }
    var seen: Set<String> = []
    let catalogID = url?.absoluteString ?? filename.map { "file:" + $0.lowercased() } ?? "legacy-local-catalog"
    let catalogName = (json["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? url?.host ?? filename
    return apps.compactMap { value in
        guard let app = value as? [String: Any],
              let bundleId = app["bundleIdentifier"] as? String, !bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let name = app["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              seen.insert(sourceVariant(bundleId, name)).inserted else { return nil }
        let versions = (app["versions"] as? [[String: Any]] ?? []) + [app]
        let releases: [Release] = versions.prefix(500).compactMap { version in
            guard let tag = version["version"] as? String, !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let link = version["downloadURL"] as? String, let download = publicURL(link, base: url),
                  version["hidden"] as? Bool != true else { return nil }
            let filename = download.lastPathComponent
            if filename.lowercased().hasSuffix(".ipa"), !isAppIPA(filename) { return nil }
            let manifest = ["json", "plist", "xml"].contains(download.pathExtension.lowercased())
            let asset = filename.lowercased().hasSuffix(".ipa") ? filename : name + ".ipa"
            let website = ((app["website"] ?? json["website"]) as? String).flatMap { publicURL($0, base: url) }
            let officialRyuk = url?.host == "source.ryuksign.com" &&
                name.range(of: #"^RyukGram(?:$|\s*\()"#, options: [.regularExpression, .caseInsensitive]) != nil
            let notes = version["localizedDescription"] as? String ?? version["versionDescription"] as? String
            let subtitle = tag == (app["version"] as? String) ? app["subtitle"] as? String : nil
            let tweak = version["tweakVersion"] as? String ?? (officialRyuk ? ryukGramTweak(notes) ?? ryukGramTweak(subtitle) : nil)
            return Release(tag: tag, url: website ?? url ?? download,
                           assets: manifest ? [] : [Release.Asset(name: asset, url: download)],
                           checked: Date(), source: "source", build: buildNumber(version["buildVersion"]),
                           baseVersion: version["baseVersion"] as? String, tweakVersion: tweak,
                           tweakBuild: buildNumber(version["tweakBuildVersion"]), manifestURL: manifest ? download : nil)
        }
        let iconURL = (app["iconURL"] as? String).flatMap { publicURL($0, base: url) }
        return TrackedApp(repo: "", installed: "", latest: releases.first, channel: .stable,
                          key: "source:" + catalogID + "|" + sourceVariant(bundleId, name), provider: .source,
                          name: name, bundleId: bundleId, developerName: app["developerName"] as? String,
                          developerURL: (app["website"] as? String).flatMap { publicURL($0, base: url) },
                          iconURL: iconURL, sourceURL: url,
                          catalogID: catalogID, catalogLabel: catalogName)
    }
}

@MainActor
final class SourceClient {
    private var cached: [URL: (until: Date, apps: [TrackedApp])] = [:]
    private var pending: [URL: Task<[TrackedApp], Error>] = [:]

    func read(_ url: URL, refresh: Bool = false) async throws -> [TrackedApp] {
        if !refresh, let entry = cached[url], entry.until > .now { return entry.apps }
        if let request = pending[url] { return try await request.value }
        let request = Task {
            do {
                let (file, response) = try await URLSession.shared.download(
                    for: URLRequest(url: url, timeoutInterval: 15))
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let resultURL = http.url, publicURL(resultURL.absoluteString) != nil else {
                    throw ImportError.sourceUnavailable
                }
                guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size <= 8 * 1024 * 1024 else { throw ImportError.sourceTooLarge }
                return try sourceApps(Data(contentsOf: file), url: url)
            } catch let error as ImportError {
                throw error
            } catch {
                throw ImportError.sourceUnavailable
            }
        }
        pending[url] = request
        defer { pending[url] = nil }
        let result = try await request.value
        cached[url] = (Date().addingTimeInterval(900), result)
        return result
    }
}

/// One Check All round shares each exact metadata result, including errors.
@MainActor
final class CheckSnapshot<Key: Hashable, Value> {
    private let load: @MainActor (Key) async throws -> Value
    private var requests: [Key: Task<Value, Error>] = [:]

    init(load: @escaping @MainActor (Key) async throws -> Value) {
        self.load = load
    }

    func read(_ key: Key) async throws -> Value {
        if let request = requests[key] { return try await request.value }
        let request = Task { try await load(key) }
        requests[key] = request
        return try await request.value
    }

    func cancel() {
        for request in requests.values { request.cancel() }
    }
}

typealias CheckCatalogBatch = CheckSnapshot<URL, [TrackedApp]>
typealias CheckPackageBatch = CheckSnapshot<Release.Asset, VerifiedPackage>

struct IPAMetadata {
    let name: String
    let bundleId: String
    let version: String?
    let build: String?
    let icon: Data?
    var developerName: String? = nil
    var developerURL: URL? = nil
    var commit: String? = nil
    var combinedLiveContainer = false

    static func read(_ url: URL) throws -> IPAMetadata {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let archive = try Archive(url: url, accessMode: .read)
        let entries = Array(archive.prefix(30_000))
        guard let info = entries.first(where: {
            $0.type == .file && $0.path.range(of: #"^Payload/[^/]+\.app/Info\.plist$"#,
                                             options: [.regularExpression, .caseInsensitive]) != nil
        }),
        let plist = try PropertyListSerialization.propertyList(from: extract(archive, info, limit: 2 * 1024 * 1024),
                                                               options: [], format: nil) as? [String: Any],
        let bundle = plist["CFBundleIdentifier"] as? String, !bundle.isEmpty else {
            throw ImportError.invalidIPA
        }
        let version = (plist["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = buildNumber(plist["CFBundleVersion"])
        guard version?.isEmpty == false || build != nil else { throw ImportError.invalidIPA }
        let folder = String(info.path.dropLast("Info.plist".count))
        let name = plist["CFBundleDisplayName"] as? String ?? plist["CFBundleName"] as? String ??
            String(folder.split(separator: "/").last?.dropLast(4) ?? "")
        let candidates: [[String: Any]] = ["CFBundleIcons", "CFBundleIcons~ipad"].compactMap {
            (plist[$0] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
        }
        var iconNames = plist["CFBundleIconFiles"] as? [String] ?? []
        for key in ["CFBundleIconName", "CFBundleIconFile"] {
            if let filename = plist[key] as? String { iconNames.append(filename) }
        }
        for candidate in candidates {
            iconNames += candidate["CFBundleIconFiles"] as? [String] ?? []
            if let iconName = candidate["CFBundleIconName"] as? String { iconNames.append(iconName) }
        }
        let stems = iconNames.map(iconStem)
        let icons = entries.filter { entry in
            guard entry.type == .file, entry.path.hasPrefix(folder) else { return false }
            let basename = String(entry.path.dropFirst(folder.count))
            guard !basename.contains("/"), basename.lowercased().hasSuffix(".png") else { return false }
            let stem = iconStem(basename)
            return stem.hasPrefix("appicon") || stems.contains { stem == $0 || stem.hasPrefix($0 + "-") }
        }.sorted { $0.uncompressedSize > $1.uncompressedSize }
        let icon = icons.prefix(8).lazy.compactMap { entry -> Data? in
            guard let data = try? extract(archive, entry, limit: 4 * 1024 * 1024) else { return nil }
            return thumbnail(data)
        }.first
        let developer = (plist["CFBundleDeveloperName"] as? String ?? plist["DeveloperName"] as? String)
            .map { String($0.prefix(170)) }
        let website = (plist["DeveloperWebsite"] as? String ?? plist["Homepage"] as? String)
            .flatMap { publicURL(String($0.prefix(500))) }
        let frameworkPath = folder + "Frameworks/SideStoreApp.framework/Info.plist"
        var combined = false
        if bundle == "com.kdt.livecontainer", let framework = archive[frameworkPath],
           let data = try? extract(archive, framework, limit: 2 * 1024 * 1024),
           let nested = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
            combined = nested["CFBundleIdentifier"] as? String == "com.SideStore.SideStore"
        }
        return IPAMetadata(name: name, bundleId: bundle, version: version?.isEmpty == false ? version : nil,
                           build: build, icon: icon, developerName: developer, developerURL: website,
                           commit: packageCommit(plist), combinedLiveContainer: combined)
    }

    private static func iconStem(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: #"\.png$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"@[123]x(?:~(?:iphone|ipad))?$"#, with: "", options: .regularExpression)
    }

    static func extract(_ archive: Archive, _ entry: Entry, limit: Int) throws -> Data {
        guard entry.uncompressedSize <= UInt64(limit) else { throw ImportError.invalidIPA }
        var data = Data()
        let crc = try archive.extract(entry) { chunk in
            guard chunk.count <= limit - data.count else { throw ImportError.invalidIPA }
            data.append(chunk)
        }
        guard crc == entry.checksum, data.count == Int(entry.uncompressedSize) else { throw ImportError.invalidIPA }
        return data
    }

    private static func thumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 96
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}

private final class IPADownloadProgress: NSObject, URLSessionDownloadDelegate, Sendable {
    let update: @Sendable (Int64, Int64) -> Void
    init(_ update: @escaping @Sendable (Int64, Int64) -> Void) { self.update = update }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        update(totalBytesWritten, totalBytesExpectedToWrite)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}

func downloadIPA(_ asset: Release.Asset, progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
    guard isAppIPA(asset.name), publicURL(asset.url.absoluteString) != nil else { throw ImportError.invalidDownload }
    let (temporary, response) = try await URLSession.shared.download(
        for: URLRequest(url: asset.url, timeoutInterval: 90), delegate: IPADownloadProgress(progress))
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse,
          let final = http.url, publicURL(final.absoluteString) != nil else { throw ImportError.invalidDownload }
    guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
    let handle = try FileHandle(forReadingFrom: temporary)
    defer { try? handle.close() }
    guard try handle.read(upToCount: 4) == Data([0x50, 0x4B, 0x03, 0x04]) else { throw ImportError.invalidDownload }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let basename = URL(fileURLWithPath: asset.name.replacingOccurrences(of: "\\", with: "/")).lastPathComponent
    let destination = directory.appendingPathComponent(basename)
    try FileManager.default.moveItem(at: temporary, to: destination)
    return destination
}

func buildNumber(_ value: Any?) -> String? {
    let string = (value as? String ?? (value as? NSNumber)?.stringValue ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard string.count <= 64,
          string.range(of: #"^[0-9]+(?:\.[0-9]+)*$"#, options: .regularExpression) != nil else { return nil }
    return string
}

struct InstalledAppRecord: Decodable {
    let bundleIdentifier: String
    let originalBundleIdentifier: String?
    let name: String?
    let installedVersion: String?
    let installedBuildVersion: String?
    let installedTweakVersion: String?
    let installedTweakBuildVersion: String?

    var bundleId: String { (originalBundleIdentifier ?? bundleIdentifier).trimmingCharacters(in: .whitespacesAndNewlines) }

    static func read(_ data: Data) throws -> [Self] {
        struct Inventory: Decodable { let installedApps: [InstalledAppRecord] }
        let entries = try JSONDecoder().decode(Inventory.self, from: data).installedApps
        guard !entries.isEmpty, entries.count <= 500,
              entries.allSatisfy({ $0.bundleId.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#,
                                                     options: .regularExpression) != nil }),
              Set(entries.map { $0.bundleId.lowercased() }).count == entries.count else { throw ImportError.invalidSource }
        return entries
    }
}

private func ryukGramTweak(_ text: String?) -> String? {
    guard let text,
          let range = text.range(of: #"\bRyukGram\s+v\d+(?:\.\d+)+\b"#, options: [.regularExpression, .caseInsensitive]),
          let version = text[range].split(whereSeparator: \.isWhitespace).last else { return nil }
    return VersionParts(String(version))?.version
}
