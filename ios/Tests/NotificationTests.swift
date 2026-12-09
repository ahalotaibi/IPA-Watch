import XCTest
@testable import IPAWatch

final class NotificationTests: XCTestCase {
    @MainActor
    func testITorrentMatchingPackageIsQuietAndVerifiedUpdateAlertsOnlyOnce() async throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/XITRIX/iTorrent/releases/download/v2.3.0-1/iTorrent.ipa"))
        let bundle = "com.xitrix.iTorrent2"
        let release = Release(tag: "2.3.0-1", url: url, assets: [.init(name: "iTorrent.ipa", url: url)],
                              channel: .stable,
                              verifiedPackage: .init(bundleID: bundle, version: "2.3.0", build: "1", assetURL: url))
        for (installed, count) in [("2.3.0", 0), ("2.2.0", 1)] {
            let defaults = try makeDefaults()
            let delivery = FakeNotifications()
            delivery.access = FakeNotifications.allowed
            defaults.set(true, forKey: "ipa-watch-notifications")
            let app = TrackedApp(repo: "xitrix/itorrent", installed: installed, latest: release,
                                 channel: .stable, bundleId: bundle, installedBuild: "1")
            defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
            let store = WatchStore(defaults: defaults, notificationDelivery: delivery)
            XCTAssertEqual(store.updateCount, count)
            await store.syncNotifications(alerting: [app.id]).value
            await store.syncNotifications(alerting: [app.id]).value
            let reopened = WatchStore(defaults: defaults, notificationDelivery: delivery)
            await reopened.syncNotifications(alerting: [app.id]).value
            XCTAssertEqual(delivery.submittedVersions, count == 0 ? [] : ["2.3.0 (1)"])
        }
    }

    @MainActor
    func testPermissionAndTestNotification() async throws {
        let defaults = try makeDefaults()
        let delivery = FakeNotifications()
        let store = WatchStore(defaults: defaults, notificationDelivery: delivery)
        await store.setNotifications(true)
        XCTAssertTrue(store.notifications)
        XCTAssertTrue(store.notificationAccess.canDeliver)
        XCTAssertTrue(store.notificationAccess.canBadge)
        XCTAssertEqual(delivery.permissionRequests, 1)
        await store.testNotification()
        XCTAssertEqual(delivery.testsSubmitted, 1)
        XCTAssertEqual(store.testNotificationStatus, "notification-test-scheduled")
        store.confirmTestDelivery()
        XCTAssertEqual(store.testNotificationStatus, "notification-test-delivered")
        XCTAssertTrue(defaults.bool(forKey: "ipa-watch-notifications"))
    }

    @MainActor
    func testDeduplicatesUpdatesAndClearsBadgeAfterInstallation() async throws {
        let defaults = try makeDefaults()
        let delivery = FakeNotifications()
        delivery.access = FakeNotifications.allowed
        defaults.set(true, forKey: "ipa-watch-notifications")
        let app = trackedApp(installed: "1.0", latest: "v2.0")
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults, notificationDelivery: delivery)
        let initial = store.syncNotifications(alerting: [app.id])
        _ = store.syncNotifications(alerting: [app.id, app.id])
        await initial.value
        await store.syncNotifications(alerting: [app.id]).value
        XCTAssertEqual(delivery.submittedVersions, ["2.0 (1)"])
        XCTAssertEqual(delivery.badges, [1])
        store.recordVersionForInstallation("v2.0", for: app.id)
        XCTAssertEqual(store.apps.first?.markableVersion, "v2.0")
        XCTAssertEqual(store.updateCount, 1)
        store.markInstalled(app.id, version: "v2.0")
        await store.syncNotifications().value
        XCTAssertEqual(store.updateCount, 0)
        XCTAssertEqual(delivery.badges, [1, 0])
        let restored = WatchStore(defaults: defaults, notificationDelivery: delivery)
        XCTAssertEqual(restored.apps.first?.installed, "2.0")
        XCTAssertTrue(restored.apps.first?.wasNotified(about: "v2.0\n1") == true)
        XCTAssertFalse(restored.apps.first?.wasNotified(about: "v2.0\n2") == true)
        XCTAssertTrue(restored.notifications)
    }

    @MainActor
    func testKeepsNewerUpdateAfterConfirmingAnOlderDownload() throws {
        let defaults = try makeDefaults()
        var app = trackedApp(installed: "1.0", latest: "3.0")
        app.lastNotified = "2.0"
        app.recordNotification(for: "3.0")
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults, notificationDelivery: FakeNotifications())
        store.recordVersionForInstallation("2.0", for: app.id)
        store.markInstalled(app.id, version: "3.0")
        XCTAssertEqual(store.apps.first?.installed, "1.0")
        store.markInstalled(app.id, version: "2.0")
        XCTAssertEqual(store.updateCount, 1)
        XCTAssertEqual(store.apps.first?.installed, "2.0")
        XCTAssertTrue(store.apps.first?.wasNotified(about: "v2.0.0") == true)
    }

    @MainActor
    func testAnUpdateInstalledOutsideTheAppClearsTheCounterAndBadge() async throws {
        let defaults = try makeDefaults()
        let delivery = FakeNotifications()
        delivery.access = FakeNotifications.allowed
        let app = trackedApp(installed: "2.2", latest: "2.3.2")
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults, notificationDelivery: delivery)
        await store.syncNotifications().value
        XCTAssertNil(store.apps.first?.downloadedVersion)
        XCTAssertEqual(store.apps.first?.markableVersion, "2.3.2")
        store.markInstalled(app.id, version: "2.3.2")
        await store.syncNotifications().value
        XCTAssertEqual(store.updateCount, 0)
        XCTAssertEqual(delivery.badges, [1, 0])
    }

    @MainActor
    func testDenialDoesNotSubmitTestOrBadge() async throws {
        let delivery = FakeNotifications()
        delivery.access = NotificationAccess(authorization: .denied, alerts: false,
                                             notificationCenter: false, badges: false)
        let store = WatchStore(defaults: try makeDefaults(), notificationDelivery: delivery)
        await store.testNotification()
        await store.syncNotifications().value
        XCTAssertEqual(store.testNotificationStatus, "notificationsDenied")
        XCTAssertEqual(delivery.testsSubmitted, 0)
        XCTAssertTrue(delivery.badges.isEmpty)
    }

    @MainActor
    func testPickerResultImportsAProviderCopy() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "ipa"))
        let store = WatchStore(defaults: try makeDefaults(), notificationDelivery: FakeNotifications())
        await store.importFiles([fixture], isIPA: true)
        XCTAssertEqual(store.importCount, 1)
        XCTAssertEqual(store.apps.first?.importedVersion, "2.3.4")
        XCTAssertEqual(store.apps.first?.name, "Demo Watch")
    }

    @MainActor
    func testHomeScreenBadgePreferenceClearsIconAndKeepsUpdateAlerts() async throws {
        let defaults = try makeDefaults()
        let delivery = FakeNotifications()
        delivery.access = FakeNotifications.allowed
        defaults.set(true, forKey: "ipa-watch-notifications")
        let app = trackedApp(installed: "1.0", latest: "2.0")
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults, notificationDelivery: delivery)

        XCTAssertTrue(store.homeScreenBadge)
        await store.syncNotifications().value
        store.setHomeScreenBadge(false)
        await store.syncNotifications().value
        XCTAssertEqual(delivery.badges, [1, 0])
        XCTAssertEqual(store.updateCount, 1)
        XCTAssertTrue(store.notifications)

        let reopened = WatchStore(defaults: defaults, notificationDelivery: delivery)
        XCTAssertFalse(reopened.homeScreenBadge)
        await reopened.syncNotifications(alerting: [app.id]).value
        XCTAssertEqual(delivery.badges.last, 0)
        XCTAssertEqual(delivery.submittedVersions, ["2.0 (1)"])
        XCTAssertEqual(reopened.updateCount, 1)

        delivery.access = NotificationAccess(authorization: .authorized, alerts: true,
                                             notificationCenter: true, badges: false)
        let writesWhileDisabled = delivery.badges.count
        reopened.setHomeScreenBadge(true)
        await reopened.syncNotifications().value
        XCTAssertEqual(delivery.badges.count, writesWhileDisabled)
        delivery.access = FakeNotifications.allowed
        await reopened.syncNotifications().value
        XCTAssertEqual(delivery.badges.last, 1)
        XCTAssertTrue(WatchStore(defaults: defaults, notificationDelivery: delivery).homeScreenBadge)
    }

    private func makeDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "IPAWatch.NotificationTests." + UUID().uuidString))
    }

    private func trackedApp(installed: String, latest: String) -> TrackedApp {
        let url = URL(string: "https://github.com/sample/app/releases")!
        let package = VerifiedPackage(bundleID: "com.example.app", version: VersionParts(latest)?.version ?? latest,
                                      build: "1", assetURL: url)
        var release = Release(tag: latest, url: url, assets: [])
        release.verifiedPackage = package
        return TrackedApp(repo: "sample/app", installed: installed, latest: release, channel: .stable)
    }
}

@MainActor
private final class FakeNotifications: NotificationDelivery {
    static let allowed = NotificationAccess(authorization: .authorized, alerts: true,
                                            notificationCenter: true, badges: true)
    var access = NotificationAccess.undetermined
    var permissionRequests = 0
    var testsSubmitted = 0
    var submittedVersions: [String] = []
    var badges: [Int] = []

    func settings() async -> NotificationAccess { access }

    func requestPermission() async throws {
        permissionRequests += 1
        access = Self.allowed
    }

    func setBadgeCount(_ count: Int) async throws { badges.append(count) }

    func postUpdate(_ update: UpdateNotice) async throws {
        submittedVersions.append(update.version)
    }

    func postTest() async throws { testsSubmitted += 1 }
}
