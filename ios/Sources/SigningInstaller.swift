import Foundation

enum SigningInstaller: String, CaseIterable {
    case sideStore, feather, lcSign, share

    var titleKey: String {
        switch self {
        case .sideStore: return "installer-sidestore"
        case .feather: return "installer-feather"
        case .lcSign: return "installer-lcsign"
        case .share: return "installer-share"
        }
    }

    func link(for download: URL) -> URL? {
        guard let source = publicURL(download.absoluteString)?.absoluteString else { return nil }
        switch self {
        case .sideStore:
            let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            guard let encoded = source.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            return URL(string: "sidestore://install?url=" + encoded)
        case .feather:
            // Feather reads the original HTTPS URL from the rest of the path, including its query string.
            return URL(string: "feather://install/" + source)
        case .lcSign, .share:
            return nil
        }
    }
}
