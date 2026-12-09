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
