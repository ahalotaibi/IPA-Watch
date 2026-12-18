import Foundation

struct AppShowcase: Codable, Equatable {
    var subtitle: String?
    var description: String?
    var screenshots: [AppShowcaseScreenshot] = []
    var features: [String]? = nil

    var hasContent: Bool { subtitle != nil || description != nil || !screenshots.isEmpty || features?.isEmpty == false }

    static func fromCatalog(_ json: [String: Any], base: URL?) -> Self? {
        let nested = json["screenshots"] as? [String: [Any]]
        var images: [Any] = json["screenshots"] as? [Any] ?? []
        if let phone = nested?["iphone"] { images.append(contentsOf: phone.prefix(48)) }
        if let tablet = nested?["ipad"] { images.append(contentsOf: tablet.prefix(48)) }
        if let legacy = json["screenshotURLs"] as? [Any] { images.append(contentsOf: legacy.prefix(48)) }
        let subtitle = appShowcaseText(json["subtitle"], limit: 200)
        let description = appShowcaseText(json["localizedDescription"] ?? json["description"], limit: 4000)
        let screenshots = appShowcaseScreenshots(images, base: base)
        let features: [String]? = (json["features"] as? [Any]).map {
            $0.prefix(8).compactMap { appShowcaseText($0, limit: 240) }
        }
        let item = Self(subtitle: subtitle, description: description, screenshots: screenshots, features: features)
        return item.hasContent ? item : nil
    }
}

struct AppShowcaseScreenshot: Codable, Equatable, Identifiable {
    let url: URL
    var width: Int? = nil
    var height: Int? = nil
    var id: URL { url }
    var aspectRatio: Double {
        guard let width, let height, width > 0, height > 0 else { return 0.49 }
        return min(2.3, max(0.35, Double(width) / Double(height)))
    }
}

func appShowcaseText(_ value: Any?, limit: Int) -> String? {
    guard let value = value as? String else { return nil }
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : String(text.prefix(limit))
}

func appShowcaseScreenshots(_ values: [Any], base: URL?) -> [AppShowcaseScreenshot] {
    var seen = Set<URL>()
    var screenshots: [AppShowcaseScreenshot] = []
    for raw in values.prefix(48) {
        let item = raw as? [String: Any]
        guard let address = raw as? String ?? item?["imageURL"] as? String,
              address.utf8.count <= 2048,
              let url = publicURL(address, base: base), seen.insert(url).inserted else { continue }
        screenshots.append(.init(url: url, width: item?["width"] as? Int, height: item?["height"] as? Int))
        if screenshots.count == 8 { break }
    }
    return screenshots
}

extension TrackedApp {
    var hasKeyReachShowcase: Bool {
        repo.lowercased() == "ahalotaibi/keyreach-releases"
    }

    var showcaseURL: URL? {
        if isLCSign { return Self.lcSignSite }
        if kind == .github, let repo = repository(repo) {
            return publicURL("https://github.com/" + repo)
        }
        return [developerURL, sourceURL].compactMap { $0 }.first { publicURL($0.absoluteString) != nil }
    }
}

@MainActor
final class AppShowcaseClient {
    private var cached: [String: (until: Date, item: AppShowcase?)] = [:]

    func github(_ name: String) async -> AppShowcase? {
        let key = name.lowercased()
        if let saved = cached[key], saved.until > .now { return saved.item }
        guard let url = publicURL("https://api.github.com/repos/" + name) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (file, response) = try? await URLSession.shared.download(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.github.com",
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 256 * 1024,
              let data = try? Data(contentsOf: file),
              let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let fullName = result["full_name"] as? String, fullName.lowercased() == key else { return nil }
        let item = appShowcaseText(result["description"], limit: 4000)
            .map { AppShowcase(description: $0) }
        if cached.count >= 100 { cached.removeAll() }
        cached[key] = (Date().addingTimeInterval(900), item)
        return item
    }
}


/// A vetted fallback harvested from the publisher's configured listing.
/// Match the exact repo, or the exact source plus app identity for shared feeds.
enum PublisherShowcase {
    private struct Record: Decodable {
        let name: String
        let bundle: String
        let source: String
        let description: String?
        let features: [String]
        let screenshots: [String]
    }

    private static let records: [Record] = {
        guard let file = Bundle.main.url(forResource: "PublisherShowcases", withExtension: "json"),
              let data = try? Data(contentsOf: file), data.count <= 512 * 1024 else { return [] }
        return (try? JSONDecoder().decode([Record].self, from: data)) ?? []
    }()

    static func lookup(_ app: TrackedApp) -> AppShowcase? {
        let link = app.sourceURL ?? (app.isLCSign ? TrackedApp.lcSignSite : nil)
        let label = discoveryIdentity(app.sourceEntryName ?? app.name ?? app.displayName)
        let match = records.first { row in
            if !app.repo.isEmpty, let project = repository(row.source), publicURL(row.source)?.host == "github.com" {
                return project == repository(app.repo)
            }
            guard label == discoveryIdentity(row.name), let link, let publisher = publicURL(row.source),
                  publisher == link else { return false }
            return row.bundle.isEmpty || row.bundle.caseInsensitiveCompare(app.bundleId ?? "") == .orderedSame
        }
        guard let match else { return nil }
        let item = AppShowcase(description: match.description,
                               screenshots: appShowcaseScreenshots(match.screenshots, base: nil),
                               features: match.features)
        return item.hasContent ? item : nil
    }
}

/// Optional local preview images for a privately delivered build. The app
/// reads them only from its own resource directory, never from a catalog URL.
enum BundledShowcasePreviews {
    private struct Preview: Decodable {
        let name: String
        let bundle: String?
        let source: String?
        let files: [String]
    }

    private static let records: [Preview] = {
        guard let manifest = Bundle.main.url(forResource: "BundledShowcasePreviews", withExtension: "json"),
              let data = try? Data(contentsOf: manifest), data.count <= 64 * 1024 else { return [] }
        return (try? JSONDecoder().decode([Preview].self, from: data)) ?? []
    }()

    static func screenshots(for app: TrackedApp) -> [AppShowcaseScreenshot] {
        let name = discoveryIdentity(app.sourceEntryName ?? app.displayName)
        let record = records.first { row in
            guard discoveryIdentity(row.name) == name else { return false }
            if let bundle = row.bundle,
               bundle.caseInsensitiveCompare(app.bundleId ?? "") == .orderedSame { return true }
            if let source = row.source, let expected = publicURL(source) {
                if app.sourceURL == expected || app.showcaseURL == expected { return true }
            }
            return row.bundle == nil && row.source == nil
        }
        guard let record else { return [] }
        return record.files.prefix(8).compactMap { name in
            guard name.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,90}$"#, options: .regularExpression) != nil,
                  let url = Bundle.main.url(forResource: name, withExtension: "jpg") else { return nil }
            return AppShowcaseScreenshot(url: url)
        }
    }
}
