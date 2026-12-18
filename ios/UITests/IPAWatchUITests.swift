import XCTest
import UIKit

final class IPAWatchUITests: XCTestCase {
    func testReleaseColdLaunchWithGlassAndClassic() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for (theme, light) in [("lighthouse", false), ("glass", false), ("glass", true)] {
            app.launchEnvironment["IPAWATCH_TEST_COLOR_BANDS"] = theme == "glass" ? "1" : "0"
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                   "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                                   "-ipa-watch-theme", theme, "-ipa-watch-glass-light", light ? "YES" : "NO"]
            app.launch()
            XCTAssertTrue(app.buttons["ipa-watch-check-all"].firstMatch.waitForExistence(timeout: 12), theme)
            XCTAssertEqual(app.state, .runningForeground, theme)
            let nodes = app.descendants(matching: .any)
            let summary = nodes["ipa-watch-glass-summary"].firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 5), theme)
            let sources = app.buttons["ipa-watch-glass-sources"].firstMatch
            let myApps = app.buttons["ipa-watch-glass-my-apps"].firstMatch
            XCTAssertTrue(sources.waitForExistence(timeout: 5), theme)
            sources.tap()
            XCTAssertTrue(sources.isSelected, theme)
            myApps.tap()
            XCTAssertTrue(myApps.isSelected, theme)
            let updates = nodes["ipa-watch-updates-tab"].firstMatch
            let home = nodes["ipa-watch-apps-tab"].firstMatch
            XCTAssertTrue(updates.waitForExistence(timeout: 5), theme)
            updates.tap()
            XCTAssertEqual(app.state, .runningForeground, theme)
            XCTAssertFalse(summary.exists, theme)
            XCTAssertTrue(home.waitForExistence(timeout: 5), theme)
            home.tap()
            XCTAssertTrue(app.buttons["ipa-watch-check-all"].firstMatch.waitForExistence(timeout: 5), theme)
            if theme == "glass" { XCTAssertTrue(summary.waitForExistence(timeout: 5)) }

            // A device-only failure occurred while constructing Settings, not on Home.
            let settingsTab = nodes["ipa-watch-settings-tab"].firstMatch
            XCTAssertTrue(settingsTab.waitForExistence(timeout: 5), theme)
            settingsTab.tap()
            XCTAssertTrue(nodes["ipa-watch-theme-picker"].firstMatch.waitForExistence(timeout: 8), theme)
            XCTAssertTrue(nodes["ipa-watch-language-picker"].firstMatch.exists, theme)
            XCTAssertEqual(app.state, .runningForeground, theme)
            if theme == "glass" {
                XCTAssertTrue(nodes["ipa-watch-glass-choose-photo"].firstMatch.exists)
            }
            let collapsedThemeProof = XCTAttachment(screenshot: app.screenshot())
            collapsedThemeProof.name = "Theme-clear-collapsed-" + theme + (light ? "-light" : "-dark")
            collapsedThemeProof.lifetime = .keepAlways
            add(collapsedThemeProof)
            nodes["ipa-watch-theme-picker"].firstMatch.tap()
            if theme == "glass" {
                let appearance = app.buttons["ipa-watch-liquid-value-" + (light ? "light" : "dark")]
                XCTAssertTrue(appearance.waitForExistence(timeout: 5))
                XCTAssertTrue(appearance.isSelected)
            } else {
                XCTAssertTrue(app.buttons["ipa-watch-liquid-value-gold"].waitForExistence(timeout: 5))
            }
            let settingsProof = XCTAttachment(screenshot: app.screenshot())
            settingsProof.name = "Settings-\(theme)-\(light ? "light" : "dark")"
            settingsProof.lifetime = .keepAlways
            add(settingsProof)
            home.tap()
            XCTAssertTrue(app.buttons["ipa-watch-check-all"].firstMatch.waitForExistence(timeout: 5), theme)
            if theme == "glass" { XCTAssertTrue(summary.waitForExistence(timeout: 5)) }
            app.terminate()
        }
    }

    func testSinglePhotoSpansSafeAreaAndContent() {
        // Collect all bands on failure so a missing page backdrop, restart, or
        // incorrect crop are distinguishable from the test result alone.
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                               "-ipa-watch-theme", "glass", "-ipa-watch-glass-light", "NO"]
        app.launchEnvironment["IPAWATCH_TEST_COLOR_BANDS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["ipa-watch-check-all"].firstMatch.waitForExistence(timeout: 12))
        let screenshot = app.screenshot()
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = "Single-photo-safe-area-and-content"
        evidence.lifetime = .keepAlways
        add(evidence)
        guard let image = screenshot.image.cgImage else { return XCTFail("No screenshot pixels") }
        // Sample the clear left margin away from text/controls. The green band
        // must begin in the upper viewport, not restart below the header.
        func rgb(_ fraction: Double) -> [UInt8]? {
            let one = CGRect(x: CGFloat(image.width) * 0.025, y: CGFloat(image.height) * CGFloat(fraction), width: 1, height: 1).integral
            guard let crop = image.cropping(to: one) else { return nil }
            var data: [UInt8] = [0,0,0,0]
            let success = data.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return true
            }
            return success ? data : nil
        }
        guard let top = rgb(0.035), let upper = rgb(0.238), let mid = rgb(0.43), let lower = rgb(0.74) else {
            return XCTFail("Couldn't read screenshot bands")
        }
        XCTAssertGreaterThan(Int(top[0]), Int(top[1]) + 16, "top: " + String(describing: top))
        XCTAssertGreaterThan(Int(upper[1]), Int(upper[0]) + 16, "upper: " + String(describing: upper))
        XCTAssertGreaterThan(Int(mid[1]), Int(mid[0]) + 16, "mid: " + String(describing: mid))
        XCTAssertGreaterThan(Int(lower[2]), Int(lower[0]) + 16, "lower: " + String(describing: lower))
    }

    func testAuroraColorRecolorsHomeAndAddAndPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                               "-ipa-watch-theme", "aurora"]
        app.launch()
        let nodes = app.descendants(matching: .any)
        let settings = nodes["ipa-watch-settings-tab"].firstMatch
        let home = nodes["ipa-watch-apps-tab"].firstMatch
        let addTab = nodes["ipa-watch-add-tab"].firstMatch
        let color = nodes["ipa-watch-aurora-color-picker"].firstMatch
        func choose(_ id: String, _ name: String) {
            settings.tap()
            XCTAssertTrue(color.waitForExistence(timeout: 7))
            color.tap()
            let button = app.buttons["ipa-watch-aurora-color-" + id].firstMatch
            let option = button.exists ? button : app.buttons[name].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), name)
            option.tap()
            XCTAssertEqual(color.value as? String, name)
        }
        func assertColor(_ tab: XCUIElement, warm: Bool, name: String) {
            tab.tap()
            let shot = app.screenshot()
            let proof = XCTAttachment(screenshot: shot)
            proof.name = name
            proof.lifetime = .keepAlways
            add(proof)
            guard let image = shot.image.cgImage,
                  let crop = image.cropping(to: CGRect(x: Double(image.width) * 0.03, y: Double(image.height) * 0.05,
                                                       width: Double(image.width) * 0.04, height: Double(image.height) * 0.78).integral)
            else { return XCTFail("Missing Aurora screenshot pixels") }
            var pixel = [UInt8](repeating: 0, count: 4)
            let passed = pixel.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.interpolationQuality = .high
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return true
            }
            XCTAssertTrue(passed)
            let contrast = Int(pixel[0]) - Int(pixel[2])
            if warm { XCTAssertGreaterThan(contrast, 9, "\(name) RGB \(pixel)") }
            else { XCTAssertLessThan(contrast, -9, "\(name) RGB \(pixel)") }
        }
        choose("aurora", "Aurora")
        assertColor(home, warm: false, name: "Aurora-Default-Home")
        assertColor(addTab, warm: false, name: "Aurora-Default-Add")
        choose("orange", "Orange")
        assertColor(home, warm: true, name: "Aurora-Amber-Home")
        assertColor(addTab, warm: true, name: "Aurora-Amber-Add")
        app.terminate()
        app.launch()
        settings.tap()
        XCTAssertTrue(color.waitForExistence(timeout: 7))
        XCTAssertEqual(color.value as? String, "Orange")
        assertColor(home, warm: true, name: "Aurora-Amber-After-Relaunch")
    }

    func testFreshThemeAndChooserOrder() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                               "-ipa-watch-theme", ""]
        app.launch()
        let nodes = app.descendants(matching: .any)
        nodes["ipa-watch-settings-tab"].firstMatch.tap()
        let themes = app.buttons["ipa-watch-theme-picker"]
        XCTAssertTrue(themes.waitForExistence(timeout: 7))
        XCTAssertEqual(themes.value as? String, "Lighthouse")
        themes.tap()
        let accent = app.buttons["ipa-watch-liquid-value-gold"]
        XCTAssertTrue(accent.waitForExistence(timeout: 7))
        let names = ["lighthouse", "snow", "aurora", "glass", "system"]
        let options = names.map { app.descendants(matching: .any)["ipa-watch-liquid-theme-" + $0].firstMatch }
        for (id, option) in zip(names, options) { XCTAssertTrue(option.waitForExistence(timeout: 4), id) }
        for index in 1..<options.count {
            XCTAssertLessThan(options[index-1].frame.midY, options[index].frame.midY)
        }
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = "Liquid-theme-expanded"
        proof.lifetime = .keepAlways
        add(proof)
        options[4].tap()
        XCTAssertEqual(app.state, .runningForeground)
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launch()
        nodes["ipa-watch-settings-tab"].firstMatch.tap()
        XCTAssertTrue(themes.waitForExistence(timeout: 7))
        XCTAssertEqual(themes.value as? String, "System")
    }

    func testLiquidAddKeepsSearchAndOpensBothExistingActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                               "-ipa-watch-theme", "lighthouse"]
        app.launch()
        let nodes = app.descendants(matching: .any)
        nodes["ipa-watch-add-tab"].firstMatch.tap()
        let quick = app.buttons["ipa-watch-add-liquid"]
        XCTAssertTrue(quick.waitForExistence(timeout: 7))
        let search = app.textFields["ipa-watch-add-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let header = app.staticTexts["ipa-watch-fixed-page-title"].firstMatch
        XCTAssertTrue(header.exists)
        XCTAssertEqual(quick.frame.midY, header.frame.midY, accuracy: 4)
        let searchBefore = search.frame.minY
        let manual = app.buttons["ipa-watch-add-liquid-manual"]
        let source = app.buttons["ipa-watch-add-liquid-source"]
        quick.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(manual.exists)
        XCTAssertEqual(search.frame.minY, searchBefore, accuracy: 1,
                       "Opening the overlay must not push down Suggested apps or search.")
        // A point well below the two pills closes the overlay, not the tab.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.57)).tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: source)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 4), .completed)
        XCTAssertEqual(search.frame.minY, searchBefore, accuracy: 1)
        quick.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = "Liquid-Add-open"
        proof.lifetime = .keepAlways
        add(proof)
        source.tap()
        XCTAssertTrue(app.textFields["ipa-watch-add-source-url"].waitForExistence(timeout: 7))
        app.terminate()
        app.launch()
        nodes["ipa-watch-add-tab"].firstMatch.tap()
        XCTAssertTrue(quick.waitForExistence(timeout: 7))
        quick.tap()
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()
        let link = app.textFields["ipa-watch-add-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 7))
        XCTAssertTrue(link.isHittable, "The + button must reveal the existing manual link form.")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testLiquidThemeDetailSelectionPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-periodic", "NO",
                               "-ipa-watch-theme", "snow"]
        app.launch()
        app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch.tap()
        let themes = app.buttons["ipa-watch-theme-picker"]
        XCTAssertTrue(themes.waitForExistence(timeout: 7))
        themes.tap()
        let day = app.buttons["ipa-watch-liquid-value-day"]
        let night = app.buttons["ipa-watch-liquid-value-night"]
        XCTAssertTrue(day.waitForExistence(timeout: 7))
        night.tap()
        themes.tap()
        day.tap()
        app.terminate()
        app.launch()
        app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch.tap()
        XCTAssertTrue(themes.waitForExistence(timeout: 7))
        themes.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 7))
        XCTAssertTrue(day.isSelected)
    }

    func testOpeningAddAndSwitchingTabsKeepsAppRunning() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-palette", "aurora"]
        let tabs = app.descendants(matching: .any)
        let home = tabs["ipa-watch-apps-tab"].firstMatch
        let addTab = tabs["ipa-watch-add-tab"].firstMatch
        let settings = tabs["ipa-watch-settings-tab"].firstMatch
        app.launch()
        XCTAssertTrue(addTab.waitForExistence(timeout: 10))
        for _ in 0..<2 {
            addTab.tap()
            let featured = app.buttons["ipa-watch-suggested-group-suggested-featured"].firstMatch
            reveal(featured, in: app)
            XCTAssertFalse(app.staticTexts["Andarium"].firstMatch.exists,
                           "Opening Add must keep Featured collapsed")
            featured.tap()
            reveal(app.staticTexts["SideStore"].firstMatch, in: app)
            settings.tap()
            XCTAssertTrue(tabs["ipa-watch-theme-picker"].firstMatch.waitForExistence(timeout: 5))
            home.tap()
            XCTAssertTrue(app.buttons["ipa-watch-check-all"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.state, .runningForeground)
        }
    }


    func testAppShowcaseUsesSamePageInAddAndMyApps() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora",
                               "--test-featured-keyreach", UUID().uuidString]
        app.launch()
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        let featured = app.buttons["ipa-watch-suggested-group-suggested-featured"].firstMatch
        reveal(featured, in: app)
        featured.tap()
        let preview = app.buttons["ipa-watch-showcase-open-KeyReach"].firstMatch
        reveal(preview, in: app)
        preview.tap()
        XCTAssertTrue(app.staticTexts["ipa-watch-showcase-title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["ipa-watch-showcase-title"].label, "KeyReach")
        reveal(app.staticTexts["ipa-watch-showcase-gallery"], in: app)
        XCTAssertFalse(app.staticTexts["ipa-watch-showcase-settings"].exists)
        let track = app.buttons["ipa-watch-showcase-primary"].firstMatch
        reveal(track, in: app)
        track.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        alert.buttons["Track without version"].tap()

        let home = app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        home.tap()
        let details = app.buttons["ipa-watch-app-details"].firstMatch
        reveal(details, in: app)
        details.tap()
        XCTAssertTrue(app.staticTexts["ipa-watch-showcase-title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["ipa-watch-showcase-title"].label, "KeyReach")
        reveal(app.staticTexts["ipa-watch-showcase-settings"], in: app)
        let version = app.buttons["ipa-watch-details-version"].firstMatch
        reveal(version, in: app)
        XCTAssertTrue(version.exists)
        let manage = app.buttons["ipa-watch-details-manage"].firstMatch
        reveal(manage, in: app)
        manage.tap()
        XCTAssertTrue(app.buttons["ipa-watch-details-remove"].firstMatch.exists)
    }

    func testFeaturedShowsSideTVstoreImmediatelyAfterSideStore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora",
                               "--test-featured-keyreach", UUID().uuidString]
        app.launch()
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        let featured = app.buttons["ipa-watch-suggested-group-suggested-featured"].firstMatch
        reveal(featured, in: app)
        featured.tap()
        let store = app.buttons["ipa-watch-showcase-open-SideStore"].firstMatch
        reveal(store, in: app)
        let tv = app.buttons["ipa-watch-showcase-open-SideTVstore"].firstMatch
        XCTAssertTrue(tv.exists)
        XCTAssertGreaterThan(tv.frame.midY, store.frame.midY)
        let track = app.buttons["ipa-watch-track-suggestion-io.github.hubzzzgr.SideStoreTV"].firstMatch
        XCTAssertTrue(track.exists)
    }

    func testFeaturedListsAltLoadAndWireGuardWithDistinctActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora",
                               "--test-featured-keyreach", UUID().uuidString]
        app.launch()
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        // Exercise the actual Featured filter and narrow the rows via Add's
        // search. Do not depend on a full-screen fling through offscreen rows.
        let featuredFilter = app.buttons["ipa-watch-suggested-filter-suggested-featured"].firstMatch
        XCTAssertTrue(featuredFilter.waitForExistence(timeout: 10))
        featuredFilter.tap()
        let search = app.textFields["ipa-watch-add-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("AltLoad\n")
        let altLoad = app.buttons["ipa-watch-track-suggestion-com.mirazbakis.altload"].firstMatch
        XCTAssertTrue(altLoad.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["ipa-watch-open-store-WireGuard"].firstMatch.exists)
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "AltLoad".count))
        search.typeText("WireGuard\n")
        let wireGuard = app.descendants(matching: .any)["ipa-watch-open-store-WireGuard"].firstMatch
        XCTAssertTrue(wireGuard.waitForExistence(timeout: 10))
        XCTAssertFalse(altLoad.exists)
    }

    func testFeaturedShowsKeyReachWithTrackAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora",
                               "--test-featured-keyreach", UUID().uuidString]
        app.launch()
        let tabs = app.descendants(matching: .any)
        let add = tabs["ipa-watch-add-tab"].firstMatch
        let updates = tabs["ipa-watch-updates-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        let featured = app.buttons["ipa-watch-suggested-group-suggested-featured"].firstMatch
        reveal(featured, in: app)
        let track = app.buttons["ipa-watch-track-suggestion-dev.keyreach.beta"].firstMatch
        XCTAssertFalse(track.exists)
        featured.tap()
        reveal(track, in: app)
        track.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        XCTAssertTrue(alert.staticTexts["KeyReach"].exists)
        let version = alert.textFields.firstMatch
        version.tap()
        version.typeText("1.0")
        alert.buttons["Track App"].tap()
        waitForValue("1", on: updates)
        updates.tap()
        XCTAssertTrue(app.staticTexts["KeyReach"].firstMatch.waitForExistence(timeout: 10))
        let status = app.staticTexts["ipa-watch-app-card-status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("1.0.1"))

        app.terminate()
        app.launch()
        XCTAssertTrue(updates.waitForExistence(timeout: 10))
        updates.tap()
        XCTAssertTrue(app.staticTexts["KeyReach"].firstMatch.waitForExistence(timeout: 10))
    }

    func testAddOpensWithSavedGeminiAndLighthouseWithoutSendingAnyRequest() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let fixture = UUID().uuidString
        app.launchEnvironment["IPAWATCH_AI_UI_FIXTURE"] = fixture
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", fixture,
                               "-ipa-watch-theme", "lighthouse",
                               "-ipa-watch-openrouter-enabled", "YES",
                               "-ipa-watch-ai-provider", "gemini"]
        app.launch()
        let tabs = app.descendants(matching: .any)
        let add = tabs["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        tabs["ipa-watch-settings-tab"].firstMatch.tap()
        let key = app.secureTextFields["ipa-watch-ai-key"]
        reveal(key, in: app)
        key.tap()
        key.typeText("fixture-key")
        let done = app.buttons["ipa-watch-settings-keyboard-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        done.tap()
        let save = app.buttons["ipa-watch-personal-ai-save"]
        reveal(save, in: app)
        save.tap()
        for _ in 0..<2 {
            add.tap()
            XCTAssertTrue(app.buttons["ipa-watch-ai-app-search"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.textFields["ipa-watch-add-search"].firstMatch.exists)
            XCTAssertFalse(app.alerts.firstMatch.exists)
            XCTAssertEqual(app.state, .runningForeground)
            tabs["ipa-watch-apps-tab"].firstMatch.tap()
        }
    }

    func testCarSuggestionsAreSeparateFromEntertainment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "aurora"]
        app.launch()
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let car = app.buttons["ipa-watch-suggested-group-suggested-car"]
        let entertainment = app.buttons["ipa-watch-suggested-group-suggested-entertainment"]
        reveal(car, in: app)
        car.tap()
        let carlizu = app.staticTexts["Carlizu"].firstMatch
        reveal(carlizu, in: app)
        XCTAssertTrue(carlizu.exists)
        XCTAssertTrue(app.descendants(matching: .any)["Open App Store"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Mori"].exists)
        reveal(car, in: app, swipeTowardsTop: true)
        car.tap()
        reveal(entertainment, in: app, swipeTowardsTop: true)
        entertainment.tap()
        let mori = app.staticTexts["Mori"].firstMatch
        reveal(mori, in: app)
        XCTAssertTrue(mori.exists)
        XCTAssertFalse(carlizu.exists)
    }

    func testAuroraRendersInSettingsAndHomeAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-palette", "aurora"]
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        let picker = app.descendants(matching: .any)["ipa-watch-theme-picker"].firstMatch
        let auroraColor = app.descendants(matching: .any)["ipa-watch-aurora-color-picker"].firstMatch

        app.launch()
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        // Select a different theme first, then choose Aurora using the real picker.
        picker.tap()
        let system = app.buttons["System"].firstMatch
        XCTAssertTrue(system.waitForExistence(timeout: 5))
        system.tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: auroraColor)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        picker.tap()
        let aurora = app.buttons["Aurora"].firstMatch
        XCTAssertTrue(aurora.waitForExistence(timeout: 5))
        aurora.tap()
        XCTAssertTrue(auroraColor.waitForExistence(timeout: 5), "Aurora-only Color setting should be visible")
        assertAuroraGutters(app, name: "Aurora-Settings")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["ipa-watch-check-all"].waitForExistence(timeout: 10))
        assertAuroraGutters(app, name: "Aurora-Home-Relaunch")

        let addTab = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        addTab.tap()
        let addHeader = app.staticTexts["ipa-watch-fixed-page-title"]
        XCTAssertTrue(addHeader.waitForExistence(timeout: 5))
        XCTAssertEqual(addHeader.label, "Add")
        assertAuroraGutters(app, name: "Aurora-Add-EdgeToEdge")
        let updates = app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch
        updates.tap()
        let updatesHeader = app.staticTexts["ipa-watch-fixed-page-title"]
        XCTAssertTrue(updatesHeader.waitForExistence(timeout: 5))
        XCTAssertEqual(updatesHeader.label, "IPA Watch")
        assertAuroraGutters(app, name: "Aurora-Updates-EdgeToEdge")

        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(auroraColor.waitForExistence(timeout: 5), "Aurora-only Color setting should be visible")
        picker.tap()
        let snow = app.buttons["Snow"].firstMatch
        XCTAssertTrue(snow.waitForExistence(timeout: 5))
        snow.tap()
        let snowChoice = NSPredicate(format: "value == %@ OR label CONTAINS %@", "Snow", "Snow")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: snowChoice, object: picker)], timeout: 5), .completed)
        let snowSettings = XCTAttachment(screenshot: app.screenshot())
        snowSettings.name = "Settings-Snow-EdgeToEdge"
        snowSettings.lifetime = .keepAlways
        add(snowSettings)
    }

    func testSnowBackgroundIsVisibleBehindMainPages() {
        assertSnowBackgroundIsVisibleBehindMainPages(lighting: "night")
    }

    func testSnowDayBackgroundIsVisibleBehindMainPages() {
        assertSnowBackgroundIsVisibleBehindMainPages(lighting: "day")
    }

    private func assertSnowBackgroundIsVisibleBehindMainPages(lighting: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "snow",
                               "-ipa-watch-snow-lighting", lighting,
                               "-ipa-watch-notifications", "NO", "-ipa-watch-periodic", "NO"]
        app.launch()
        for (id, title) in [("apps", "IPA Watch"), ("updates", "IPA Watch"),
                            ("add", "Add"), ("settings", "Settings")] {
            let tab = app.descendants(matching: .any)["ipa-watch-\(id)-tab"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 10), id)
            tab.tap()
            let header = app.staticTexts["ipa-watch-fixed-page-title"]
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", title), object: header)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, id)
            assertAuroraGutters(app, name: "Snow-\(lighting)-Visible-\(id)")
        }
    }

    func testSnowDayNightSettingPersistsAcrossTabsAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en"]
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        let theme = app.descendants(matching: .any)["ipa-watch-theme-picker"].firstMatch
        let lighting = app.descendants(matching: .any)["ipa-watch-snow-lighting-picker"].firstMatch

        func choose(_ name: String, in picker: XCUIElement) {
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            picker.tap()
            let option = app.buttons[name].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
            let value = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@ OR label CONTAINS %@", name, name),
                object: picker)
            XCTAssertEqual(XCTWaiter.wait(for: [value], timeout: 8), .completed)
        }

        func capture(_ name: String) {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        app.launch()
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        choose("Snow", in: theme)
        choose("Day", in: lighting)
        capture("Snow-Day-Settings")
        app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch.tap()
        capture("Snow-Day-Home")
        app.terminate()
        app.launch()
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(lighting.waitForExistence(timeout: 8))
        XCTAssertEqual(lighting.value as? String, "Day")
        choose("Night", in: lighting)
        capture("Snow-Night-Settings")
        choose("System", in: theme)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: lighting)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
    }

    func testLighthouseThemeRendersAcrossAllTabsAndPersistsAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-notifications", "NO", "-ipa-watch-periodic", "NO"]
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        let picker = app.descendants(matching: .any)["ipa-watch-theme-picker"].firstMatch

        app.launch()
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        // Select Lighthouse theme
        picker.tap()
        let lighthouse = app.buttons["Lighthouse"].firstMatch
        XCTAssertTrue(lighthouse.waitForExistence(timeout: 5))
        lighthouse.tap()
        // Verify theme is applied on Settings screen
        assertLighthouseBackground(app, name: "Lighthouse-Settings")
        let blue = app.buttons["ipa-watch-liquid-value-blue"].firstMatch
        func revealLighthouseAccent() {
            // The current chooser keeps the details inline when you pick Lighthouse,
            // and collapses them after choosing an accent. The container isn't a picker.
            if !blue.exists { picker.tap() }
            XCTAssertTrue(blue.waitForExistence(timeout: 8))
            for _ in 0..<4 where !blue.isHittable { app.swipeUp() }
            XCTAssertTrue(blue.isHittable)
        }
        revealLighthouseAccent()
        blue.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: blue)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 8), .completed)
        assertLighthouseBackground(app, name: "Lighthouse-Settings-Blue")
        // Navigate to all tabs and verify background persists
        let appsTab = app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch
        appsTab.tap()
        XCTAssertTrue(app.buttons["ipa-watch-check-all"].waitForExistence(timeout: 10))
        assertLighthouseBackground(app, name: "Lighthouse-Home")
        let updatesTab = app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch
        updatesTab.tap()
        assertLighthouseBackground(app, name: "Lighthouse-Updates")
        let addTab = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        addTab.tap()
        assertLighthouseBackground(app, name: "Lighthouse-Add")
        assertLighthouseMoves(app, context: "after changing tabs")

        for cycle in 1...2 {
            XCUIDevice.shared.press(.home)
            let backgrounded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                switch app.state {
                case .runningBackground, .runningBackgroundSuspended: return true
                default: return false
                }
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [backgrounded], timeout: 12), .completed,
                           "The app must remain in the background before checking its returning animation.")
            app.activate()
            XCTAssertTrue(addTab.waitForExistence(timeout: 10))
            assertLighthouseMoves(app, context: "after returning from the Home Screen (cycle \(cycle))")
        }
        assertLighthouseBackground(app, name: "Lighthouse-Add-Foreground")
        // Re-enter Settings and verify persistence
        settings.tap()
        assertLighthouseBackground(app, name: "Lighthouse-Settings-Return")

        // Relaunch and verify theme persists
        app.terminate()
        app.launch()
        XCTAssertTrue(appsTab.waitForExistence(timeout: 10))
        assertLighthouseBackground(app, name: "Lighthouse-Home-Relaunch")
        assertLighthouseMoves(app, context: "after opening with Lighthouse already selected")
        // Verify picker still shows Lighthouse
        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, "Lighthouse")
        revealLighthouseAccent()
        XCTAssertTrue(blue.isSelected, "Light blue must remain selected after a cold relaunch.")
    }

    func testLighthouseMotionStartsAndResumesWithoutChangingTheme() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Use a test-only defaults override so picker layout cannot block the
        // foreground check. The separate appearance test exercises the picker.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "-ipa-watch-theme", "lighthouse",
                               "-ipa-watch-notifications", "NO", "-ipa-watch-periodic", "NO"]
        let home = app.buttons["ipa-watch-check-all"]
        let addTab = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 15))
        assertLighthouseBackground(app, name: "Lighthouse-Cold-Open")
        assertLighthouseMoves(app, context: "on cold open")
        addTab.tap()
        let title = app.staticTexts["ipa-watch-fixed-page-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "Add")
        assertLighthouseMoves(app, context: "after opening Add")
        for cycle in 1...2 {
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            XCTAssertTrue(title.waitForExistence(timeout: 10))
            assertLighthouseBackground(app, name: "Lighthouse-Resume-\(cycle)")
            assertLighthouseMoves(app, context: "after returning from the Home Screen (cycle \(cycle))")
        }
    }

    private func assertLighthouseMoves(_ app: XCUIApplication, context label: String) {
        func sample() -> [Int] {
            guard let image = app.screenshot().image.cgImage else { return [] }
            // Sample strips outside the controls/text, including the lower
            // waves. Visible background must change, not just the player clock.
            return [0.021, 0.038, 0.962, 0.979].flatMap { x in
                stride(from: 0.34, through: 0.80, by: 0.02).map { y in
                    let area = CGRect(x: Int(x * Double(image.width)), y: Int(y * Double(image.height)),
                                      width: 1, height: 1)
                    guard let point = image.cropping(to: area) else { return -1 }
                    var bytes = [UInt8](repeating: 0, count: 4)
                    let value = bytes.withUnsafeMutableBytes { storage -> Bool in
                        guard let context = CGContext(data: storage.baseAddress, width: 1, height: 1,
                                                    bitsPerComponent: 8, bytesPerRow: 4,
                                                    space: CGColorSpaceCreateDeviceRGB(),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                        CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                        context.draw(point, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                        return true
                    }
                    return value ? Int(bytes[0]) + Int(bytes[1]) + Int(bytes[2]) : -1
                }
            }
        }

        var previous = sample()
        var movingSamples = 0
        XCTAssertGreaterThanOrEqual(previous.filter { $0 >= 0 }.count, 40, label)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let next = sample()
            guard next.count == previous.count else { return false }
            let changedPixels = zip(previous, next).filter { old, new in
                old >= 0 && new >= 0 && abs(old - new) >= 10
            }.count
            if changedPixels >= 5 {
                movingSamples += 1
                previous = next
            }
            // A single change could be the still image switching to the first
            // video frame. Require another visible change once video is shown.
            return movingSamples >= 2
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 9), .completed,
                       "Lighthouse stopped moving \(label)")
    }

    private func assertAuroraGutters(_ app: XCUIApplication, name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let image = screenshot.image.cgImage else { return XCTFail("Missing " + name) }

        // Sample between the frame and the list cards, away from toolbars or text.
        // A black scroll surface must fail even if labels and buttons are tinted.
        var colored = 0
        var sampled = 0
        for x in [0.028, 0.972] {
            for y in stride(from: 0.31, through: 0.73, by: 0.035) {
                let bounds = CGRect(x: Int(x * Double(image.width)), y: Int(y * Double(image.height)),
                                    width: 1, height: 1)
                guard let point = image.cropping(to: bounds) else { continue }
                var pixel = [UInt8](repeating: 0, count: 4)
                let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
                    guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                                  bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                              CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                    context.draw(point, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                    return true
                }
                guard drawn else { continue }
                sampled += 1
                if pixel[2] >= 35 && Int(pixel[2]) - Int(pixel[0]) >= 15 { colored += 1 }
            }
        }
        XCTAssertGreaterThanOrEqual(sampled, 20, name)
        XCTAssertGreaterThanOrEqual(colored, 14, "\(name): expected a visible blue/purple wash, found \(colored)/\(sampled) colored pixels")
    }

    private func assertLighthouseBackground(_ app: XCUIApplication, name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let image = screenshot.image.cgImage else { return XCTFail("Missing " + name) }

        // Sample the background areas to verify the deep night sea color palette
        // (dark blues/teals with warm amber highlights from the lighthouse beam)
        var deepBluePixels = 0
        var warmHighlightPixels = 0
        var sampled = 0
        var seaBlueLevels = [Int]()
        for x in [0.028, 0.972] {
            for y in stride(from: 0.31, through: 0.73, by: 0.035) {
                let bounds = CGRect(x: Int(x * Double(image.width)), y: Int(y * Double(image.height)),
                                    width: 1, height: 1)
                guard let point = image.cropping(to: bounds) else { continue }
                var pixel = [UInt8](repeating: 0, count: 4)
                let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
                    guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                                  bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                              CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                    context.draw(point, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                    return true
                }
                guard drawn else { continue }
                sampled += 1
                // The shipped photo has a muted cyan sea (green and blue are
                // close), not the saturated blues of the old mockup.
                let (red, green, blue) = (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
                if blue >= red + 9 && green >= red + 6 && (12...145).contains(blue) {
                    deepBluePixels += 1
                    seaBlueLevels.append(blue)
                }
                // Warm lighthouse beam highlights: red+green high (amber/yellow), blue lower
                if pixel[0] > 100 && pixel[1] > 80 && pixel[0] > pixel[2] && pixel[1] > pixel[2] {
                    warmHighlightPixels += 1
                }
            }
        }
        XCTAssertGreaterThanOrEqual(sampled, 20, name)
        XCTAssertGreaterThanOrEqual(deepBluePixels, 8, "\(name): expected deep night sea blues, found \(deepBluePixels)/\(sampled)")
        XCTAssertGreaterThanOrEqual((seaBlueLevels.max() ?? 0) - (seaBlueLevels.min() ?? 0), 14,
                                    "\(name): a flat palette fill must not pass as the photo")
        // Warm highlights may be intermittent due to sweeping beam animation; log but don't require minimum
        print("\(name): deepBlue=\(deepBluePixels), warmHighlights=\(warmHighlightPixels), sampled=\(sampled)")
    }

    func testLanguagePickerPersistsSupportedLanguages() {
        let app = XCUIApplication()
        app.launchArguments = ["--test-version-editor", UUID().uuidString]
        let languages: [(name: String, rtl: Bool)] = [
            ("العربية", true), ("Español", false), ("Français", false), ("Deutsch", false),
            ("日本語", false), ("한국어", false),
            ("हिन्दी", false), ("اردو", true), ("English", false)
        ]
        app.launch()
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        let home = app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch
        let picker = app.descendants(matching: .any)["ipa-watch-language-picker"].firstMatch
        func selectLanguage(_ name: String) {
            reveal(picker, in: app)
            picker.tap()
            let option = app.buttons[name].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), name)
            option.tap()
        }

        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        for (index, step) in [
            ("English", "Appearance", false),
            ("العربية", "المظهر", true),
            ("English", "Appearance", false),
            ("اردو", "ظاہری شکل", true),
            ("English", "Appearance", false)
        ].enumerated() {
            let (name, label, rtl) = step
            selectLanguage(name)
            XCTAssertEqual(home.frame.midX > settings.frame.midX, rtl, name)
            let heading = app.staticTexts["ipa-watch-appearance-heading"]
            let localized = NSPredicate(format: "label ==[c] %@", label)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: localized, object: heading)],
                                          timeout: 5), .completed, name)
            let screenshot = app.screenshot()
            let capture = XCTAttachment(screenshot: screenshot)
            capture.name = "Settings-\(index + 1)-\(name)"
            capture.lifetime = .keepAlways
            add(capture)
            assertHeadingAlignment(screenshot.image, heading: heading.frame, screen: app.frame,
                                   rightToLeft: rtl, language: name)
        }

        for (name, rtl) in languages {
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            selectLanguage(name)
            XCTAssertEqual(home.frame.midX > settings.frame.midX, rtl, name)
            app.terminate()
            app.launch()
            XCTAssertTrue(home.waitForExistence(timeout: 10))
            XCTAssertEqual(home.frame.midX > settings.frame.midX, rtl, name)
            XCTAssertTrue(app.staticTexts["Version Test"].exists, name)
            XCTAssertFalse(home.frame.intersects(settings.frame), name)
        }
    }

    private func assertHeadingAlignment(_ image: UIImage, heading: CGRect, screen: CGRect,
                                        rightToLeft: Bool, language: String) {
        // UIKit reports the header's accessibility frame in logical RTL coordinates.
        // Compare rendered text pixels using the frame's vertical bounds only.
        guard let screenshot = image.cgImage, screen.height > 0, !heading.isEmpty else {
            return XCTFail("Missing Settings heading screenshot for " + language)
        }
        let scale = CGFloat(screenshot.height) / screen.height
        let bounds = CGRect(x: 0, y: (heading.minY - screen.minY) * scale,
                            width: CGFloat(screenshot.width), height: heading.height * scale).integral
        guard let strip = screenshot.cropping(to: bounds) else {
            return XCTFail("Settings heading is outside the screenshot for " + language)
        }
        let width = strip.width
        let height = strip.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { data -> Bool in
            guard let context = CGContext(data: data.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                      CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(strip, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        guard rendered else { return XCTFail("Cannot read Settings screenshot pixels") }
        var left = 0
        var right = 0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let darkest = min(pixels[offset], pixels[offset + 1], pixels[offset + 2])
            let brightest = max(pixels[offset], pixels[offset + 1], pixels[offset + 2])
            if darkest > 105, brightest - darkest < 50 {
                if (offset / 4) % width < width / 2 { left += 1 }
                else { right += 1 }
            }
        }
        let expected = rightToLeft ? right : left
        let opposite = rightToLeft ? left : right
        XCTAssertGreaterThan(expected, opposite + 20, "\(language): left \(left), right \(right)")
    }

    func testMyAppsFolderLifecycleEnglish() { assertFolderLifecycle(arabic: false) }

    func testMyAppsFolderLifecycleArabic() { assertFolderLifecycle(arabic: true) }

    func testAboutShowsProjectActionsAndCreditInEnglishAndArabic() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for (language, locale) in [("en", "en_US"), ("ar", "ar_KW")] {
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale,
                                   "-ipa-watch-language", language, "-ipa-watch-theme", "aurora",
                                   "-ipa-watch-notifications", "NO", "-ipa-watch-periodic", "NO"]
            app.launch()
            let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10), language)
            settings.tap()
            let labels = language == "ar"
                ? ["عطنا نجمة", "شارك IPA Watch"]
                : ["Give us a Star", "Share IPA Watch"]
            let identifiers = ["ipa-watch-github-star", "ipa-watch-about-share"]
            for (id, label) in zip(identifiers, labels) {
                let row = app.descendants(matching: .any)[id].firstMatch
                reveal(row, in: app)
                XCTAssertTrue(row.exists, "\(language): \(id)")
                XCTAssertTrue(row.label.contains(label) || row.staticTexts[label].exists, label)
            }
            let github = app.descendants(matching: .any)["ipa-watch-github-star"].firstMatch
            XCTAssertTrue(github.label.contains("GitHub") || github.staticTexts["GitHub"].exists, language)
            XCTAssertFalse(app.descendants(matching: .any)["ipa-watch-github-repository"].exists, language)
            let social = [
                ("ipa-watch-developer-x", "X (Twitter)"),
                ("ipa-watch-developer-reddit", "Reddit"),
                ("ipa-watch-developer-profile", "GitHub")
            ]
            for (id, label) in social {
                let link = app.descendants(matching: .any)[id].firstMatch
                reveal(link, in: app)
                XCTAssertEqual(link.label, label, language)
                XCTAssertGreaterThanOrEqual(link.frame.width, 44)
                XCTAssertGreaterThanOrEqual(link.frame.height, 44)
            }
            XCTAssertFalse(app.staticTexts["@Ahalotaibi"].exists, language)
            XCTAssertTrue(app.staticTexts["ipa-watch-creator-credit"].exists, language)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "About-Project-\(language)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
    }

    func testAISettingsAreVisibleBeforeAdvancedGitHubToken() {
        let app = XCUIApplication()
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString,
                               "-ipa-watch-openrouter-enabled", "NO"]
        app.launch()
        app.buttons["ipa-watch-settings-tab"].tap()
        let toggle = app.switches["ipa-watch-personal-ai-toggle"]
        let advanced = app.descendants(matching: .any)["ipa-watch-settings-advanced"].firstMatch
        let token = app.staticTexts["Personal access token (optional)"].firstMatch
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(token.isHittable)
        reveal(advanced, in: app)
        advanced.tap()
        reveal(token, in: app)
    }

    func testSourcePickerOffersAIWithExistingVerifiedSource() {
        let app = XCUIApplication()
        app.launchEnvironment["IPAWATCH_SOURCE_FIXTURE"] = "1"
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString]
        app.launch()
        let details = app.buttons["ipa-watch-app-details"].firstMatch
        reveal(details, in: app)
        details.tap()
        let sources = app.buttons["ipa-watch-source-options"].firstMatch
        reveal(sources, in: app)
        sources.tap()
        let find = app.buttons["Find Update Source"]
        reveal(find, in: app)
        find.tap()
        let ai = app.buttons["Search with AI"]
        XCTAssertTrue(ai.waitForExistence(timeout: 8))
        XCTAssertTrue(ai.isEnabled)
        XCTAssertEqual(app.staticTexts.matching(identifier: "Fixture Publisher").count, 1)
        XCTAssertTrue(app.descendants(matching: .any)["ipa-watch-current-update-source"].firstMatch.exists)
        XCTAssertEqual(app.buttons.matching(identifier: "Add Source").count, 1)
        XCTAssertFalse(app.staticTexts["No verified alternative source was found. The current source was kept."].exists)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Wallpapers"].exists)
    }

    func testTrackedSourceGeminiConsentShowsHostAndSendAfterCancel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let fixture = UUID().uuidString
        app.launchEnvironment["IPAWATCH_SOURCE_FIXTURE"] = "1"
        app.launchEnvironment["IPAWATCH_AI_UI_FIXTURE"] = fixture
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", fixture,
                               "-ipa-watch-openrouter-enabled", "YES", "-ipa-watch-ai-provider", "gemini"]
        app.launch()
        let details = app.buttons["ipa-watch-app-details"].firstMatch
        reveal(details, in: app)
        details.tap()
        let sourceOptions = app.buttons["ipa-watch-source-options"].firstMatch
        reveal(sourceOptions, in: app)
        sourceOptions.tap()
        let find = app.buttons["Find Update Source"]
        reveal(find, in: app)
        find.tap()
        let ai = app.buttons["Search with AI"]
        XCTAssertTrue(ai.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Fixture Publisher"].exists)
        for _ in 0..<2 {
            ai.tap()
            let alert = app.alerts["Confirm AI request"]
            XCTAssertTrue(alert.waitForExistence(timeout: 6))
            XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "generativelanguage.googleapis.com")).firstMatch.exists)
            XCTAssertTrue(alert.buttons["Project has no billing — send"].exists)
            alert.buttons["Cancel"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 6))
        }
        XCTAssertTrue(app.staticTexts["Fixture Publisher"].exists)
    }

    func testPersonalAIKeyboardDismissesAfterEditingSavingAndTesting() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let fixture = UUID().uuidString
        app.launchEnvironment["IPAWATCH_AI_UI_FIXTURE"] = fixture
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", fixture,
                               "-ipa-watch-ai-provider", "openRouter", "-ipa-watch-openrouter-enabled", "YES"]
        app.launch()
        let settings = app.buttons["ipa-watch-settings-tab"]
        settings.tap()
        let toggle = app.switches["ipa-watch-personal-ai-toggle"]
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "1")
        let key = app.secureTextFields["ipa-watch-ai-key"]
        reveal(key, in: app)
        key.tap()
        key.typeText("fixture-key")
        let done = app.buttons["ipa-watch-settings-keyboard-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        done.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 6))
        XCTAssertTrue(done.waitForNonExistence(timeout: 6))
        XCTAssertLessThan(app.frame.maxY - settings.frame.maxY, 90)
        let save = app.buttons["ipa-watch-personal-ai-save"]
        reveal(save, in: app)
        XCTAssertTrue(save.isEnabled, "Dismissing the keyboard must keep the draft.")
        save.tap()
        let test = app.buttons["ipa-watch-personal-ai-test"]
        reveal(test, in: app)
        test.tap()
        let status = app.staticTexts["ipa-watch-personal-ai-status"]
        reveal(status, in: app)
        XCTAssertEqual(status.label, "Connection succeeded.")
        XCTAssertFalse(keyboard.exists)
        XCTAssertFalse(done.exists)
        XCTAssertLessThan(app.frame.maxY - settings.frame.maxY, 90)
        let details = app.buttons["ipa-watch-ai-details"]
        reveal(details, in: app, swipeTowardsTop: true)
        details.tap()
        XCTAssertFalse(key.exists)
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(details.label.contains("Connection succeeded."), details.debugDescription)
        details.tap()
        reveal(test, in: app)
        XCTAssertTrue(test.isEnabled)

        app.buttons["ipa-watch-add-tab"].tap()
        let aiSearch = app.buttons["ipa-watch-ai-app-search"]
        XCTAssertTrue(aiSearch.waitForExistence(timeout: 10))
        XCTAssertFalse(aiSearch.isEnabled)
        XCTAssertFalse(keyboard.exists)
        let link = app.textFields["ipa-watch-add-link"]
        XCTAssertFalse(link.exists)
        let manual = app.buttons["ipa-watch-manual-add"]
        reveal(manual, in: app)
        manual.tap()
        reveal(link, in: app)
        link.tap()
        link.typeText("owner/project")
        let addDone = app.buttons["ipa-watch-add-keyboard-done"]
        XCTAssertTrue(addDone.waitForExistence(timeout: 5))
        addDone.tap()
        reveal(manual, in: app)
        manual.tap()
        XCTAssertFalse(link.exists)
        manual.tap()
        reveal(link, in: app)
        XCTAssertEqual(link.value as? String, "owner/project")

    }

    func testPersonalAICustomConnectionAsksBeforeSending() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString,
                               "-ipa-watch-openrouter-enabled", "YES", "-ipa-watch-ai-provider", "custom",
                               "-ipa-watch-custom-ai-base", "https://example.invalid/v1",
                               "-ipa-watch-custom-ai-model", "fixture"]
        app.launch()
        app.buttons["ipa-watch-settings-tab"].tap()
        let details = app.buttons["ipa-watch-ai-details"]
        let test = app.buttons["ipa-watch-personal-ai-test"]
        reveal(details, in: app)
        if details.value as? String == "Collapsed" { details.tap() }
        reveal(test, in: app)
        test.tap()
        let consent = app.alerts["Confirm AI request"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "example.invalid")).firstMatch.exists)
        consent.buttons["Cancel"].tap()
        XCTAssertFalse(consent.exists)
    }

    func testAddSearchDoneDismissesKeyboardAndKeepsQuery() {
        let app = XCUIApplication()
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString,
                               "-ipa-watch-openrouter-enabled", "NO"]
        app.launch()
        app.buttons["ipa-watch-add-tab"].tap()
        let search = app.textFields["ipa-watch-add-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["ipa-watch-ai-app-search"].exists)
        XCTAssertFalse(app.buttons["ipa-watch-manual-add"].exists)
        search.tap()
        search.typeText("TubeHaus")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let done = app.buttons["ipa-watch-add-keyboard-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertEqual(search.value as? String, "TubeHaus")
        app.buttons["ipa-watch-apps-tab"].tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["ipa-watch-add-tab"].tap()
        XCTAssertEqual(search.value as? String, "TubeHaus")
    }

    func testPersonalAIOptionsHideWhenDisabledWithAdvancedOpenOrClosed() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString]
        app.launch()
        app.buttons["ipa-watch-settings-tab"].tap()
        let toggle = app.switches["ipa-watch-personal-ai-toggle"]
        let details = app.buttons["ipa-watch-ai-details"]
        let advanced = app.buttons["ipa-watch-ai-custom-advanced"]
        let save = app.buttons["ipa-watch-personal-ai-save"]
        let test = app.buttons["ipa-watch-personal-ai-test"]
        let key = app.secureTextFields["ipa-watch-ai-key"]
        func tapSwitchControl() {
            // SwiftUI exposes the whole labeled row as a Switch. Its midpoint
            // is on the label side, not on the trailing UISwitch control.
            let width = toggle.frame.width
            let x = width > 100 ? 1 - 26 / width : 0.5
            toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        }

        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(details.exists)

        for openAdvanced in [true, false] {
            reveal(toggle, in: app, swipeTowardsTop: true)
            tapSwitchControl()
            waitForValue("1", on: toggle)
            reveal(details, in: app)
            if details.value as? String == "Collapsed" { details.tap() }
            reveal(advanced, in: app)
            XCTAssertFalse(app.buttons["Custom"].exists)
            if openAdvanced {
                advanced.tap()
                XCTAssertTrue(app.buttons["Custom"].waitForExistence(timeout: 5))
            }
            reveal(toggle, in: app, swipeTowardsTop: true)
            tapSwitchControl()
            waitForValue("0", on: toggle)
            XCTAssertTrue(details.waitForNonExistence(timeout: 5))
            XCTAssertFalse(advanced.exists)
            XCTAssertFalse(key.exists)
            XCTAssertFalse(save.exists)
            XCTAssertFalse(test.exists)
        }
    }

    func testBetaWhatsNewShowsGroupedFeaturesInEnglishAndArabic() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for (language, locale) in [("en", "en_US"), ("ar", "ar_KW")] {
            app.launchArguments = ["-AppleLanguages", "(" + language + ")",
                                   "-AppleLocale", locale, "-ipa-watch-language", language,
                                   "-ipa-watch-periodic", "NO"]
            app.launch()
            let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            let notes = app.buttons["ipa-watch-whats-new"]
            reveal(notes, in: app)
            notes.tap()
            let heading = app.descendants(matching: .any)["ipa-watch-whats-new-heading"].firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 8))
            let prefix = language == "en" ? "New in " : "الجديد في "
            XCTAssertNotNil(heading.label.range(of: "^" + prefix + #"[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression))
            let summary = app.staticTexts["ipa-watch-whats-new-general-improvements"]
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            XCTAssertEqual(summary.label, language == "en" ? "General fixes and improvements" : "إصلاحات عامة وتحسينات")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Whats-New-" + language
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
    }

    func testPublic132AboutOmitsBuildAndShowsReleaseNotes() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ipa-watch-language", "en"]
        app.launch()
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let version = app.descendants(matching: .any)["ipa-watch-app-version"].firstMatch
        reveal(version, in: app)
        XCTAssertEqual(version.value as? String, "1.3.2")
        XCTAssertFalse(app.descendants(matching: .any)["ipa-watch-build-number"].firstMatch.exists)
        let notes = app.buttons["ipa-watch-whats-new"]
        reveal(notes, in: app)
        notes.tap()
        XCTAssertTrue(app.staticTexts["Fixed Mark as Installed so confirmed updates save correctly."].waitForExistence(timeout: 5))
    }

    func testAboutShowsVersionAndSeparateBuild() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let expected = "1.3.2"
        let locales = [
            ("en", "en_US"), ("ar", "ar_KW"), ("es", "es_ES"), ("fr", "fr_FR"), ("de", "de_DE"),
            ("ja", "ja_JP"), ("ko", "ko_KR"), ("hi", "hi_IN"), ("ur", "ur_PK")
        ]
        for (language, locale) in locales {
            app.launchArguments = ["-AppleLanguages", "(" + language + ")",
                                   "-AppleLocale", locale,
                                   "-ipa-watch-language", language]
            app.launch()
            let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10), language)
            settings.tap()
            let version = app.descendants(matching: .any)["ipa-watch-app-version"].firstMatch
            reveal(version, in: app)
            XCTAssertEqual(version.value as? String, expected, language)
            let build = app.descendants(matching: .any)["ipa-watch-build-number"].firstMatch
            reveal(build, in: app)
            XCTAssertEqual(build.value as? String, "73", language)
            let checkUpdate = app.buttons["ipa-watch-self-update-check"]
            reveal(checkUpdate, in: app)
            XCTAssertTrue(checkUpdate.exists, "App update check missing for " + language)
            let aboutShot = XCTAttachment(screenshot: app.screenshot())
            aboutShot.name = "About-" + language
            aboutShot.lifetime = .keepAlways
            add(aboutShot)
            app.terminate()
        }
    }

    func testFolderCreationAllLanguages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let languages: [(code: String, locale: String, make: String, signing: String, tools: String, save: String, cancel: String)] = [
            ("en", "en_US", "Make a Folder", "Sideload & Signing", "Tools", "Save", "Cancel"),
            ("ar", "ar_KW", "إنشاء مجلد", "التثبيت والتوقيع", "أدوات", "حفظ", "إلغاء"),
            ("es", "es_ES", "Crear carpeta", "Carga lateral y firma", "Herramientas", "Guardar", "Cancelar"),
            ("fr", "fr_FR", "Créer un dossier", "Chargement latéral et signature", "Outils", "Enregistrer", "Annuler"),
            ("de", "de_DE", "Ordner erstellen", "Seitenladen und Signieren", "Werkzeuge", "Speichern", "Abbrechen"),
            ("ja", "ja_JP", "フォルダを作成", "サイドロードと署名", "ツール", "保存", "キャンセル"),
            ("ko", "ko_KR", "폴더 만들기", "사이드로드 및 서명", "도구", "저장", "취소"),
            ("hi", "hi_IN", "फ़ोल्डर बनाएँ", "साइडलोड और हस्ताक्षर", "औजार", "सहेजें", "रद्द करें"),
            ("ur", "ur_PK", "فولڈر بنائیں", "سائڈ لوڈ اور دستخط کرنا", "اوزار", "محفوظ کریں", "منسوخ کریں")
        ]
        for (index, language) in languages.enumerated() {
            let name = "Folder 42 " + String(index + 1)
            app.launchArguments = ["--test-folder-apps", UUID().uuidString, "--test-reset-folders",
                                   "-AppleLanguages", "(" + language.code + ")",
                                   "-AppleLocale", language.locale,
                                   "-ipa-watch-language", language.code]
            app.launch()
            let tracked = app.staticTexts["SideStore"].firstMatch
            reveal(tracked, in: app)
            XCTAssertFalse(app.staticTexts[name].exists, language.code)
            let makeFolder = app.buttons["ipa-watch-folder-menu"]
            reveal(makeFolder, in: app)
            XCTAssertTrue(makeFolder.waitForExistence(timeout: 10), language.code)
            let headerShot = XCTAttachment(screenshot: app.screenshot())
            headerShot.name = "Folder-Header-" + language.code
            headerShot.lifetime = .keepAlways
            add(headerShot)
            // List section headers render uppercase on iOS, so the header button's
            // accessibility label is uppercased too; compare the words, not the case.
            XCTAssertEqual(makeFolder.label.lowercased(), language.make.lowercased(), language.code)
            makeFolder.tap()

            let field = app.textFields["ipa-watch-folder-name"]
            XCTAssertTrue(field.waitForExistence(timeout: 8), language.code)
            XCTAssertTrue(app.navigationBars[language.make].waitForExistence(timeout: 5), language.code)
            let signing = app.buttons["ipa-watch-folder-section-suggested-signing"]
            let tools = app.buttons["ipa-watch-folder-section-suggested-tools"]
            XCTAssertTrue(signing.waitForExistence(timeout: 5), language.code)
            reveal(tools, in: app)
            XCTAssertTrue(tools.waitForExistence(timeout: 5), language.code)
            XCTAssertEqual(signing.label, language.signing, language.code)
            XCTAssertEqual(tools.label, language.tools, language.code)
            let save = app.buttons["ipa-watch-folder-save"]
            let cancel = app.buttons["ipa-watch-folder-cancel"]
            XCTAssertEqual(save.label, language.save, language.code)
            XCTAssertEqual(cancel.label, language.cancel, language.code)

            field.tap()
            field.typeText(name + "\n")
            let keyboardGone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"), object: app.keyboards.element)
            XCTAssertEqual(XCTWaiter.wait(for: [keyboardGone], timeout: 5), .completed, language.code)
            let sideStore = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/sidestore"]
            let iTorrent = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/itorrent"]
            // Tools is the first section for these fixtures and opens by default.
            reveal(iTorrent, in: app)
            iTorrent.tap()
            let iTorrentSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in iTorrent.isSelected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [iTorrentSelected], timeout: 5), .completed, language.code)
            reveal(signing, in: app)
            signing.tap()
            reveal(sideStore, in: app)
            sideStore.tap()
            let sideStoreSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in sideStore.isSelected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [sideStoreSelected], timeout: 5), .completed, language.code)
            // Selecting SideStore in Signing must keep iTorrent selected in Tools.
            reveal(iTorrent, in: app, swipeTowardsTop: true)
            XCTAssertTrue(iTorrent.isSelected, language.code)
            let pickerShot = XCTAttachment(screenshot: app.screenshot())
            pickerShot.name = "Folder-Picker-" + language.code
            pickerShot.lifetime = .keepAlways
            add(pickerShot)
            save.tap()

            let folder = app.staticTexts[name].firstMatch
            reveal(folder, in: app)
            XCTAssertTrue(folder.waitForExistence(timeout: 8), language.code)
            // A saved folder starts folded; its apps appear inline when tapped.
            XCTAssertFalse(app.staticTexts["SideStore"].exists, language.code + ": folder not collapsed")
            let collapsedShot = XCTAttachment(screenshot: app.screenshot())
            collapsedShot.name = "Folder-Collapsed-" + language.code
            collapsedShot.lifetime = .keepAlways
            add(collapsedShot)
            folder.tap()
            XCTAssertTrue(app.staticTexts["SideStore"].waitForExistence(timeout: 8), language.code)
            XCTAssertTrue(app.staticTexts["iTorrent"].waitForExistence(timeout: 8), language.code)
            let pageShot = XCTAttachment(screenshot: app.screenshot())
            pageShot.name = "Folder-Expanded-" + language.code
            pageShot.lifetime = .keepAlways
            add(pageShot)
            folder.tap()
            let folded = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["SideStore"])
            XCTAssertEqual(XCTWaiter.wait(for: [folded], timeout: 5), .completed, language.code + ": folder did not collapse")
            app.terminate()
        }
    }

    private func assertFolderLifecycle(arabic: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-version-editor", UUID().uuidString,
                               "--test-reset-folders",
                               "-ipa-watch-language", arabic ? "ar" : "en"]
        let name = "Tools " + String(UUID().uuidString.prefix(6))
        let renamed = name + " 2"
        let tracked = app.staticTexts["Version Test"]
        let makeFolder = app.buttons["ipa-watch-folder-menu"]
        let save = app.buttons[arabic ? "حفظ" : "Save"]
        let field = app.textFields["ipa-watch-folder-name"]

        app.launch()
        reveal(tracked, in: app)
        XCTAssertFalse(app.staticTexts[name].exists)
        reveal(makeFolder, in: app)
        makeFolder.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        let search = app.textFields["ipa-watch-folder-search"]
        reveal(search, in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Version")
        let pick = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/test-app"]
        reveal(pick, in: app)
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()
        save.tap()
        reveal(app.staticTexts[name], in: app)

        app.terminate()
        app.launchArguments.removeAll { $0 == "--test-reset-folders" }
        app.launch()
        let folder = app.staticTexts[name].firstMatch
        reveal(folder, in: app)
        XCTAssertFalse(tracked.isHittable)
        // Folders start collapsed; tapping the card reveals its apps in place.
        folder.tap()
        reveal(tracked, in: app)
        app.buttons["ipa-watch-folder-options-" + name].tap()
        app.buttons[arabic ? "عدّل اسم المجلد" : "Rename folder"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" 2")
        save.tap()
        XCTAssertTrue(app.staticTexts[renamed].waitForExistence(timeout: 5))

        app.buttons["ipa-watch-folder-options-" + renamed].tap()
        app.buttons[arabic ? "تعديل التطبيقات" : "Edit apps"].tap()
        reveal(pick, in: app)
        XCTAssertTrue(pick.isSelected)
        pick.tap()
        save.tap()
        // Inline folders stay on My Apps. Removing the only member leaves an
        // empty folder card and returns the app to the ungrouped list, so the
        // app still exists on this screen. The folder must show its empty state.
        let empty = arabic ? "ما فيه تطبيقات في المجلد" : "No apps in this folder"
        XCTAssertTrue(app.staticTexts[empty].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[renamed].waitForExistence(timeout: 5))
        app.buttons["ipa-watch-folder-options-" + renamed].tap()
        app.buttons[arabic ? "حذف المجلد" : "Delete folder"].tap()
        reveal(tracked, in: app)
        XCTAssertFalse(app.staticTexts[renamed].exists)
    }

    func testFolderMembershipMovesAndReleasesApps() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-folder-apps", UUID().uuidString, "--test-reset-folders",
                               "-ipa-watch-language", "en"]
        app.launch()
        let makeFolder = app.buttons["ipa-watch-folder-menu"]
        let field = app.textFields["ipa-watch-folder-name"]
        let search = app.textFields["ipa-watch-folder-search"]
        let save = app.buttons["ipa-watch-folder-save"]
        let side = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/sidestore"]
        let torrent = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/itorrent"]

        // Put iTorrent in Car.
        reveal(makeFolder, in: app)
        makeFolder.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Car\n")
        reveal(search, in: app)
        search.tap()
        search.typeText("iTorrent")
        reveal(torrent, in: app)
        XCTAssertTrue(torrent.waitForExistence(timeout: 5))
        torrent.tap()
        save.tap()
        reveal(app.staticTexts["Car"], in: app)

        // A new folder must not offer iTorrent, even through search.
        reveal(makeFolder, in: app)
        makeFolder.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Tools\n")
        reveal(search, in: app)
        search.tap()
        search.typeText("iTorrent")
        XCTAssertFalse(torrent.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["No apps found"].waitForExistence(timeout: 2))
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        reveal(side, in: app)
        side.tap()
        save.tap()
        reveal(app.staticTexts["Tools"].firstMatch, in: app)

        // An app saved in Tools must also disappear from Car's editor, not just
        // from a brand-new folder.
        let carOptions = app.buttons["ipa-watch-folder-options-Car"]
        reveal(carOptions, in: app)
        carOptions.tap()
        app.buttons["Edit apps"].tap()
        reveal(search, in: app)
        search.tap()
        search.typeText("SideStore")
        XCTAssertFalse(side.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["No apps found"].waitForExistence(timeout: 2))
        app.buttons["ipa-watch-folder-cancel"].tap()

        // Removing SideStore from Tools returns it to the new-folder options.
        let toolsOptions = app.buttons["ipa-watch-folder-options-Tools"]
        reveal(toolsOptions, in: app)
        toolsOptions.tap()
        app.buttons["Edit apps"].tap()
        reveal(side, in: app)
        XCTAssertTrue(side.waitForExistence(timeout: 5))
        XCTAssertTrue(side.isSelected)
        side.tap()
        save.tap()
        reveal(makeFolder, in: app)
        makeFolder.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Car 2\n")
        reveal(search, in: app)
        search.tap()
        search.typeText("SideStore")
        reveal(side, in: app)
        XCTAssertTrue(side.waitForExistence(timeout: 5))
    }

    func testFolderDuplicatesStayUntilUserChooses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let suite = UUID().uuidString
        let base = ["--test-folder-apps", suite, "-ipa-watch-language", "en"]
        app.launchArguments = base + ["--test-reset-folders", "--test-duplicate-folders"]
        app.launch()

        let tools = app.staticTexts["Tools"].firstMatch
        let car = app.staticTexts["Car"].firstMatch
        let side = app.buttons["ipa-watch-folder-pick-ipa-watch-fixture/sidestore"]

        // Saving Tools unchanged must keep the Build 42 duplicate in Car.
        reveal(tools, in: app)
        XCTAssertFalse(app.staticTexts["SideStore"].exists)
        tools.tap()
        XCTAssertTrue(app.staticTexts["SideStore"].waitForExistence(timeout: 5))
        app.buttons["ipa-watch-folder-options-Tools"].tap()
        app.buttons["Edit apps"].tap()
        reveal(side, in: app)
        XCTAssertTrue(side.waitForExistence(timeout: 5))
        XCTAssertTrue(side.isSelected)
        XCTAssertTrue((side.value as? String ?? "").contains("Car"))
        app.buttons["ipa-watch-folder-save"].tap()
        app.terminate()

        app.launchArguments = base
        app.launch()
        reveal(car, in: app)
        car.tap()
        app.buttons["ipa-watch-folder-options-Car"].tap()
        app.buttons["Edit apps"].tap()
        reveal(side, in: app)
        XCTAssertTrue(side.waitForExistence(timeout: 5))
        XCTAssertTrue(side.isSelected)
        XCTAssertTrue((side.value as? String ?? "").contains("Tools"))
        // The user resolves the duplicate by unchecking it in Car.
        side.tap()
        app.buttons["ipa-watch-folder-save"].tap()
        app.terminate()

        app.launchArguments = base
        app.launch()
        reveal(tools, in: app)
        tools.tap()
        XCTAssertTrue(app.staticTexts["SideStore"].waitForExistence(timeout: 8))
    }

    func testManageCheckDoesNotRemoveAppFromMyApps() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ipa-watch-language", "en", "--test-version-editor", UUID().uuidString]
        app.launch()

        let details = app.buttons["App details"].firstMatch
        reveal(details, in: app)
        details.tap()
        let manage = app.buttons["ipa-watch-details-manage"]
        reveal(manage, in: app)
        manage.tap()
        let check = app.buttons["ipa-watch-details-check"]
        reveal(check, in: app)
        let remove = app.buttons["ipa-watch-details-remove"]
        XCTAssertTrue(remove.exists)
        XCTAssertLessThan(check.frame.maxX, remove.frame.minX)
        check.tap()
        XCTAssertTrue(app.staticTexts["Version Test"].exists, "Check must keep the tracked app in My Apps")
        XCTAssertTrue(app.buttons["ipa-watch-details-remove"].exists, "Check must not invoke Remove")
    }

    func testInstalledVersionEditorEnglish() { assertInstalledVersionEditor(language: "en") }

    func testInstalledVersionEditorArabic() { assertInstalledVersionEditor(language: "ar") }

    private func assertInstalledVersionEditor(language: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let arabic = language == "ar"
        app.launchArguments = ["-AppleLanguages", "(" + language + ")", "-AppleLocale", arabic ? "ar_KW" : "en_US",
                               "--test-version-editor", UUID().uuidString]
        app.launch()
        let details = app.buttons[arabic ? "تفاصيل التطبيق" : "App details"].firstMatch
        reveal(details, in: app)
        details.tap()
        XCTAssertFalse(app.buttons["ipa-watch-edit-version"].isHittable)
        XCTAssertFalse(app.buttons["ipa-watch-details-remove"].isHittable)
        let versionSection = app.buttons["ipa-watch-details-version"]
        reveal(versionSection, in: app)
        versionSection.tap()
        let editor = app.buttons["ipa-watch-edit-version"]
        reveal(editor, in: app)
        editor.tap()
        let version = app.textFields["ipa-watch-version-field-installed"]
        let build = app.textFields["ipa-watch-version-field-installed-build"]
        XCTAssertTrue(version.waitForExistence(timeout: 8))
        XCTAssertEqual(version.value as? String, "1.3.5")
        XCTAssertEqual(build.value as? String, "7")
        let clearVersion = app.buttons["ipa-watch-version-clear-installed"]
        let clearBuild = app.buttons["ipa-watch-version-clear-installed-build"]
        if clearVersion.isHittable { clearVersion.tap() }
        version.tap()
        if version.value as? String == "1.3.5" {
            version.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        }
        version.typeText("1.3.6c")
        XCTAssertEqual(version.value as? String, "1.3.6c")
        if clearBuild.isHittable { clearBuild.tap() }
        build.tap()
        if build.value as? String == "7" { build.typeText(XCUIKeyboardKey.delete.rawValue) }
        build.typeText("wrong")
        XCTAssertEqual(build.value as? String, "wrong")
        build.typeText("\n")
        XCTAssertTrue(app.staticTexts["ipa-watch-version-error"].waitForExistence(timeout: 8))
        XCTAssertEqual(version.value as? String, "1.3.6c")
        XCTAssertEqual(build.value as? String, "wrong")
        XCTAssertTrue(clearBuild.isHittable)
        clearBuild.tap()
        build.tap()
        build.typeText("149")
        XCTAssertEqual(build.value as? String, "149")
        build.typeText("\n")
        let saved = app.staticTexts["ipa-watch-version-saved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        XCTAssertEqual(saved.label, arabic ? "تم الحفظ" : "Saved")
        XCTAssertTrue(editor.exists)
        XCTAssertTrue(editor.label.contains("1.3.6c"))
        XCTAssertFalse(version.exists)

        app.terminate()
        app.launch()
        reveal(details, in: app)
        details.tap()
        XCTAssertFalse(editor.exists)
        reveal(versionSection, in: app)
        versionSection.tap()
        reveal(editor, in: app)
        XCTAssertTrue(editor.label.contains("1.3.6c"))
        editor.tap()
        XCTAssertTrue(version.waitForExistence(timeout: 8))
        XCTAssertEqual(version.value as? String, "1.3.6c")
        XCTAssertEqual(build.value as? String, "149")
        app.buttons[arabic ? "إلغاء" : "Cancel"].tap()
        reveal(versionSection, in: app)
        versionSection.tap()
        let manage = app.buttons["ipa-watch-details-manage"]
        reveal(manage, in: app)
        manage.tap()
        let monitor = app.switches["ipa-watch-monitor-app"].firstMatch
        reveal(monitor, in: app)
        XCTAssertEqual(monitor.value as? String, "0")
    }

    func testGlassThemeHomeSummaryUpdatesAndKeepsLighthouseSeparate() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-check-motion", UUID().uuidString,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en"]
        app.launch()
        let elements = app.descendants(matching: .any)
        let settings = elements["ipa-watch-settings-tab"].firstMatch
        let home = elements["ipa-watch-apps-tab"].firstMatch
        let picker = elements["ipa-watch-theme-picker"].firstMatch
        let summary = elements["ipa-watch-glass-summary"].firstMatch
        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let glass = app.buttons["Your Photo"].firstMatch
        XCTAssertTrue(glass.waitForExistence(timeout: 5))
        glass.tap()
        XCTAssertFalse(elements["ipa-watch-lighthouse-accent-picker"].firstMatch.exists)
        home.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let installed = summary.descendants(matching: .any)["ipa-watch-glass-installed"].firstMatch
        let updates = app.buttons["ipa-watch-glass-updates"]
        let current = summary.descendants(matching: .any)["ipa-watch-glass-current"].firstMatch
        XCTAssertEqual(installed.value as? String, "1")
        XCTAssertEqual(updates.value as? String, "0")
        XCTAssertEqual(current.value as? String, "0")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Glass-Home-Summary"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let sources = app.buttons["ipa-watch-glass-sources"]
        let myApps = app.buttons["ipa-watch-glass-my-apps"]
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        sources.tap()
        XCTAssertTrue(sources.isSelected)
        myApps.tap()
        XCTAssertTrue(myApps.isSelected)

        let addTab = elements["ipa-watch-add-tab"].firstMatch
        addTab.tap()
        XCTAssertTrue(app.textFields["ipa-watch-add-search"].waitForExistence(timeout: 6))
        let addScreenshot = XCTAttachment(screenshot: app.screenshot())
        addScreenshot.name = "Glass-Add"
        addScreenshot.lifetime = .keepAlways
        add(addScreenshot)
        settings.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let settingsScreenshot = XCTAttachment(screenshot: app.screenshot())
        settingsScreenshot.name = "Glass-Settings"
        settingsScreenshot.lifetime = .keepAlways
        add(settingsScreenshot)
        XCTAssertTrue(elements["ipa-watch-glass-choose-photo"].firstMatch.waitForExistence(timeout: 5))
        let glassAppearance = elements["ipa-watch-glass-appearance"].firstMatch
        XCTAssertTrue(glassAppearance.waitForExistence(timeout: 5))
        glassAppearance.tap()
        let light = app.buttons["Light"].firstMatch
        XCTAssertTrue(light.waitForExistence(timeout: 5))
        light.tap()
        home.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let lightScreenshot = XCTAttachment(screenshot: app.screenshot())
        lightScreenshot.name = "Glass-Light-Home"
        lightScreenshot.lifetime = .keepAlways
        add(lightScreenshot)

        app.buttons["ipa-watch-check-all"].tap()
        let newUpdate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"),
                                                  object: updates)
        XCTAssertEqual(XCTWaiter.wait(for: [newUpdate], timeout: 14), .completed)
        XCTAssertEqual(installed.value as? String, "1")
        updates.tap()
        XCTAssertFalse(summary.exists)
        home.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(updates.value as? String, "1")

        app.terminate()
        app.launch()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "Glass must survive relaunch.")
        settings.tap()
        picker.tap()
        let lighthouse = app.buttons["Lighthouse"].firstMatch
        XCTAssertTrue(lighthouse.waitForExistence(timeout: 5))
        lighthouse.tap()
        XCTAssertTrue(elements["ipa-watch-lighthouse-accent-picker"].firstMatch.waitForExistence(timeout: 5))
        home.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
    }

    func testCheckAllShowsVerifiedCompletionAndUpdatesBadge() {
        let app = XCUIApplication()
        app.launchArguments = ["--test-check-motion", UUID().uuidString,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en"]
        app.launch()

        let checkAll = app.buttons["ipa-watch-check-all"]
        let updates = app.buttons["ipa-watch-updates-tab"]
        reveal(checkAll, in: app)
        XCTAssertNotEqual(updates.value as? String, "1")
        checkAll.tap()
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Check complete"),
                                             object: checkAll)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 20), .completed)
        XCTAssertEqual(updates.value as? String, "1")
        XCTAssertTrue(app.staticTexts["ipa-watch-check-summary"].waitForExistence(timeout: 5))
        XCTAssertEqual(checkAll.value as? String, "Check complete")
    }

    func testUnverifiedBuildsListNamesAndOpensDetails() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-check-resume", UUID().uuidString, "--test-check-unverified",
                               "-ipa-watch-language", "en"]
        app.launch()
        let checkAll = app.buttons["ipa-watch-check-all"]
        reveal(checkAll, in: app)
        checkAll.tap()
        XCTAssertTrue(app.staticTexts["ipa-watch-check-summary"].waitForExistence(timeout: 45))
        XCTAssertEqual(app.staticTexts["ipa-watch-check-up-to-date"].label, "Up to date: 2")
        let disclosure = app.buttons["ipa-watch-check-build-unverified"]
        reveal(disclosure, in: app)
        XCTAssertEqual(disclosure.label, "Version matches, build not verified: 2")
        let first = app.buttons["ipa-watch-unverified-build-app-ipa-watch-fixture/resume-1"]
        let second = app.buttons["ipa-watch-unverified-build-app-ipa-watch-fixture/resume-2"]
        XCTAssertFalse(first.exists)
        XCTAssertFalse(second.exists)
        disclosure.tap()
        reveal(first, in: app)
        XCTAssertEqual(first.label, "Resume 1")
        XCTAssertEqual(second.label, "Resume 2")
        first.tap()
        XCTAssertTrue(app.navigationBars["Resume 1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["ipa-watch-details-version"].exists)
    }

    func testCheckAllKeepsProgressWhenLeavingAndReturning() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-check-resume", UUID().uuidString,
                               "-ipa-watch-language", "en"]
        app.launch()
        let checkAll = app.buttons["ipa-watch-check-all"]
        reveal(checkAll, in: app)
        checkAll.tap()

        let progress = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                  "Checking ", " of 21 apps")).firstMatch
        let reached = waitForCheckingCount(progress, atLeast: 7)
        XCTAssertGreaterThanOrEqual(reached, 7, "The check did not reach 7 of 21.")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 8)
        let returningAt = Date().timeIntervalSince1970
        app.activate()
        let summary = app.staticTexts["ipa-watch-check-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 30))
        if let value = summary.value as? String, let finishedAt = Double(value) {
            XCTAssertLessThan(finishedAt, returningAt, "The queue must finish before the app is brought back.")
        } else {
            XCTFail("Missing completion timestamp for the background check.")
        }
    }

    func testCheckAllResumesFromFirstUnfinishedAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-check-resume", UUID().uuidString, "--test-check-resume-slow",
                               "-ipa-watch-language", "en"]
        app.launch()
        let checkAll = app.buttons["ipa-watch-check-all"]
        reveal(checkAll, in: app)
        checkAll.tap()

        let progress = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                  "Checking ", " of 21 apps")).firstMatch
        let reached = waitForCheckingCount(progress, atLeast: 4)
        XCTAssertGreaterThanOrEqual(reached, 4, "The check did not reach 4 of 21.")
        app.terminate()
        app.launch()

        XCTAssertTrue(progress.waitForExistence(timeout: 15),
                      "The saved queue and its progress were not restored.")
        let resumed = checkingNumber(progress.label) ?? 0
        XCTAssertGreaterThanOrEqual(resumed, reached,
                                    "Relaunching restarted the check instead of resuming it.")
        let summary = app.staticTexts["ipa-watch-check-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 40))
    }

    private func checkingNumber(_ label: String) -> Int? {
        let parts = label.split(separator: " ")
        guard parts.count >= 2, parts[0] == "Checking" else { return nil }
        return Int(parts[1])
    }

    private func waitForCheckingCount(_ element: XCUIElement, atLeast target: Int) -> Int {
        var best = 0
        for _ in 0..<200 {
            if element.exists, let number = checkingNumber(element.label) {
                best = max(best, number)
                if best >= target { return best }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return best
    }

    func testNotificationAndLibrarySettingsStartCollapsed() {
        let app = launch()
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let notifications = app.buttons["ipa-watch-settings-notifications"]
        let library = app.buttons["ipa-watch-settings-library"]
        let testNotification = app.buttons["ipa-watch-test-notification"]
        let exportBackup = app.buttons["ipa-watch-backup-export"]
        reveal(notifications, in: app)
        XCTAssertFalse(testNotification.exists)
        XCTAssertFalse(exportBackup.exists)
        notifications.tap()
        reveal(testNotification, in: app)
        reveal(notifications, in: app, swipeTowardsTop: true)
        notifications.tap()
        XCTAssertFalse(testNotification.exists)
        reveal(library, in: app)
        library.tap()
        reveal(exportBackup, in: app)
        XCTAssertFalse(testNotification.exists)
        app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch.tap()
        settings.tap()
        reveal(library, in: app)
        XCTAssertFalse(exportBackup.exists)
    }

    func testForegroundTestNotificationThroughIOS() {
        let app = launch(badgeFixture: true)
        let settings = app.descendants(matching: .any)["ipa-watch-settings-tab"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let notificationSection = app.buttons["ipa-watch-settings-notifications"]
        reveal(notificationSection, in: app)
        notificationSection.tap()
        let test = app.buttons["ipa-watch-test-notification"]
        reveal(test, in: app)
        test.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        else if app.alerts.buttons["Allow"].exists { app.alerts.buttons["Allow"].tap() }
        let delivered = app.staticTexts["Test notification delivered while IPA Watch was open."]
        XCTAssertTrue(delivered.waitForExistence(timeout: 20), "The iOS foreground delivery callback did not fire.")

        let badge = app.descendants(matching: .any)["ipa-watch-system-badge"].firstMatch
        let home = app.descendants(matching: .any)["ipa-watch-apps-tab"].firstMatch
        home.tap()
        let checkAll = app.buttons["ipa-watch-check-all"]
        XCTAssertTrue(checkAll.waitForExistence(timeout: 10))
        checkAll.tap()
        let summary = app.staticTexts["ipa-watch-check-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 15))
        XCTAssertTrue(summary.label.contains("1 updates"))
        settings.tap()
        reveal(notificationSection, in: app)
        notificationSection.tap()
        let updateNotice = app.staticTexts["ipa-watch-delivered-update"]
        reveal(updateNotice, in: app)
        XCTAssertTrue(updateNotice.label.contains("Badge Test"))
        waitForValue("1", on: badge)
        let updates = app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch
        XCTAssertTrue(updates.waitForExistence(timeout: 10))
        waitForValue("1", on: updates)
        updates.tap()
        let mark = app.buttons["ipa-watch-confirm-installation"]
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        XCTAssertTrue(mark.isHittable, "Confirm installation should be visible without opening App details.")
        mark.tap()
        let confirm = app.buttons["ipa-watch-install-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        waitForValue("", on: updates)
        settings.tap()
        reveal(notificationSection, in: app)
        notificationSection.tap()
        reveal(badge, in: app)
        waitForValue("0", on: badge)
    }

    func testMarkInstalledFromUpdatesCanCancelThenConfirm() {
        continueAfterFailure = false
        let app = launch(badgeFixture: true, installConfirmationFixture: true)
        let updates = app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch
        XCTAssertTrue(updates.waitForExistence(timeout: 10))
        updates.tap()

        let mark = app.buttons["ipa-watch-confirm-installation"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        mark.tap()
        let cancel = app.buttons["ipa-watch-install-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()

        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        mark.tap()
        let confirm = app.buttons["ipa-watch-install-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(mark.waitForNonExistence(timeout: 10))
    }

    func testCompactCardsEnglish() { assertCompactCards(language: "en") }

    func testCompactCardsArabic() { assertCompactCards(language: "ar") }

    private func assertCompactCards(language: String) {
        let app = launch(badgeFixture: true, language: language, compactCards: true)
        let status = app.staticTexts["ipa-watch-app-card-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        XCTAssertTrue(status.label.contains("1.0 → 2.0"))
        XCTAssertTrue(app.frame.contains(status.frame))
        XCTAssertFalse(app.buttons["ipa-watch-confirm-installation"].isHittable)
        app.descendants(matching: .any)["ipa-watch-updates-tab"].firstMatch.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        XCTAssertEqual(app.staticTexts.matching(identifier: "ipa-watch-app-card-status").count, 1)
        XCTAssertTrue(app.frame.contains(status.frame))
    }

    func testEnglishAddScrollAndIPAImportWithKeyboardClosed() {
        assertAddImport(language: "en", keyboard: false)
    }

    func testArabicAddScrollAndIPAImportAfterTyping() {
        assertAddImport(language: "ar", keyboard: true)
    }

    private func assertAddImport(language: String, keyboard: Bool) {
        let app = launch(language: language)
        let add = app.descendants(matching: .any)["ipa-watch-add-tab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let screen = app.scrollViews.firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 10))
        if keyboard {
            let link = app.textFields["ipa-watch-add-link"]
            XCTAssertTrue(link.waitForExistence(timeout: 10))
            link.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            link.typeText("https://")
        }
        let picker = app.buttons["ipa-watch-import-ipa"]
        for _ in 0..<5 {
            if picker.isHittable && picker.frame.maxY <= screen.frame.maxY - 2 { break }
            screen.swipeUp()
        }
        XCTAssertTrue(picker.isHittable)
        XCTAssertLessThanOrEqual(picker.frame.maxY, screen.frame.maxY)
        for id in ["ipa-watch-import-source", "ipa-watch-import-inventory"] {
            XCTAssertTrue(app.buttons[id].isHittable)
        }
        picker.tap()
        XCTAssertTrue(app.buttons["ipa-watch-close-document-picker"].waitForExistence(timeout: 12))
    }

    func testSourcesFoldInlineWithoutTrackingInSystemAndAurora() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for theme in ["system", "aurora"] {
            app.launchArguments = ["--test-inline-catalog", UUID().uuidString, "--test-reset-folders",
                                   "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                   "-ipa-watch-language", "en", "-ipa-watch-theme", theme]
            app.launch()

            let sources = app.buttons["ipa-watch-glass-sources"]
            let myApps = app.buttons["ipa-watch-glass-my-apps"]
            reveal(sources, in: app)
            sources.tap()
            let folder = app.buttons["ipa-watch-source-folder-toggle-inline-catalog"]
            let first = app.staticTexts["Catalog Example 1"]
            let track = app.buttons["ipa-watch-catalog-track-inline-catalog-1"]
            XCTAssertTrue(folder.waitForExistence(timeout: 8), theme)
            XCTAssertTrue(folder.label.contains("2") || folder.staticTexts["2"].exists, theme)
            XCTAssertFalse(first.exists, theme)
            folder.tap()
            XCTAssertTrue(first.waitForExistence(timeout: 8), theme)
            XCTAssertTrue(track.exists, theme)
            reveal(folder, in: app, swipeTowardsTop: true)
            folder.tap()
            let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: first)
            XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 5), .completed, theme)
            reveal(myApps, in: app, swipeTowardsTop: true)
            myApps.tap()
            XCTAssertFalse(first.exists, theme + ": browsing must not track")
            app.terminate()
        }
    }

    func testSourcesAddSourceReportsFormatErrorsWithoutSaving() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-folder-apps", UUID().uuidString, "--test-reset-folders",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-ipa-watch-language", "en"]
        app.launch()
        let picker = app.segmentedControls["ipa-watch-app-list"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.buttons["Sources"].tap()
        let addSource = app.buttons["ipa-watch-add-source"].firstMatch
        XCTAssertTrue(addSource.waitForExistence(timeout: 10))
        if addSource.isHittable {
            addSource.tap()
        } else {
            addSource.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let field = app.textFields["ipa-watch-add-source-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("not-a-source-link")
        let preview = app.buttons["ipa-watch-source-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        reveal(preview, in: app)
        preview.tap()
        let error = app.staticTexts["ipa-watch-source-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertTrue(error.label.localizedCaseInsensitiveContains("source"), error.label)
        XCTAssertFalse(app.buttons["ipa-watch-source-save"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AddSource-Format-Error-en"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipeTowardsTop: Bool = false) {
        for _ in 0..<4 {
            if element.waitForExistence(timeout: 3) && element.isHittable { return }
            if swipeTowardsTop { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.isHittable, "Could not reach \(element)")
    }

    private func waitForValue(_ value: String, on element: XCUIElement) {
        let matches = NSPredicate { _, _ in element.exists && (element.value as? String ?? "") == value }
        expectation(for: matches, evaluatedWith: nil)
        waitForExpectations(timeout: 12)
    }

    private func launch(badgeFixture: Bool = false, language: String = "en", compactCards: Bool = false,
                        installConfirmationFixture: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(" + language + ")", "-AppleLocale", language == "ar" ? "ar_KW" : "en_US"]
        if badgeFixture { app.launchArguments.append("--test-badge") }
        if compactCards { app.launchArguments.append("--test-compact-cards") }
        if installConfirmationFixture { app.launchArguments.append("--test-install-confirmation") }
        app.launch()
        return app
    }
}
