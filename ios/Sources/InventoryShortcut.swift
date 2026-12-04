import AppIntents
import Foundation

enum InventoryShortcut {
    static let pendingKey = "ipa-watch-shortcut-inventory"
    static let received = Notification.Name("org.ipawatch.shortcut-inventory")
    static let name = "IPA Watch Load Apps"

    static var runURL: URL? {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        return components.url
    }

    static func read(_ input: String) throws -> [InstalledAppRecord] {
        guard input.utf8.count <= 240_000 else { throw ImportError.invalidSource }
        let rows = input.split(whereSeparator: \.isNewline)
        guard !rows.isEmpty, rows.count <= 500 else { throw ImportError.invalidSource }
        let entries = try rows.map { row in
            let fields = row.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard fields.count == 3, !fields[0].isEmpty, fields[0].count <= 240,
                  WatchStore.validSearchBundleID(fields[1]) != nil else { throw ImportError.invalidSource }
            return InstalledAppRecord(bundleIdentifier: fields[1], originalBundleIdentifier: nil,
                                      name: fields[0], installedVersion: VersionParts(fields[2])?.version,
                                      installedBuildVersion: nil, installedTweakVersion: nil,
                                      installedTweakBuildVersion: nil)
        }
        guard Set(entries.map { $0.bundleId.lowercased() }).count == entries.count else {
            throw ImportError.invalidSource
        }
        return entries
    }
}

struct ReviewScannedAppsIntent: AppIntent {
    static let title: LocalizedStringResource = "Review Scanned Apps in IPA Watch"
    static let description = IntentDescription("Preview an installed-app list from a trusted shortcut before choosing which apps to track.")
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "App list (Name | Bundle ID | Version)")
    var appList: String

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try InventoryShortcut.read(appList)
        UserDefaults.standard.set(appList, forKey: InventoryShortcut.pendingKey)
        NotificationCenter.default.post(name: InventoryShortcut.received, object: nil)
        return .result()
    }
}
