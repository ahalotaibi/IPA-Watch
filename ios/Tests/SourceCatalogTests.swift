import XCTest
@testable import IPAWatch

final class SourceCatalogTests: XCTestCase {
    private func catalogData(name: String, apps: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["name": name, "apps": apps])
    }

    private func entry(name: String, bundle: String) -> [String: Any] {
        ["name": name, "bundleIdentifier": bundle,
         "versions": [["version": "1.0", "downloadURL": "https://example.com/\(bundle).ipa"]]]
    }

    func testCatalogPreviewCountsProgramsWithoutTrackingThem() throws {
        let data = try catalogData(name: "Alan's Gigantic Repo",
                                   apps: [entry(name: "Alpha", bundle: "com.example.alpha"),
                                          entry(name: "Beta", bundle: "com.example.beta")])
        let apps = try sourceApps(data, url: URL(string: "https://fastsign.dev/repo.json"))
        XCTAssertEqual(apps.count, 2)
        XCTAssertEqual(apps.first?.catalogTitle, "Alan's Gigantic Repo")
        XCTAssertEqual(apps.first?.catalogGroup, "https://fastsign.dev/repo.json")
        // A saved catalog contributes source entries only, never tracked app cards.
        XCTAssertFalse(apps.contains(where: \.inMyApps))
    }

    func testCatalogFileUsesTheFileNameAsItsIdentity() throws {
        let data = try catalogData(name: "Local Repo", apps: [entry(name: "Alpha", bundle: "com.example.alpha")])
        let apps = try sourceApps(data, filename: "My Repo.json")
        XCTAssertEqual(apps.first?.catalogID, "file:my repo.json")
        XCTAssertEqual(apps.first?.catalogTitle, "Local Repo")
    }

    func testCatalogErrorsAreDistinctForSizeAndFormat() throws {
        let oversized = Data(repeating: 0x20, count: 8 * 1024 * 1024 + 1)
        XCTAssertThrowsError(try sourceApps(oversized)) { error in
            guard case ImportError.sourceTooLarge = error else {
                return XCTFail("Expected sourceTooLarge, got \(error)")
            }
        }
        XCTAssertThrowsError(try sourceApps(Data("{".utf8))) { error in
            guard case ImportError.sourceFormat = error else {
                return XCTFail("Expected sourceFormat, got \(error)")
            }
        }
        XCTAssertThrowsError(try sourceApps(Data("{\"apps\":{}}".utf8))) { error in
            guard case ImportError.sourceFormat = error else {
                return XCTFail("Expected sourceFormat, got \(error)")
            }
        }
        let many = (0...500).map { entry(name: "App \($0)", bundle: "com.example.app\($0)") }
        XCTAssertThrowsError(try sourceApps(try catalogData(name: "Too Many", apps: many))) { error in
            guard case ImportError.sourceTooLarge = error else {
                return XCTFail("Expected sourceTooLarge, got \(error)")
            }
        }
    }

    func testNotificationVersionRequiresVerificationAndIsRecordedOnce() {
        let asset = Release.Asset(name: "App.ipa", url: URL(string: "https://example.com/App.ipa")!)
        let page = URL(string: "https://github.com/owner/repo")!
        let unverified = Release(tag: "2.0", url: page, assets: [asset])
        let unverifiedApp = TrackedApp(repo: "owner/repo", installed: "1.0", latest: unverified, channel: .stable)
        XCTAssertNil(unverifiedApp.markableVersion)

        let verified = VerifiedPackage(bundleID: "com.example.app", version: "2.0", build: "2",
                                       assetURL: asset.url)
        let release = Release(tag: "2.0", url: page, assets: [asset], verifiedPackage: verified)
        var app = TrackedApp(repo: "owner/repo", installed: "1.0", latest: release, channel: .stable)
        XCTAssertEqual(app.markableVersion, "2.0")

        app.recordNotification(for: "2.0")
        XCTAssertTrue(app.wasNotified(about: "2.0"))
        XCTAssertTrue(app.wasNotified(about: "2.0.0"))
        XCTAssertFalse(app.wasNotified(about: "3.0"))
        app.recordNotification(for: "2.0")
        XCTAssertEqual(app.notifiedReleases, ["2.0"])
    }

    func testSourceMissingRecordStaysInMyApps() {
        let app = TrackedApp(repo: "", installed: "1.0", latest: nil, provider: .ipa,
                             name: "Car App", bundleId: "com.example.car", sourceMissing: true)
        XCTAssertTrue(app.inMyApps)
        XCTAssertFalse(app.monitorsUpdates)
    }

    func testTrackedRecordIdentityMatchesBundleVariant() {
        let a = TrackedApp(repo: "", installed: "1.0", latest: nil, provider: .source,
                           name: "App", bundleId: "com.example.app")
        let b = TrackedApp(repo: "", installed: "2.0", latest: nil, provider: .ipa,
                           name: "App Renamed", bundleId: "com.example.app")
        let c = TrackedApp(repo: "", installed: "1.0", latest: nil, provider: .source,
                           name: "App", bundleId: "com.example.app.other")
        XCTAssertTrue(a.sameTrackedRecord(as: b))
        XCTAssertFalse(a.sameTrackedRecord(as: c))
        XCTAssertTrue(a.isDistinctVariant(from: c))
    }

    func testIsAppIPAFiltersTvOSAndTestBundles() {
        XCTAssertTrue(isAppIPA("TubeHaus-2.7.0-ipad.ipa"))
        XCTAssertFalse(isAppIPA("TubeHaus-2.7.0-appletv.ipa"))
        XCTAssertFalse(isAppIPA("iCTRL-UITests.ipa"))
        XCTAssertFalse(isAppIPA("AppTests.ipa"))
    }
}
