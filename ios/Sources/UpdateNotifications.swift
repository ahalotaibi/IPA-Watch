import CryptoKit
import Foundation
import UIKit
import UserNotifications

struct NotificationAccess: Equatable {
    let authorization: UNAuthorizationStatus
    let alerts: Bool
    let notificationCenter: Bool
    let badges: Bool

    static let undetermined = NotificationAccess(authorization: .notDetermined, alerts: false,
                                                  notificationCenter: false, badges: false)

    var canDeliver: Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return alerts || notificationCenter
        default: return false
        }
    }

    var canBadge: Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return badges
        default: return false
        }
    }

    var summaryKey: String {
        if authorization == .notDetermined { return "notifications-not-requested" }
        if !canDeliver { return "notifications-blocked" }
        if !alerts { return "notifications-quiet" }
        return "notifications-allowed"
    }
}

struct UpdateNotice {
    let id: String
    let appID: String
    let name: String
    let installed: String
    let version: String
    let iconData: Data?
    let iconURL: URL?
}

@MainActor
protocol NotificationDelivery {
    func settings() async -> NotificationAccess
    func requestPermission() async throws
    func setBadgeCount(_ count: Int) async throws
    func postUpdate(_ update: UpdateNotice) async throws
    func postTest() async throws
    func clearUpdates(for appID: String) async
}

extension NotificationDelivery {
    func clearUpdates(for appID: String) async {}
}

@MainActor
struct SystemNotificationDelivery: NotificationDelivery {
    static let testID = "ipa-watch-test-notification"
    static let testDelivered = Notification.Name("IPAWatchTestNotificationDelivered")
    static let updateDelivered = Notification.Name("IPAWatchUpdateNotificationDelivered")
    private let center = UNUserNotificationCenter.current()

    func settings() async -> NotificationAccess {
        let settings = await center.notificationSettings()
        return NotificationAccess(authorization: settings.authorizationStatus, alerts: settings.alertSetting == .enabled,
                                  notificationCenter: settings.notificationCenterSetting == .enabled,
                                  badges: settings.badgeSetting == .enabled)
    }

    func requestPermission() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func setBadgeCount(_ count: Int) async throws {
        try await center.setBadgeCount(count)
    }

    func postUpdate(_ update: UpdateNotice) async throws {
        let content = UNMutableNotificationContent()
        content.title = update.name
        let installed = update.installed.isEmpty ? NSLocalizedString("unknown-version", comment: "") : update.installed
        content.body = String(format: NSLocalizedString("Installed %@ · Update %@", comment: ""), installed, update.version)
        content.sound = .default
        content.threadIdentifier = "ipa-watch-updates"
        content.userInfo = ["updateAppID": update.appID]
        let digest = SHA256.hash(data: Data(update.id.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        let icon = await attachment(for: update)
        if let icon { content.attachments = [icon.attachment] }
        defer { if let icon { try? FileManager.default.removeItem(at: icon.file) } }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        try await center.add(UNNotificationRequest(identifier: "ipa-watch-update-" + digest, content: content, trigger: trigger))
    }

    private func attachment(for update: UpdateNotice) async -> (attachment: UNNotificationAttachment, file: URL)? {
        var data = update.iconData
        if data == nil, let iconURL = update.iconURL, publicURL(iconURL.absoluteString) != nil {
            let request = URLRequest(url: iconURL, timeoutInterval: 4)
            if let (file, response) = try? await URLSession.shared.download(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 512_000 {
                data = try? Data(contentsOf: file)
            }
        }
        guard let data, data.count <= 512_000, let image = UIImage(data: data),
              image.size.width <= 1024, image.size.height <= 1024, let png = image.pngData() else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        do {
            try png.write(to: file)
            return (try UNNotificationAttachment(identifier: "app-icon", url: file), file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }

    func clearUpdates(for appID: String) async {
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        center.removePendingNotificationRequests(withIdentifiers: pending.filter {
            $0.content.userInfo["updateAppID"] as? String == appID
        }.map(\.identifier))
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter {
            $0.request.content.userInfo["updateAppID"] as? String == appID
        }.map { $0.request.identifier })
    }

    func postTest() async throws {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("notification-test-title", comment: "")
        content.body = NSLocalizedString("notification-test-body", comment: "")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        try await center.add(UNNotificationRequest(identifier: Self.testID, content: content, trigger: trigger))
    }
}

extension TrackedApp {
    var markableVersion: String? {
        if kind == .github && downloadedPackageVerified != true && release?.verifiedPackage == nil { return nil }
        if let downloadedVersion, !downloadedVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if downloadedRolling != nil || downloadedTweak != nil || isRyukGramRepository { return downloadedVersion }
            let target = VersionParts(downloadedVersion)
            let marketing = versionStatus(installed, downloadedBase ?? target?.version ?? downloadedVersion)
            let comparison = marketing == .current && (downloadedBuild ?? target?.build) != nil
                ? versionStatus(installedBuild ?? "", downloadedBuild ?? target?.build ?? "") : marketing
            if comparison != .current && comparison != .ahead { return downloadedVersion }
        }
        return hasUpdate ? release?.tag : nil
    }

    func wasNotified(about version: String) -> Bool {
        let history = (notifiedReleases ?? []) + (lastNotified.map { [$0] } ?? [])
        return history.contains { $0 == version || versionStatus($0, version) == .current }
    }

    mutating func recordNotification(for version: String) {
        guard !wasNotified(about: version) else { return }
        var history = notifiedReleases ?? []
        if let lastNotified, !history.contains(lastNotified) { history.append(lastNotified) }
        history.append(version)
        notifiedReleases = history
        lastNotified = version
    }
}
