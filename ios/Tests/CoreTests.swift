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
        let feed = AtomRelease.parse(Data(xml.utf8), repo: "a/b", checked: Date())
        XCTAssertEqual(feed?.tag, "v2/beta")
        XCTAssertEqual(feed?.assets.count, 0)
        XCTAssertNil(AtomRelease.parse(Data(xml.utf8), repo: "missing/repo", checked: Date()))
    }
}
