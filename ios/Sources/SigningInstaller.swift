import Foundation

enum SigningInstaller: String, CaseIterable {
    case sideStore, altStore, feather, lcSign, share

    var titleKey: String {
        switch self {
        case .sideStore: return "installer-sidestore"
        case .altStore: return "installer-altstore"
        case .feather: return "installer-feather"
        case .lcSign: return "installer-lcsign"
        case .share: return "installer-share"
        }
    }

    func handoff(for asset: Release.Asset, verified package: VerifiedPackage) -> URL? {
        guard package.assetURL == asset.url, self == .feather else { return nil }
        return link(for: asset.url)
    }

    func needsLocalIPA(for asset: Release.Asset, bundleID: String?) -> Bool {
        guard self == .sideStore || self == .altStore, let bundleID else { return false }
        // SideStore's remote install falls back to the URL filename for identity.
        // Its file import instead reads the main application's Info.plist.
        return asset.url.deletingPathExtension().lastPathComponent != bundleID
    }

    func sourceLink(for catalog: URL) -> URL? {
        guard self == .sideStore || self == .altStore,
              let source = publicURL(catalog.absoluteString) else { return nil }
        var components = URLComponents()
        components.scheme = self == .sideStore ? "sidestore" : "altstore"
        components.host = "source"
        components.queryItems = [URLQueryItem(name: "url", value: source.absoluteString)]
        return components.url
    }

    func link(for download: URL) -> URL? {
        guard let source = publicURL(download.absoluteString)?.absoluteString else { return nil }
        switch self {
        case .sideStore, .altStore:
            let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            guard let url = source.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            return URL(string: (self == .sideStore ? "sidestore" : "altstore") + "://install?url=" + url)
        case .feather:
            // Feather reads the original HTTPS URL from the rest of the path, including its query string.
            return URL(string: "feather://install/" + source)
        case .lcSign, .share:
            return nil
        }
    }
}
