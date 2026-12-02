import XCTest

final class IPAWatchUITests: XCTestCase {
    func testForegroundTestNotificationThroughIOS() {
        let app = launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let test = app.buttons["ipa-watch-test-notification"]
        XCTAssertTrue(test.waitForExistence(timeout: 10))
        test.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        let delivered = app.staticTexts["Test notification delivered while IPA Watch was open."]
        XCTAssertTrue(delivered.waitForExistence(timeout: 20), "The iOS foreground delivery callback did not fire.")
    }

    func testIPAImportOpensNativeDocumentPicker() {
        let app = launch()
        let imports = app.buttons["Import apps"]
        XCTAssertTrue(imports.waitForExistence(timeout: 10))
        imports.tap()
        let picker = app.buttons["ipa-watch-import-ipa"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        if !picker.isHittable { app.swipeUp() }
        picker.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 12), "The native Files picker did not open.")
        cancel.tap()
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }
}
