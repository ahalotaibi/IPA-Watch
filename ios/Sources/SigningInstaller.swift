import Foundation

enum SigningInstaller: String, CaseIterable {
    case sideStore, altStore, feather, lcSign, share

    var titleKey: String {
        switch self {
        case .sideStore: return "installer-sidestore-file"
        case .altStore: return "installer-altstore-file"
        case .feather: return "installer-feather"
        case .lcSign: return "installer-lcsign"
        case .share: return "installer-share"
        }
    }

    func handoff(for asset: Release.Asset, verified package: VerifiedPackage) -> URL? {
        guard package.assetURL == asset.url, self == .feather else { return nil }
        return link(for: asset.url)
    }

    func link(for download: URL) -> URL? {
        guard let source = publicURL(download.absoluteString)?.absoluteString else { return nil }
        switch self {
        case .feather:
            // Feather reads the original HTTPS URL from the rest of the path, including its query string.
            return URL(string: "feather://install/" + source)
        case .sideStore, .altStore, .lcSign, .share:
            return nil
        }
    }
}
