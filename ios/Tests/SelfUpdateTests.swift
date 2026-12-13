import XCTest
@testable import IPAWatch

final class SelfUpdateTests: XCTestCase {
    private func release(_ version: String = "1.1.0", build: Int = 42, pre: Bool = false,
                         draft: Bool = false, external: Bool = false, ipa: Bool = true) throws -> Data {
        let name = "IPA-Watch-\(version)-build-\(build)-unsigned." + (ipa ? "ipa" : "zip")
        let root = external ? "https://example.com/releases/" : "https://github.com/ahalotaibi/IPA-Watch/releases/"
        return try JSONSerialization.data(withJSONObject: [
            "tag_name": "v" + version, "draft": draft, "prerelease": pre,
            "assets": [["name": name, "browser_download_url": root + "download/v\(version)/" + name]]
        ])
    }

    func testNotifiesForNewPublicVersionAndForNewBuild() throws {
        let data = try release()
        let version = try XCTUnwrap(SelfUpdate.available(in: data, installedVersion: "1.0.0", installedBuild: "99"))
        XCTAssertEqual(version.build, 42)
        XCTAssertEqual(version.page.absoluteString, "https://github.com/ahalotaibi/IPA-Watch/releases/tag/v1.1.0")
        XCTAssertNotNil(try SelfUpdate.available(in: data, installedVersion: "1.1.0", installedBuild: "41"))
        XCTAssertNil(try SelfUpdate.available(in: data, installedVersion: "1.1.0", installedBuild: "42"))
        XCTAssertNil(try SelfUpdate.available(in: data, installedVersion: "1.2.0", installedBuild: "46"))
    }

    private func signedRelease(assets: [(name: String, ownRepository: Bool)]) throws -> Data {
        let files = assets.map { asset in
            let host = asset.ownRepository ? "https://github.com/ahalotaibi/IPA-Watch" : "https://example.org/IPA-Watch"
            return ["name": asset.name, "browser_download_url": host + "/releases/download/v1.3.1/" + asset.name]
        }
        return try JSONSerialization.data(withJSONObject: [
            "tag_name": "v1.3.1", "draft": false, "prerelease": false, "assets": files
        ])
    }

    func testDirectInstallUsesSystemManifestAndMatchingSignedIPA() throws {
        let stem = "IPA-Watch-1.3.1-build-61"
        let data = try signedRelease(assets: [(stem + "-install.plist", true), (stem + "-signed.ipa", true)])
        let update = try XCTUnwrap(SelfUpdate.available(in: data, installedVersion: "1.3.0", installedBuild: "60"))
        let link = try XCTUnwrap(update.installURL)
        XCTAssertEqual(link.scheme, "itms-services")
        let fields = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(fields.first(where: { $0.name == "action" })?.value, "download-manifest")
        XCTAssertEqual(fields.first(where: { $0.name == "url" })?.value,
                       "https://github.com/ahalotaibi/IPA-Watch/releases/download/v1.3.1/" + stem + "-install.plist")
        XCTAssertNil(update.assetURL)
        XCTAssertNil(try SelfUpdate.available(in: data, installedVersion: "1.3.1", installedBuild: "61"))
    }

    func testDirectInstallNeverUsesForeignOrDifferentBuildAssets() throws {
        let stem = "IPA-Watch-1.3.1-build-61"
        for invalidPair in [
            [(stem + "-install.plist", false), (stem + "-signed.ipa", true)],
            [(stem + "-install.plist", true), (stem + "-signed.ipa", false)],
            [(stem + "-install.plist", true), ("IPA-Watch-1.3.1-build-62-signed.ipa", true)]
        ] {
            let data = try signedRelease(assets: invalidPair + [(stem + "-unsigned.ipa", true)])
            let update = try XCTUnwrap(SelfUpdate.available(in: data, installedVersion: "1.3.0", installedBuild: "60"))
            XCTAssertNil(update.installURL)
            XCTAssertNotNil(update.assetURL)
        }
    }

    func testIgnoresPrereleaseDraftUnexpectedHostAndNonIPA() throws {
        for data in [try release(pre: true), try release(draft: true), try release(external: true), try release(ipa: false)] {
            XCTAssertNil(try SelfUpdate.available(in: data, installedVersion: "1.0.0", installedBuild: "1"))
        }
    }
}

final class TubeHausReleaseTests: XCTestCase {
    func testDistinguishesAppReleaseFromTVWrappers() {
        XCTAssertTrue(tubeHausAppReleaseTag("app-v2.7.0"))
        XCTAssertFalse(tubeHausAppReleaseTag("v2.7.0"))
        XCTAssertFalse(tubeHausAppReleaseTag("app-vinvalid"))
    }
}
