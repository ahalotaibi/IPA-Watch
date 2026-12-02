import CryptoKit
import Foundation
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

@MainActor
protocol NotificationDelivery {
    func settings() async -> NotificationAccess
    func requestPermission() async throws
    func setBadgeCount(_ count: Int) async throws
    func postUpdate(id: String, name: String, version: String) async throws
    func postTest() async throws
}

@MainActor
struct SystemNotificationDelivery: NotificationDelivery {
    static let testID = "ipa-watch-test-notification"
    static let testDelivered = Notification.Name("IPAWatchTestNotificationDelivered")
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

    func postUpdate(id: String, name: String, version: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("notification-update-title", comment: "")
        content.body = String(format: NSLocalizedString("%@ %@ is available.", comment: ""), name, version)
        content.sound = .default
        content.threadIdentifier = "ipa-watch-updates"
        let digest = SHA256.hash(data: Data(id.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        try await center.add(UNNotificationRequest(identifier: "ipa-watch-update-" + digest, content: content, trigger: nil))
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
        if let downloadedVersion, !downloadedVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if downloadedTweak != nil || isRyukGramRepository { return downloadedVersion }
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
