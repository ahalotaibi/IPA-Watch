import Foundation
import XCTest

final class SelfUpdatePromptUITests: XCTestCase {
    func testNewSignedReleaseShowsUpdateAndLaterOnLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-self-update-dismissed", "none"]
        let version = "99.1.1"
        let stem = "IPA-Watch-99.1.1-build-62"
        let assets = [stem + "-install.plist", stem + "-signed.ipa"].map { name in
            ["name": name, "browser_download_url": "https://github.com/ahalotaibi/IPA-Watch/releases/download/v" + version + "/" + name]
        }
        let payload = try JSONSerialization.data(withJSONObject: [
            "tag_name": "v" + version, "prerelease": false, "draft": false, "assets": assets
        ])
        app.launchEnvironment["IPA_WATCH_TEST_SELF_UPDATE_JSON"] = String(decoding: payload, as: UTF8.self)
        app.launch()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(alert.staticTexts["IPA Watch update available"].exists)
        let message = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "\n")
        XCTAssertTrue(message.contains("Current version: 1.3.1"), message)
        XCTAssertTrue(message.contains("Update available: 99.1.1"), message)
        XCTAssertNil(message.range(of: #"(1\.3\.1|99\.1\.1)\s*\(\d+\)"#, options: .regularExpression), message)
        XCTAssertTrue(alert.buttons["Update"].exists)
        XCTAssertFalse(alert.buttons["Download IPA (Unsigned)"].exists)
        alert.buttons["Later"].tap()
        XCTAssertFalse(alert.exists)
        XCTAssertEqual(app.state, .runningForeground)
    }
}
