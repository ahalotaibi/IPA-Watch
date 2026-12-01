import XCTest
@testable import IPAWatch

final class CoreTests: XCTestCase {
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
    }
}
