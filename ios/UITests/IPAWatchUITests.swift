import XCTest

final class IPAWatchUITests: XCTestCase {
    func testForegroundTestNotificationThroughIOS() {
        let app = launch(badgeFixture: true)
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let test = app.buttons["ipa-watch-test-notification"]
        XCTAssertTrue(test.waitForExistence(timeout: 10))
        test.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        else if app.alerts.buttons["Allow"].exists { app.alerts.buttons["Allow"].tap() }
        let delivered = app.staticTexts["Test notification delivered while IPA Watch was open."]
        XCTAssertTrue(delivered.waitForExistence(timeout: 20), "The iOS foreground delivery callback did not fire.")

        let badge = app.descendants(matching: .any)["ipa-watch-system-badge"].firstMatch
        let enable = app.switches["ipa-watch-enable-notifications"]
        XCTAssertTrue(enable.waitForExistence(timeout: 10))
        enable.tap()
        let home = app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch
        home.tap()
        let checkAll = app.buttons["ipa-watch-check-all"]
        XCTAssertTrue(checkAll.waitForExistence(timeout: 10))
        checkAll.tap()
        let summary = app.staticTexts["ipa-watch-check-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 15))
        XCTAssertTrue(summary.label.contains("1 updates"))
        settings.tap()
        let updateNotice = app.staticTexts["ipa-watch-delivered-update"]
        XCTAssertTrue(updateNotice.waitForExistence(timeout: 10), "The real iOS update notification was not delivered.")
        XCTAssertTrue(updateNotice.label.contains("Badge Test"))
        waitForValue("1", on: badge)
        let updates = app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch
        XCTAssertTrue(updates.waitForExistence(timeout: 10))
        waitForValue("1", on: updates)
        updates.tap()
        let mark = app.buttons["ipa-watch-confirm-installation"]
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        mark.tap()
        let confirm = app.alerts.buttons["Mark as Installed"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        waitForValue("", on: updates)
        settings.tap()
        waitForValue("0", on: badge)
    }

    func testIPAImportOpensNativeDocumentPicker() {
        let app = launch()
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let picker = app.buttons["ipa-watch-import-ipa"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        if !picker.isHittable { app.swipeUp() }
        XCTAssertTrue(picker.isHittable)
        picker.tap()
        let close = app.buttons["ipa-watch-close-document-picker"]
        XCTAssertTrue(close.waitForExistence(timeout: 12), "The native Files picker did not open.")
        XCTAssertTrue(app.staticTexts["Choose IPA files"].exists)
    }

    private func waitForValue(_ value: String, on element: XCUIElement) {
        let matches = NSPredicate { _, _ in element.exists && (element.value as? String ?? "") == value }
        expectation(for: matches, evaluatedWith: nil)
        waitForExpectations(timeout: 12)
    }

    private func launch(badgeFixture: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if badgeFixture { app.launchArguments.append("--test-badge") }
        app.launch()
        return app
    }
}
