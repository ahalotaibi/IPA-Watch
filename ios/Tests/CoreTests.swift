import XCTest
import SwiftUI
import UIKit
@testable import IPAWatch

final class CoreTests: XCTestCase {
    func testAppShowcaseImportsPublisherMediaAndPreservesItInCatalogCopy() throws {
        let data = Data(#"""
        {"name":"Publisher","apps":[{"name":"Sample","bundleIdentifier":"org.example.sample",
          "subtitle":" Small tools ","localizedDescription":"Made by the publisher.",
          "screenshots":{"iphone":["./phone.png",{"imageURL":"https://example.org/wide.png","width":1920,"height":1080},
                         "http://example.org/invalid.jpg","https://user:pass@example.org/private.png"],
                         "ipad":["./phone.png"]},"screenshotURLs":["./legacy.jpg"]}]}
        """#.utf8)
        let feed = try XCTUnwrap(URL(string: "https://example.org/source/feed.json"))
        let app = try XCTUnwrap(try sourceApps(data, url: feed).first)
        let details = try XCTUnwrap(app.showcase)
        XCTAssertEqual(details.subtitle, "Small tools")
        XCTAssertEqual(details.description, "Made by the publisher.")
        XCTAssertEqual(details.screenshots.map(\.url.absoluteString), [
            "https://example.org/source/phone.png", "https://example.org/wide.png", "https://example.org/source/legacy.jpg"
        ])
        XCTAssertEqual(details.screenshots[1].aspectRatio, 1920.0 / 1080.0, accuracy: 0.001)
        XCTAssertEqual(app.untrackedCatalogEntry?.showcase, details)
        let roundTrip = try JSONDecoder().decode(TrackedApp.self, from: JSONEncoder().encode(app))
        XCTAssertEqual(roundTrip.showcase, details)
    }


    func testBuildNumbersStayInternalAndResetAcrossReleaseVersions() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/"))
        let next = Release(tag: "1.3.5 (1)", url: url, assets: [], build: "1")
        let old = TrackedApp(repo: "", installed: "1.3.4 (95)", latest: next,
                             provider: .website, sourceURL: url)
        XCTAssertEqual(next.versionLabel, "1.3.5")
        XCTAssertEqual(old.notificationVersionLabel(next), "1.3.5")
        XCTAssertEqual(old.comparison(with: next), .update)

        var current = old
        current.installed = "1.3.5"
        current.installedBuild = "1"
        XCTAssertEqual(current.comparison(with: next), .current)
        let nextBuild = Release(tag: "1.3.5", url: url, assets: [], build: "2")
        XCTAssertEqual(current.comparison(with: nextBuild), .update)
        XCTAssertEqual(nextBuild.versionLabel, "1.3.5")
        let verified = VerifiedPackage(bundleID: "org.ipawatch.app", version: "1.3.5", build: "1", assetURL: url)
        XCTAssertEqual(verified.label, "1.3.5")
        XCTAssertEqual(verified.build, "1")
    }

    @MainActor
    func testMatchingVersionWithoutBuildIsInformational() throws {
        let suite = "ipawatch-build-info-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = try XCTUnwrap(URL(string: "https://example.org/"))
        let release = Release(tag: "1.1.1", url: url, assets: [], build: "14")
        var app = TrackedApp(repo: "", installed: "1.1.1", latest: release,
                             provider: .website, sourceURL: url)
        let store = WatchStore(defaults: defaults)
        XCTAssertEqual(app.comparison(with: release), .buildUnverified)
        XCTAssertNil(store.checkReviewReason(app))
        XCTAssertFalse(app.hasUpdate)
        app.installedBuild = "13"
        XCTAssertTrue(app.hasUpdate)
        app.installedBuild = "14"
        XCTAssertEqual(app.comparison(with: release), .current)
    }

    func testUpToDateCountsMatchingVersionsWithoutVerifiedBuild() {
        let results = Array(repeating: VersionStatus.current, count: 28)
            + Array(repeating: VersionStatus.buildUnverified, count: 2)
        XCTAssertEqual(results.filter(\.countsAsUpToDate).count, 30)
        XCTAssertEqual(results.filter { $0 == .buildUnverified }.count, 2)
        XCTAssertFalse(VersionStatus.update.countsAsUpToDate)
        XCTAssertFalse(VersionStatus.unknown.countsAsUpToDate)
        XCTAssertFalse(VersionStatus.ahead.countsAsUpToDate)
        XCTAssertFalse(VersionStatus.nightlyUnverified.countsAsUpToDate)
    }

    func testInstalledVersionChoiceRequiresVerifiedMatchingBundleAndBuild() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/Test.ipa"))
        let verified = VerifiedPackage(bundleID: "test.match", version: "1.2.3", build: "149", assetURL: url)
        let choice = try XCTUnwrap(InstalledVersionChoice(package: verified, expectedBundle: "TEST.MATCH", assetName: "Test.ipa"))
        XCTAssertEqual(choice.version, "1.2.3")
        XCTAssertEqual(choice.build, "149")
        XCTAssertNil(InstalledVersionChoice(package: verified, expectedBundle: "test.other", assetName: "Test.ipa"))
        let invalid = VerifiedPackage(bundleID: "test.match", version: "1.2.3", build: "unknown", assetURL: url)
        XCTAssertNil(InstalledVersionChoice(package: invalid, expectedBundle: "test.match", assetName: "Test.ipa"))
    }

    @MainActor
    func testDiscoverBuildsOffersVerifiedOptionsWithoutOverwritingInstalledBuild() async throws {
        let suite = "ipawatch-discovery-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try XCTUnwrap(URL(string: "https://example.org/App-A.ipa"))
        let second = try XCTUnwrap(URL(string: "https://example.org/App-B.ipa"))
        var latest = Release(tag: "1.2.3", url: first, assets: [])
        var feed = Release(tag: "1.2.3", url: second, assets: [])
        latest.verifiedPackage = VerifiedPackage(bundleID: "test.match", version: "1.2.3", build: "149", assetURL: first)
        feed.verifiedPackage = VerifiedPackage(bundleID: "test.match", version: "1.2.3", build: "150", assetURL: second)
        let app = TrackedApp(repo: "fixture/app", installed: "1.2.3", latest: latest, feed: feed, channel: .stable, bundleId: "test.match")
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        let options = await store.discoverInstalledVersionChoices(app.id)
        XCTAssertEqual(options.map(\.build), ["150", "149"])
        XCTAssertNil(store.apps.first(where: { $0.id == app.id })?.installedBuild)
    }

    func testWatchThemeIncludesLighthouse() {
        let themes = WatchTheme.allCases
        XCTAssertTrue(themes.contains(.lighthouse), "WatchTheme should include lighthouse case")
        XCTAssertEqual(themes, [.system, .aurora, .snow, .lighthouse, .glass])
        XCTAssertEqual(WatchTheme.lighthouse.rawValue, "lighthouse")
    }

    @MainActor
    func testLighthouseIsNewDefaultButSavedSystemAndLegacyAreKept() {
        XCTAssertEqual(WatchView.resolveTheme(selection: "", legacyAuroraEnabled: nil), .lighthouse)
        XCTAssertEqual(WatchView.resolveTheme(selection: "system", legacyAuroraEnabled: nil), .system)
        XCTAssertEqual(WatchView.resolveTheme(selection: "", legacyAuroraEnabled: true), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "", legacyAuroraEnabled: false), .system)
    }

    func testGlassIsAStandalonePersistedTheme() {
        XCTAssertEqual(WatchView.resolveTheme(selection: "glass", legacyAuroraEnabled: true), .glass)
        XCTAssertEqual(WatchView.resolveTheme(selection: "lighthouse", legacyAuroraEnabled: false), .lighthouse)
        XCTAssertEqual(WatchView.resolveTheme(selection: "", legacyAuroraEnabled: true), .aurora)
    }

    @MainActor
    func testGlassBackgroundPhotoDownsamplesForLocalStorage() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 2200), format: {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            return f
        }()).image { ctx in ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 2200)) }
        let original = try XCTUnwrap(image.pngData())
        let jpeg = try GlassPhotoDisk.resizedJPEG(original)
        let resized = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(resized.size.height, 1920)
        XCTAssertThrowsError(try GlassPhotoDisk.resizedJPEG(Data()))
    }

    func testLighthousePaletteColors() {
        let palette = AuroraPalette.lighthouse
        func colorComponents(_ color: Color) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
            let uiColor = UIColor(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
            return (r, g, b, a)
        }
        let accent = colorComponents(palette.accent)
        XCTAssertEqual(accent.r, 1.0, accuracy: 0.01)
        XCTAssertEqual(accent.g, 0.85, accuracy: 0.01)
        XCTAssertEqual(accent.b, 0.35, accuracy: 0.01)
        let secondary = colorComponents(palette.secondary)
        XCTAssertEqual(secondary.r, 0.45, accuracy: 0.01)
        XCTAssertEqual(secondary.g, 0.65, accuracy: 0.01)
        XCTAssertEqual(secondary.b, 0.85, accuracy: 0.01)
        let base = colorComponents(palette.base)
        XCTAssertEqual(base.r, 0.02, accuracy: 0.01)
        XCTAssertEqual(base.g, 0.035, accuracy: 0.01)
        XCTAssertEqual(base.b, 0.06, accuracy: 0.01)
        let card = colorComponents(palette.card)
        XCTAssertEqual(card.r, 0.04, accuracy: 0.01)
        XCTAssertEqual(card.g, 0.07, accuracy: 0.01)
        XCTAssertEqual(card.b, 0.11, accuracy: 0.01)
        let bar = colorComponents(palette.bar)
        XCTAssertEqual(bar.r, 0.03, accuracy: 0.01)
        XCTAssertEqual(bar.g, 0.055, accuracy: 0.01)
        XCTAssertEqual(bar.b, 0.09, accuracy: 0.01)
    }

    func testRetiredThemesMigrateToAuroraButKeepSnowAndAuroraDistinct() {
        XCTAssertEqual(WatchView.resolveTheme(selection: "cyberpunk", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "midnightHalo", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "neonNightRoad", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "neonPulse", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "neonHorizon", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "aurora", legacyAuroraEnabled: false), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "snow", legacyAuroraEnabled: false), .snow)
        XCTAssertEqual(WatchView.resolveTheme(selection: "lighthouse", legacyAuroraEnabled: false), .lighthouse)
        XCTAssertEqual(WatchView.resolveTheme(selection: "system", legacyAuroraEnabled: true), .system)
        XCTAssertEqual(WatchView.resolveTheme(selection: "unknown", legacyAuroraEnabled: true), .aurora)
        XCTAssertEqual(WatchView.resolveTheme(selection: "unknown", legacyAuroraEnabled: false), .system)
        XCTAssertNotEqual(WatchTheme.aurora.rawValue, WatchTheme.snow.rawValue)
    }

    func testLanguageSelectionAndWritingDirection() {
        let codes = ["en", "ar", "es", "fr", "de", "ja", "ko", "hi", "ur"]
        XCTAssertEqual(WatchLanguage.allCases.map(\.rawValue), codes)
        XCTAssertEqual(WatchLanguage.allCases.filter(\.rightToLeft).map(\.rawValue), ["ar", "ur"])
        XCTAssertEqual(WatchLanguage.resolve("ja", preferred: ["ar-KW"]), .ja)
        XCTAssertEqual(WatchLanguage.resolve("", preferred: ["ur-PK"]), .ur)
        XCTAssertEqual(WatchLanguage.resolve("invalid", preferred: ["fr-FR"]), .fr)
        XCTAssertEqual(WatchLanguage.resolve("invalid", preferred: ["tr-TR"]), .en)
    }

    func testDirectInventoryKeepsSideloadedVersionsAndBuilds() {
        let records = DirectInventory.records(from: [
            ["CFBundleIdentifier": "com.animecloud.rm", "CFBundleDisplayName": "Anime Cloud",
             "CFBundleShortVersionString": "6.5", "CFBundleVersion": "1", "ProfileValidated": true],
            ["CFBundleIdentifier": "com.example.store", "CFBundleShortVersionString": "9.0"],
            ["CFBundleIdentifier": "com.example.beta", "ProfileValidated": true,
             "Entitlements": ["beta-reports-active": true]],
            ["CFBundleIdentifier": "com.husk.app", "ProfileValidated": true]
        ])
        XCTAssertEqual(Set(records.map(\.bundleId)), ["com.animecloud.rm", "com.husk.app"])
        XCTAssertEqual(records.first(where: { $0.bundleId == "com.animecloud.rm" })?.installedVersion, "6.5")
        XCTAssertEqual(records.first(where: { $0.bundleId == "com.animecloud.rm" })?.installedBuildVersion, "1")
        XCTAssertNil(records.first(where: { $0.bundleId == "com.husk.app" })?.installedVersion)
    }

    func testDirectInventoryRecoversOriginalBundleOnlyWithMatchingSigningEvidence() {
        let team = "S3B62JTQJN"
        let signedHusk = "\(team).com.husk.app.\(team)"
        let signedNuvio = "com.nuvio.media.\(team)"
        func entry(_ bundle: String, applicationID: String) -> [String: Any] {
            ["CFBundleIdentifier": bundle, "ProfileValidated": true, "Entitlements": [
                "com.apple.developer.team-identifier": team, "application-identifier": applicationID
            ]]
        }
        let husk = entry(signedHusk, applicationID: "\(team).\(signedHusk)")
        let records = DirectInventory.records(from: [
            husk, entry(signedNuvio, applicationID: "OTHER.\(signedNuvio)")
        ])
        XCTAssertEqual(records.first { $0.bundleIdentifier == signedHusk }?.bundleId, "com.husk.app")
        XCTAssertEqual(records.first { $0.bundleIdentifier == signedNuvio }?.bundleId, signedNuvio)
        let duplicate = "com.husk.app.\(team)"
        XCTAssertEqual(Set(DirectInventory.records(from: [
            husk, entry(duplicate, applicationID: "\(team).\(duplicate)")
        ]).map(\.bundleId)), [signedHusk, duplicate])
    }

    func testSideInstallerShortcutPreservesSignedIdentifiersAndUnknownMetadata() throws {
        let entries = try InventoryShortcut.read("""
        Husk | TEAM.com.husk.app.TEAM | 3.4
        LiveContainer | TEAM.com.kdt.livecontainer.TEAM |
        LiveContainer2 | TEAM.com.kdt.livecontainer2.TEAM | 3.8.14-Release
        """)
        XCTAssertEqual(entries.map(\.bundleId), [
            "TEAM.com.husk.app.TEAM", "TEAM.com.kdt.livecontainer.TEAM", "TEAM.com.kdt.livecontainer2.TEAM"
        ])
        XCTAssertEqual(entries.map(\.installedVersion), ["3.4", nil, "3.8.14"])
        XCTAssertTrue(entries.allSatisfy { $0.originalBundleIdentifier == nil && $0.installedBuildVersion == nil })
        XCTAssertThrowsError(try InventoryShortcut.read("Invalid | not a bundle ID | 3.4"))
        XCTAssertThrowsError(try InventoryShortcut.read("One|com.test.app|1\nTwo|COM.test.app|2"))
    }

    @MainActor
    func testInstalledVersionSaveValidatesBeforeWritingAndPersistsVersionAndBuildTogether() throws {
        let suite = "ipa-watch-version-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = TrackedApp(repo: "example/app", installed: "1.3.5", latest: nil,
                                  channel: .beta, bundleId: "com.example.app", installedBuild: "7")
        defaults.set(try JSONEncoder().encode([original]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        XCTAssertEqual(store.saveInstalledVersion(original.id, version: "1.3.6c", build: "invalid",
                                                  tweak: "", tweakBuild: ""), "version-save-invalid-build")
        XCTAssertEqual(store.apps.first?.installed, "1.3.5")
        XCTAssertEqual(WatchStore(defaults: defaults).apps.first?.installedBuild, "7")
        XCTAssertNil(store.saveInstalledVersion(original.id, version: "1.3.6c", build: "149",
                                               tweak: "", tweakBuild: ""))
        let reopened = try XCTUnwrap(WatchStore(defaults: defaults).apps.first)
        XCTAssertEqual(reopened.id, original.id)
        XCTAssertEqual(reopened.installed, "1.3.6c")
        XCTAssertEqual(reopened.installedBuild, "149")
        XCTAssertEqual(reopened.repo, original.repo)
        XCTAssertEqual(reopened.bundleId, original.bundleId)
        XCTAssertEqual(reopened.selectedChannel, .beta)
    }

    func testVerifiedIPAVersionIsIndependentOfGitHubTag() {
        let url = URL(string: "https://example.com/iCTRL.ipa")!
        let app = TrackedApp(repo: "openminis/ictrl", installed: "1.0.0", latest: nil, installedBuild: "1")
        var release = Release(tag: "v1.98.16", url: url, assets: [])
        release.verifiedPackage = VerifiedPackage(bundleID: "com.openminis.ictrl", version: "1.0.0",
                                                  build: "1", assetURL: url)
        XCTAssertEqual(app.comparison(with: release), .current)
        XCTAssertEqual(app.releaseVersions(release).base?.version, "1.0.0")
        XCTAssertEqual(release.tag, "v1.98.16")
    }

    func testITorrentStableTagIncludesBuildNumber() {
        let tag = "v2.3.0-1"
        let repo = "xitrix/itorrent"
        XCTAssertTrue(ReleaseChannel.stable.matches(tag, repo: repo))
        XCTAssertFalse(ReleaseChannel.stable.matches(tag, prerelease: true, repo: repo))
        XCTAssertFalse(ReleaseChannel.stable.matches(tag, prerelease: false, repo: "other/project"))
        let parts = iTorrentReleaseVersion(tag, repo: repo)
        XCTAssertEqual(parts?.version, "2.3.0")
        XCTAssertEqual(parts?.build, "1")
    }

    @MainActor
    func testLiveESignRebornSourceDiscovery() async throws {
        let app = TrackedApp(repo: "", installed: "6.0", provider: .ipa,
                             name: "ESign Reborn", bundleId: "dev.esignreborn.app")
        let candidates = await SourceDiscovery().find(app, items: [], catalogs: SourceClient(),
                                                       websites: WebsiteClient(), releases: ReleaseClient())
        let match = try XCTUnwrap(verifiedAutomaticSource(app, candidates: candidates))
        XCTAssertEqual(match.url.absoluteString, "https://esignreborn.com/source.json")
        XCTAssertEqual(match.bundleID, "dev.esignreborn.app")
        XCTAssertNotNil(match.release)
        XCTAssertFalse(app.canCheck)
    }

    func testDLiPAFileVersionRequiresInstallationEvidence() throws {
        let url = try XCTUnwrap(URL(string: "https://dlipa.example/source.json"))
        let release = Release(tag: "1.4", url: url, assets: [], build: "14")
        var app = TrackedApp(repo: "", installed: "", latest: release, provider: .source,
                             name: "DLiPA", bundleId: "com.example.dlipa", sourceURL: url,
                             importedVersion: "1.2", importedBuild: "12")
        let source = DiscoveryCandidate(kind: .source, url: url, name: "DLiPA",
            developer: "DLiPA Labs", iconURL: nil, release: release,
            reliable: true, bundleID: "com.example.dlipa")
        XCTAssertEqual(verifiedAutomaticSource(app, candidates: [source])?.url, url)
        XCTAssertFalse(app.isInstalled)
        XCTAssertFalse(app.hasUpdate)
        app.installed = "1.2"
        app.installedBuild = "12"
        XCTAssertTrue(app.hasUpdate)
        app.name = "DLiPA Plus"
        app.bundleId = "com.example.dlipa.plus"
        XCTAssertNil(verifiedAutomaticSource(app, candidates: [source]))
    }

    func testSigningDestinationsPreserveTheExactIPAURL() throws {
        let ipa = try XCTUnwrap(URL(string: "https://example.com/My+App.ipa?token=a%2Bb&data=1"))
        for (installer, scheme) in [(SigningInstaller.sideStore, "sidestore"), (.altStore, "altstore")] {
            let handoff = try XCTUnwrap(installer.link(for: ipa))
            let target = try XCTUnwrap(URLComponents(url: handoff, resolvingAgainstBaseURL: false))
            XCTAssertEqual(target.scheme, scheme)
            XCTAssertEqual(target.host, "install")
            XCTAssertEqual(target.queryItems, [URLQueryItem(name: "url", value: ipa.absoluteString)])
            XCTAssertNil(installer.link(for: URL(fileURLWithPath: "/tmp/Husk.ipa")))
        }
        let asset = Release.Asset(name: "Husk.ipa", url: ipa)
        let package = VerifiedPackage(bundleID: "com.husk.app", version: "3.4", build: "149", assetURL: ipa)
        XCTAssertNil(SigningInstaller.sideStore.handoff(for: asset, verified: package))
        XCTAssertNil(SigningInstaller.altStore.handoff(for: asset, verified: package))
        XCTAssertNil(SigningInstaller.lcSign.handoff(for: asset, verified: package))
        XCTAssertEqual(SigningInstaller.feather.handoff(for: asset, verified: package)?.absoluteString,
                       "feather://install/" + ipa.absoluteString)
        XCTAssertEqual(SigningInstaller.feather.link(for: ipa)?.absoluteString, "feather://install/" + ipa.absoluteString)
        XCTAssertNil(SigningInstaller.lcSign.link(for: ipa))
        XCTAssertNil(SigningInstaller.sideStore.link(for: URL(fileURLWithPath: "/tmp/a.ipa")))
    }
    func testStoreHandoffCanOpenCatalogWhenRemoteFilenameDiffersFromBundleIdentifier() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/releases/Husk.ipa"))
        let asset = Release.Asset(name: "Husk.ipa", url: url)
        let matchingURL = try XCTUnwrap(URL(string: "https://example.com/releases/com.husk.app.ipa?download=1"))
        let matchingAsset = Release.Asset(name: "Husk.ipa", url: matchingURL)
        let catalog = try XCTUnwrap(URL(string: "https://itslevii.dev/repo.json"))
        for installer in [SigningInstaller.sideStore, .altStore] {
            XCTAssertTrue(installer.needsLocalIPA(for: asset, bundleID: "com.husk.app"))
            XCTAssertFalse(installer.needsLocalIPA(for: matchingAsset, bundleID: "com.husk.app"))
            XCTAssertFalse(installer.needsLocalIPA(for: asset, bundleID: nil))
            let link = try XCTUnwrap(installer.sourceLink(for: catalog))
            let components = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.scheme, installer == .sideStore ? "sidestore" : "altstore")
            XCTAssertEqual(components.host, "source")
            XCTAssertEqual(components.queryItems, [URLQueryItem(name: "url", value: catalog.absoluteString)])
        }
        XCTAssertFalse(SigningInstaller.feather.needsLocalIPA(for: asset, bundleID: "com.husk.app"))
    }

    func testPackageVariantSeparatesASJTokAndRejectsStandaloneSideStore() throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/asjrx/ASJTok/releases/download/v1.4.1/ASJTok-1.4.1_47.6.0-plugins.ipa"))
        let asset = Release.Asset(name: "ASJTok-1.4.1_47.6.0-plugins.ipa", url: url)
        var release = Release(tag: "v1.4.1", url: url, assets: [asset])
        release.verifiedPackage = VerifiedPackage(bundleID: "com.zhiliaoapp.musically", version: "47.6.0",
                                                  build: "476038", assetURL: url)
        var app = TrackedApp(repo: "asjrx/asjtok", installed: "1.4.1", latest: release)
        XCTAssertEqual(app.packageVariantReview(release), "ipa-package-selection-needed")
        app.preferredIPAName = "ASJTok-1.4_47.6.0-plugins.ipa"
        XCTAssertEqual(app.selectedPackage(release)?.url, url)
        XCTAssertEqual(app.packageVariantReview(release), "asjtok-versions-unverified")
        XCTAssertFalse(app.hasUpdate)
        app.installed = "47.6"
        app.installedBuild = "476038"
        app.installedTweak = "1.4.1"
        XCTAssertNil(app.packageVariantReview(release))
        XCTAssertFalse(app.hasUpdate)

        let combined = TrackedApp(repo: "sidestore/sidestore", installed: "3.8.14", latest: release,
                                  name: "LiveContainer + SideStore", bundleId: "com.kdt.livecontainer")
        XCTAssertEqual(combined.packageVariantReview(release), "combined-source-required")
        XCTAssertEqual(combined.comparison(with: release), .unknown)
    }

    func testAppStoreDoesNotCompareImportedAPTVVersion() throws {
        let url = try XCTUnwrap(URL(string: "https://apps.apple.com/kw/app/aptv/id1630403500"))
        let release = Release(tag: "1.5.14", url: url, assets: [])
        var app = TrackedApp(repo: "", installed: "1.5.13", latest: release, provider: .website,
                             name: "APTV", bundleId: "com.kimen.aptvpro", sourceURL: url, importedVersion: "9.4.5")
        app.officialStoreInstallation = true
        XCTAssertFalse(app.canUseImportedVersion)
        XCTAssertFalse(app.hasUpdate)
        let restored = try JSONDecoder().decode(TrackedApp.self, from: JSONEncoder().encode(app))
        XCTAssertEqual(restored.installed, "1.5.13")
        XCTAssertEqual(restored.importedVersion, "9.4.5")
        XCTAssertEqual(restored.sourceURL, url)
        app.importedVersion = nil
        XCTAssertTrue(app.hasUpdate)
    }

    func testRepository() {
        XCTAssertEqual(repository(" https://github.com/SideStore/SideStore.git/ "), "sidestore/sidestore")
        for invalid in ["a/..", "a/.git", "a/b/releases", "https://elsewhere.example/a/b"] {
            XCTAssertNil(repository(invalid))
        }
    }

    func testVersions() {
        let cases: [(String, String, VersionStatus)] = [
            ("1.9", "v1.10", .update), ("1.2", "v1.2.0+build", .current),
            ("2.0", "1.9", .ahead), ("1.0-rc.2", "1.0-rc.10", .update),
            ("1.0-rc.10", "1.0", .update), ("1.0-alpha", "1.0-2", .ahead),
            ("", "1", .unknown), ("nightly-2", "nightly-1", .unknown),
            ("nightly", "nightly", .current), ("9007199254740992", "9007199254740993", .update)
        ]
        for (installed, latest, expected) in cases {
            XCTAssertEqual(versionStatus(installed, latest), expected)
        }
    }

    func testReleaseAndLocalDataRoundTrip() throws {
        let data = Data(#"{"tag_name":"v2","html_url":"https://github.com/a/b/releases/tag/v2","assets":[{"name":"App.ipa","browser_download_url":"https://github.com/a/b/releases/download/v2/App.ipa"}]}"#.utf8)
        let release = try JSONDecoder().decode(Release.self, from: data)
        let app = TrackedApp(repo: "a/b", installed: "1", latest: release)
        let restored = try JSONDecoder().decode(TrackedApp.self, from: JSONEncoder().encode(app))
        XCTAssertEqual(restored.latest?.assets.first?.name, "App.ipa")
        XCTAssertEqual(restored.installed, "1")
        XCTAssertEqual(restored.latest?.tag, "v2")
        XCTAssertNil(restored.feed)
    }

    func testRateLimitHeadersAndSecondaryLimit() throws {
        let url = try XCTUnwrap(URL(string: "https://api.github.com"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000120", "Retry-After": "30"]
        let exhausted = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
        let reset = try XCTUnwrap(RateLimit(response: exhausted, message: "", now: now))
        XCTAssertFalse(reset.limited)
        XCTAssertEqual(reset.retryAt, now.addingTimeInterval(120))
        let forbidden = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil))
        XCTAssertNil(RateLimit(response: forbidden, message: "Forbidden", now: now))
        let secondary = try XCTUnwrap(RateLimit(response: forbidden, message: "secondary rate limit", now: now))
        XCTAssertEqual(secondary.retryAt, now.addingTimeInterval(60))
    }

    func testAtomUsesTheReleaseLinkAndDecodesTheTag() {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry><link rel="alternate" href="https://github.com/other/repo/releases/tag/wrong"/></entry>
          <entry>
            <title>A title that is not the tag</title>
            <link rel="alternate" href="https://github.com/a/b/releases/tag/v2%2Fbeta"/>
          </entry>
        </feed>
        """
        let feed = AtomRelease.parse(Data(xml.utf8), repo: "a/b", checked: Date(), channel: .beta)
        XCTAssertEqual(feed?.tag, "v2/beta")
        XCTAssertEqual(feed?.assets.count, 0)
        XCTAssertNil(AtomRelease.parse(Data(xml.utf8), repo: "missing/repo", checked: Date()))
    }

    func testRealFeedEntriesForSideStoreAndLiveContainer() throws {
        struct Sample: Decodable {
            struct Entry: Decodable { let title: String; let url: String }
            let repo: String
            let stable: String
            let entries: [Entry]
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "release-channels", withExtension: "json"))
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url))
        for sample in samples {
            let entries = sample.entries.map {
                "<entry><title>\($0.title)</title><link rel=\"alternate\" href=\"\($0.url)\"/></entry>"
            }.joined()
            let data = Data("<feed xmlns=\"http://www.w3.org/2005/Atom\">\(entries)</feed>".utf8)
            XCTAssertEqual(AtomRelease.parse(data, repo: sample.repo, checked: Date())?.tag, sample.stable)
            XCTAssertEqual(AtomRelease.parse(data, repo: sample.repo, checked: Date(), channel: .nightly)?.tag, "nightly")
            if sample.repo == "sidestore/sidestore" {
                XCTAssertEqual(AtomRelease.parse(data, repo: sample.repo, checked: Date(), channel: .beta)?.tag, "0.7.0-alpha")
            }
        }
    }

    func testChannelAndLegacyMigrationInputs() throws {
        for tag in ["v2.0.0-beta.2", "v2.0alpha2", "2.0.0-rc.1", "2.0rc1", "nightly", "2.0.0-preview", "2.3.3b"] {
            XCTAssertFalse(ReleaseChannel.stable.matches(tag, prerelease: false), tag)
        }
        XCTAssertTrue(ReleaseChannel.stable.matches("v2.0.0+beta-builder"))
        XCTAssertFalse(ReleaseChannel.stable.matches("2.0.0", prerelease: true))
        let json = Data(#"[{"repo":"a/b","installed":"3.8.13","latest":null}]"#.utf8)
        let existing = try JSONDecoder().decode([TrackedApp].self, from: json)
        XCTAssertEqual(existing.first?.installed, "3.8.13")
        XCTAssertEqual(existing.first?.selectedChannel, .stable)
    }

    func testExpiredSuccessfulResetDoesNotRestartCooldown() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let url = try XCTUnwrap(URL(string: "https://api.github.com"))
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1799999999"]))
        XCTAssertNil(RateLimit(response: response, message: "", now: now))
    }

    func testBulkRepositoriesAndTestAssets() {
        XCTAssertEqual(bulkRepositories("SideStore/SideStore\nhttps://github.com/LiveContainer/LiveContainer.git sidestore/sidestore"),
                       ["sidestore/sidestore", "livecontainer/livecontainer"])
        XCTAssertTrue(isAppIPA("iCTRL.ipa"))
        XCTAssertTrue(isAppIPA("LiveContainer+SideStore.ipa"))
        for file in ["iCTRLUITests-Runner.ipa", "Runner.ipa", "App-Tests.ipa", "app.txt"] {
            XCTAssertFalse(isAppIPA(file))
        }
    }

    func testSourceImportSupportsModernAndLegacyEntries() throws {
        let data = Data("""
        {"apps":[{"name":"Sample","bundleIdentifier":"org.sample","iconURL":"/icon.png",
        "versions":[{"version":"3","downloadURL":"/UITests-Runner.ipa"},{"version":"2","downloadURL":"/Sample.ipa"}]},
        {"name":"Legacy","bundleIdentifier":"org.legacy","version":"1.2","downloadURL":"https://alt.example/App.ipa"},
        {"name":"Sample","bundleIdentifier":"org.sample"}]}
        """.utf8)
        let imported = try sourceApps(data, url: URL(string: "https://alt.example/catalog.json"))
        XCTAssertEqual(imported.count, 2)
        XCTAssertEqual(imported[0].latest?.tag, "2")
        XCTAssertEqual(imported[0].iconURL?.absoluteString, "https://alt.example/icon.png")
        XCTAssertEqual(imported[1].latest?.tag, "1.2")
    }

    func testReadsIPANameVersionBundleAndIcon() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "ipa"))
        let metadata = try IPAMetadata.read(url)
        XCTAssertEqual(metadata.name, "Demo Watch")
        XCTAssertEqual(metadata.bundleId, "org.example.watch")
        XCTAssertEqual(metadata.version, "2.3.4")
        XCTAssertNotNil(metadata.icon)
    }
}

extension CoreTests {
    @MainActor
    func testISHInstalledInventoryMatchesSourceAndComparesBuilds() async throws {
        let suite = "ipawatch.tests.inventory." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = Data(#"{"apps":[{"name":"iSH","bundleIdentifier":"app.ish.iSH","versions":[{"version":"1.3.2","downloadURL":"https://github.com/ish-app/ish/releases/download/builds/494/iSH.ipa"}]}]}"#.utf8)
        let source = try sourceApps(catalog)
        XCTAssertFalse(source[0].isInstalled)
        XCTAssertNil(source[0].release?.build)
        XCTAssertThrowsError(try InstalledAppRecord.read(catalog))
        defaults.set(try JSONEncoder().encode(source), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        let inventory = Data(#"{"installedApps":[{"bundleIdentifier":"app.ish.iSH.resigned","originalBundleIdentifier":"app.ish.iSH","installedVersion":"1.3.2","installedBuildVersion":"494"},{"bundleIdentifier":"com.example.unknown"}]}"#.utf8)
        XCTAssertEqual(store.mergeInventory(try InstalledAppRecord.read(inventory)), 2)
        XCTAssertEqual(store.apps.count, 2)
        let app = try XCTUnwrap(store.apps.first)
        XCTAssertTrue(app.isInstalled)
        XCTAssertEqual(app.kind, .source)
        XCTAssertEqual(app.installedBuild, "494")
        var candidate = try XCTUnwrap(app.release)
        candidate.build = "494"
        XCTAssertEqual(app.comparison(with: candidate), .current)
        candidate.build = "495"
        XCTAssertEqual(app.comparison(with: candidate), .update)
        XCTAssertEqual(store.apps[1].comparison(with: candidate), .unknown)
        XCTAssertEqual(WatchStore(defaults: defaults).apps.first?.installedBuild, "494")
    }
}

extension CoreTests {
    func testKeyReachGitHubReleaseOffersUpdate() throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/ahalotaibi/KeyReach-Releases/releases/tag/v1.0.1"))
        let keyReach = TrackedApp(repo: "ahalotaibi/keyreach-releases", installed: "1.0", latest: nil)
        XCTAssertEqual(keyReach.comparison(with: Release(tag: "v1.0.1", url: url, assets: [])), .update)
    }

    func testAndariumVersionAndBuild() throws {
        XCTAssertEqual(VersionParts("v1.2")?.version, "1.2")
        XCTAssertEqual(VersionParts("andarium-1.2")?.version, "1.2")
        XCTAssertEqual(VersionParts("andarium-1.2-19")?.build, "19")
        XCTAssertNil(VersionParts("v1.2-19")?.build)
        XCTAssertTrue(ReleaseChannel.stable.matches("andarium-1.2-19"))
        XCTAssertFalse(ReleaseChannel.stable.matches("andarium-1.2-rc.2"))
        let url = try XCTUnwrap(URL(string: "https://github.com/imxieyi/Kernarium/releases/tag/andarium-1.2"))
        var app = TrackedApp(repo: "imxieyi/kernarium", installed: "andarium-1.2-19", latest: nil)
        XCTAssertTrue(app.normalizeInstalled())
        XCTAssertEqual(app.installed, "1.2")
        XCTAssertEqual(app.installedBuild, "19")
        XCTAssertEqual(app.comparison(with: Release(tag: "andarium-1.2", url: url, assets: [])), .buildUnverified)
        XCTAssertEqual(app.comparison(with: Release(tag: "andarium-1.2-19", url: url, assets: [])), .current)
        XCTAssertEqual(app.comparison(with: Release(tag: "andarium-1.2-20", url: url, assets: [])), .update)
        XCTAssertEqual(app.comparison(with: Release(tag: "v1.3", url: url, assets: [])), .update)
    }

    func testRyukGramTweakUpdateOnUnchangedBase() throws {
        let url = try XCTUnwrap(URL(string: "https://source.ryuksign.com/"))
        let data = Data(##"{"apps":[{"name":"RyukGram","bundleIdentifier":"com.burbn.instagram","version":"456.0.0","subtitle":"Instagram, supercharged with RyukGram · by @axryuk · RyukGram v1.6.0","versions":[{"version":"456.0.0","localizedDescription":"# [release] RyukGram v1.6.0","downloadURL":"https://source.ryuksign.com/ipas/7df9c5576919b003ebdb.ipa"}]}]}"##.utf8)
        var app = try XCTUnwrap(sourceApps(data, url: url).first)
        var release = try XCTUnwrap(app.release)
        XCTAssertEqual(release.tag, "456.0.0")
        XCTAssertEqual(release.tweakVersion, "1.6.0")
        app.installed = "456.0.0"
        XCTAssertEqual(app.comparison(with: release), .unknown)
        app.installedTweak = "1.5.0"
        XCTAssertEqual(app.comparison(with: release), .update)
        app.installedTweak = "1.6.0"
        XCTAssertEqual(app.comparison(with: release), .buildUnverified)
        app.installedBuild = "42"
        app.installedTweakBuild = "9"
        release.build = "42"
        release.tweakBuild = "9"
        XCTAssertEqual(app.comparison(with: release), .current)
        var github = TrackedApp(repo: "faroukbmiled/ryukgram", installed: "v1.5.0", latest: nil)
        XCTAssertTrue(github.normalizeInstalled())
        XCTAssertEqual(github.installed, "")
        XCTAssertEqual(github.installedTweak, "1.5.0")
        let githubRelease = Release(tag: "v1.6.0", url: url, assets: [], baseVersion: "456.0.0")
        XCTAssertEqual(github.comparison(with: githubRelease), .update)
    }
}

extension CoreTests {
    @MainActor
    func testCatalogVariantsAndRemovalKeepTrackedApps() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/catalog.json"))
        let data = Data(#"{"name":"Publisher","apps":[{"name":"Instagram","bundleIdentifier":"com.burbn.instagram"},{"name":"RyukGram","bundleIdentifier":"com.burbn.instagram"}]}"#.utf8)
        var entries = try sourceApps(data, url: url)
        XCTAssertEqual(entries.count, 2)
        XCTAssertNotEqual(entries[0].id, entries[1].id)
        XCTAssertFalse(entries.contains(where: \.inMyApps))
        entries[1].trackedExplicit = true
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ipawatch.catalog." + UUID().uuidString))
        defaults.set(try JSONEncoder().encode(entries), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        store.removeCatalog(try XCTUnwrap(entries.first?.catalogGroup))
        XCTAssertEqual(store.apps.map(\.displayName), ["RyukGram"])
        XCTAssertTrue(store.apps[0].inMyApps)
        XCTAssertFalse(store.apps[0].monitorsUpdates)
        XCTAssertEqual(store.apps[0].sourceMissing, true)
    }
}

extension CoreTests {
    func testExpandedSearchUsesCatalogNameBundleAndDeveloper() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/catalog.json"))
        let data = Data(#"{"name":"Catalog","apps":[{"name":"Example App","bundleIdentifier":"org.example.app","developerName":"Example Team","iconURL":"https://example.com/icon.png","version":"1.2","downloadURL":"https://example.com/App.ipa"},{"name":"Example App (Clone)","bundleIdentifier":"org.example.clone","version":"1.0","downloadURL":"https://example.com/Clone.ipa"}]}"#.utf8)
        let apps = try sourceApps(data, url: url)
        XCTAssertEqual(matchingCatalogApps(apps, query: "example-app").first?.bundleId, "org.example.app")
        XCTAssertEqual(matchingCatalogApps(apps, query: "ORG.EXAMPLE.CLONE").map(\.bundleId), ["org.example.clone"])
        XCTAssertEqual(matchingCatalogApps(apps, query: "example team").first?.iconURL?.absoluteString,
                       "https://example.com/icon.png")
        XCTAssertTrue(matchingCatalogApps(apps, query: "   ").isEmpty)
        XCTAssertFalse(apps.contains(where: \.inMyApps))
    }

    func testDiscoveryRequiresMatchingBundleAndAppName() {
        let app = TrackedApp(repo: "", installed: "", latest: nil, provider: .ipa, name: "VidGrab",
                             bundleId: "com.t4mag0.vidgrab", developerName: "T4MAG0")
        XCTAssertTrue(matchesDiscoveryIdentity(app, bundle: "com.t4mag0.vidgrab", name: "VidGrab", developer: "T4MAG0"))
        XCTAssertFalse(matchesDiscoveryIdentity(app, bundle: "com.t4mag0.vidgrab", name: "VidGrab Plus"))
        XCTAssertFalse(matchesDiscoveryIdentity(app, bundle: "com.t4mag0.vidgrab", name: "VidGrab", developer: "Another publisher"))
        XCTAssertFalse(matchesDiscoveryIdentity(app, bundle: "com.other.vidgrab", name: "VidGrab"))
    }
}

extension CoreTests {
    func testLiveContainerNightlyPrefersBuildCommitAndVerifiesOrdering() throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer.ipa"))
        let notes = "**Commit:** [f7965ef83fe281f008de180c2ac4a90f093451f9](https://github.com/LiveContainer/LiveContainer/commit/f7965ef83fe281f008de180c2ac4a90f093451f9)"
        var nightly = NightlyBuild.release(repo: "livecontainer/livecontainer", id: 284, published: nil,
            notes: notes, target: "fd2d2b92b15acc53ae92027ac778ceeab0aa2628",
            assets: [Release.Asset(name: "LiveContainer.ipa", url: url, assetID: 799719807)], allAssets: [])
        XCTAssertEqual(nightly.commit, "f7965ef83fe281f008de180c2ac4a90f093451f9")
        XCTAssertEqual(packageCommit(["LCVersionInfo": "Release (main/f7965ef)"]), "f7965ef")
        var app = TrackedApp(repo: "livecontainer/livecontainer", installed: "3.8.13-Release", latest: nil,
                             installedCommit: "9d6ea09")
        nightly.version = "3.8.14"
        nightly.build = "3.8.14"
        nightly.comparedFrom = "9d6ea09"
        nightly.relation = "diverged"
        XCTAssertEqual(app.comparison(with: Release(tag: "nightly", url: url, assets: [], channel: .nightly, rolling: nightly)), .nightlyUnverified)
        XCTAssertEqual(app.comparison(with: Release(tag: "3.8.0", url: url, assets: [], channel: .stable)), .ahead)
        nightly.relation = "ahead"
        XCTAssertEqual(app.comparison(with: Release(tag: "nightly", url: url, assets: [], channel: .nightly, rolling: nightly)), .update)
        app.installedCommit = "f7965ef"
        XCTAssertEqual(app.comparison(with: Release(tag: "nightly", url: url, assets: [], channel: .nightly, rolling: nightly)), .current)
    }
}

extension CoreTests {
    @MainActor
    func testStremioSourceReplacementPreservesTheTrackedRecord() throws {
        let source = try XCTUnwrap(URL(string: "https://dl.strem.io/apple/altstore/source.json"))
        let data = Data(#"{"apps":[{"name":"Stremio","bundleIdentifier":"com.stremio.pal","developerName":"Stremio","versions":[{"version":"2.1.3","buildVersion":"28","downloadURL":"https://dl.strem.io/apple/altstore/stremio/2.1.3-28/manifest.json"}]}]}"#.utf8)
        let catalog = try XCTUnwrap(sourceApps(data, url: source).first)
        let release = try XCTUnwrap(catalog.latest)
        XCTAssertTrue(release.assets.isEmpty)
        XCTAssertEqual(release.manifestURL?.lastPathComponent, "manifest.json")
        let icon = Data([1, 2, 3])
        let original = TrackedApp(repo: "example/stremio", installed: "2.1.3", latest: nil, name: "Stremio",
                                  iconData: icon, lastNotified: "2.1.2", notifiedReleases: ["2.1.2"], installedBuild: "28")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ipawatch.stremio." + UUID().uuidString))
        defaults.set(try JSONEncoder().encode([original, catalog]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        let candidate = DiscoveryCandidate(kind: .source, url: source, name: "Stremio", developer: "Stremio",
                                           iconURL: nil, release: release, entry: catalog,
                                           reliable: true, bundleID: "com.stremio.pal")
        XCTAssertTrue(store.replaceUpdateSource(candidate, for: original.id))
        let edited = try XCTUnwrap(store.apps.first)
        XCTAssertEqual(store.apps.count, 1)
        XCTAssertEqual(edited.id, original.id)
        XCTAssertEqual(edited.installed, "2.1.3")
        XCTAssertEqual(edited.installedBuild, "28")
        XCTAssertEqual(edited.iconData, icon)
        XCTAssertEqual(edited.notifiedReleases, ["2.1.2"])
        XCTAssertEqual(edited.sourceURL, source)
        XCTAssertEqual(edited.comparison(with: release), .current)
        store.unlinkUpdateSource(edited.id)
        XCTAssertEqual(store.apps.first?.installedBuild, "28")
        XCTAssertEqual(store.apps.first?.sourceMissing, true)
    }
}

extension CoreTests {
    @MainActor
    func testVidGrabLetteredReleaseAndPendingInstallation() throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/iamjhe08/VidGrab/releases/tag/1.3.6c"))
        XCTAssertEqual(versionStatus("1.3.5", "1.3.6c"), .update)
        XCTAssertEqual(versionStatus("1.3.6a", "1.3.6b"), .update)
        XCTAssertEqual(versionStatus("1.3.6b", "1.3.6c"), .update)
        XCTAssertEqual(versionStatus("1.3.6b2", "1.3.6b10"), .update)
        XCTAssertEqual(versionStatus("1.3.6b10", "1.3.6"), .update)
        XCTAssertTrue(ReleaseChannel.stable.matches("1.3.6c"))
        let asset = Release.Asset(name: "VidGrab.ipa", url: try XCTUnwrap(URL(
            string: "https://github.com/iamjhe08/VidGrab/releases/download/1.3.6c/VidGrab.ipa"
        )))
        var latest = Release(tag: "1.3.6c", url: url, assets: [asset], channel: .stable)
        var app = TrackedApp(repo: "iamjhe08/vidgrab", installed: "1.3.5", latest: latest,
                             bundleId: "com.t4mag0.vidgrab")
        XCTAssertFalse(app.hasUpdate)
        latest.verifiedPackage = VerifiedPackage(bundleID: "com.t4mag0.vidgrab", version: "1.3.6c",
                                                  build: "1", assetURL: asset.url)
        app.latest = latest
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ipawatch.vidgrab." + UUID().uuidString))
        defaults.set(try JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
        let store = WatchStore(defaults: defaults)
        XCTAssertEqual(store.updateCount, 1)
        store.recordVersionForInstallation(latest.tag, for: app.id, snapshot: latest, promptOnReturn: true)
        XCTAssertEqual(store.apps.first?.installed, "1.3.5")
        let prompt = try XCTUnwrap(store.takePendingInstall())
        XCTAssertNil(store.takePendingInstall())
        XCTAssertEqual(prompt.label, "1.3.6c")
        store.markInstalled(prompt.appID, version: prompt.version)
        XCTAssertEqual(store.apps.first?.installed, "1.3.6c")
        XCTAssertEqual(store.apps.first?.comparison(with: latest), .current)
        XCTAssertEqual(store.updateCount, 0)
    }
}
