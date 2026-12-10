import XCTest

final class InventoryPreviewUITests: XCTestCase {
    func testScanResultsKeepHeaderAboveRowsAndSelectionWorking() {
        let app = XCUIApplication()
        app.launchArguments = ["--test-scan-preview", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch.tap()
        let scan = app.buttons["ipa-watch-scan-installed-apps"]
        let add = app.scrollViews.firstMatch
        for _ in 0..<7 {
            if scan.isHittable { break }
            add.swipeUp()
        }
        XCTAssertTrue(scan.isHittable)
        scan.tap()

        let header = app.staticTexts["ipa-watch-inventory-preview-title"]
        let row = app.buttons["ipa-watch-inventory-entry-org.ipawatch.scan-fixture0"]
        let confirm = app.buttons["ipa-watch-inventory-confirm"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertTrue(row.exists)
        XCTAssertTrue(row.isHittable)
        XCTAssertGreaterThanOrEqual(row.frame.minY, header.frame.maxY)
        XCTAssertFalse(confirm.isEnabled)
        row.tap()
        XCTAssertTrue(confirm.isEnabled)
        row.tap()
        XCTAssertFalse(confirm.isEnabled)

        let list = app.descendants(matching: .any)["ipa-watch-inventory-results"].firstMatch
        let startingHeader = header.frame
        XCTAssertTrue(list.exists)
        list.swipeUp()
        XCTAssertEqual(header.frame, startingHeader)
        XCTAssertTrue(app.buttons["ipa-watch-inventory-cancel"].isHittable)
        app.buttons["ipa-watch-inventory-cancel"].tap()
        XCTAssertFalse(header.exists)
    }
}
