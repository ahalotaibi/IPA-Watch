import XCTest

final class HarborCatalogUITests: XCTestCase {
    func testHarborIsTrackableFromEntertainment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora"]
        app.launch()

        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let entertainment = app.buttons["ipa-watch-suggested-group-suggested-entertainment"].firstMatch
        for _ in 0..<8 where !entertainment.isHittable { app.swipeUp() }
        XCTAssertTrue(entertainment.isHittable)
        entertainment.tap()

        let harbor = app.staticTexts["Harbor"].firstMatch
        for _ in 0..<5 where !harbor.isHittable { app.swipeUp() }
        XCTAssertTrue(harbor.isHittable)
        let sourceLinks = app.links.matching(identifier: "github.com").allElementsBoundByIndex
        XCTAssertTrue(sourceLinks.contains(where: { $0.isHittable }))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Harbor-Entertainment"
        screenshot.lifetime = .keepAlways
        self.add(screenshot)

        let search = app.textFields["Search apps"].firstMatch
        for _ in 0..<8 where !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.isHittable)
        search.tap()
        search.typeText("Harbor")
        let done = app.toolbars.buttons["Done"].firstMatch
        if done.exists { done.tap() }
        let track = app.buttons["Track App"].firstMatch
        for _ in 0..<4 where !track.isHittable { app.swipeUp() }
        XCTAssertTrue(harbor.isHittable)
        XCTAssertTrue(track.isHittable)
        track.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["Harbor"].exists)
        alert.buttons["Cancel"].tap()
    }
}
