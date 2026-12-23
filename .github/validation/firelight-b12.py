from pathlib import Path

def replace(path, old, new):
    p = Path(path)
    s = p.read_text(encoding="utf-8")
    assert s.count(old) == 1, (path, old, s.count(old))
    p.write_text(s.replace(old, new, 1), encoding="utf-8")

core = "ios/Sources/Core.swift"
watch = "ios/Sources/WatchView.swift"
replace(core, "case system, aurora, snow, lighthouse, glass, neonOrbit", "case system, aurora, snow, lighthouse, glass, neonOrbit, firelight")
replace(watch, "        case .neonOrbit: .black", "        case .neonOrbit, .firelight: .black")
replace(watch, "        if theme == .neonOrbit { return Color(red: 0.57, green: 0.88, blue: 0.98) }", "        if theme == .neonOrbit { return Color(red: 0.57, green: 0.88, blue: 0.98) }\n        if theme == .firelight { return Color(red: 1.0, green: 0.68, blue: 0.36) }")
replace(watch, "        case .neonOrbit: NeonOrbitBackground(checking: store.checkingAll || manualCheckStarted != nil)", "        case .neonOrbit: NeonOrbitBackground(checking: store.checkingAll || manualCheckStarted != nil)\n        case .firelight: FirelightBackground(checking: store.checkingAll || manualCheckStarted != nil)")
replace(watch, "            } else if theme == .neonOrbit {\n                Color.black.ignoresSafeArea() // The active page owns the single animated surface.", "            } else if theme == .neonOrbit || theme == .firelight {\n                Color.black.ignoresSafeArea() // The active page owns the single animated surface.")
replace(watch, '''        let choices: [(WatchTheme, LocalizedStringKey, String)] = [
            (.lighthouse, "theme-lighthouse", "light.beacon.max"),
            (.snow, "theme-snow", "snowflake"),
            (.aurora, "palette-aurora", "sparkles"),
            (.glass, "theme-glass", "photo"),
            (.system, "theme-system", "gearshape"),
            (.neonOrbit, "theme-neon-orbit", "circle.dashed")
        ]''', '''        let customChoices: [(WatchTheme, LocalizedStringKey, String)] = [
            (.lighthouse, "theme-lighthouse", "light.beacon.max"),
            (.snow, "theme-snow", "snowflake"),
            (.aurora, "palette-aurora", "sparkles"),
            (.glass, "theme-glass", "photo"),
            (.neonOrbit, "theme-neon-orbit", "circle.dashed"),
            (.firelight, "theme-firelight", "flame.fill")
        ]
        // System always follows all custom choices, including future themes.
        let choices: [(WatchTheme, LocalizedStringKey, String)] = customChoices + [(.system, "theme-system", "gearshape")]''')
replace(watch, "private struct NeonOrbitBackground: View {", r'''// Original procedural ember-and-flame artwork. No external wallpaper assets or video.
private struct FirelightBackground: View {
    let checking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
            if !reduceTransparency {
                TimelineView(.animation(minimumInterval: checking ? 1.0 / 15.0 : 1.0 / 24.0,
                                        paused: reduceMotion || scenePhase != .active)) { timeline in
                    let time = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, size in
                        let unit = min(size.width, size.height)
                        let base = CGPoint(x: size.width * 0.5, y: size.height * 0.80)
                        let glowRadius = unit * 0.52
                        let glow = Path(ellipseIn: CGRect(x: base.x - glowRadius, y: base.y - glowRadius,
                                                         width: glowRadius * 2, height: glowRadius * 2))
                        context.fill(glow, with: .radialGradient(Gradient(colors: [
                            Color(red: 0.85, green: 0.11, blue: 0.015).opacity(0.22),
                            Color(red: 0.55, green: 0.07, blue: 0.01).opacity(0.10),
                            Color.clear
                        ]), center: base, startRadius: 0, endRadius: glowRadius))

                        // Softly flickering, overlapping flame tongues with a warm core.
                        let tongues: [(offset: CGFloat, width: CGFloat, height: CGFloat, seed: Double)] = [
                            (-0.15, 0.22, 0.31, 0.4), (0.15, 0.23, 0.34, 2.9),
                            (-0.07, 0.28, 0.46, 1.6), (0.09, 0.24, 0.41, 4.4),
                            (0.0, 0.19, 0.36, 3.3)
                        ]
                        for (offset, width, height, seed) in tongues {
                            let x = base.x + offset * unit
                            let flicker = CGFloat(sin(time * 3.1 + seed) * 0.08 + sin(time * 5.3 + seed * 2) * 0.035)
                            let h = unit * height * (1 + flicker)
                            let w = unit * width
                            let lean = CGFloat(sin(time * 2.7 + seed) * 0.16 + sin(time * 4.4 + seed) * 0.045) * w
                            let origin = CGPoint(x: x, y: base.y)
                            let outer = flame(base: origin, width: w, height: h, lean: lean)
                            let tip = CGPoint(x: x + lean, y: base.y - h)
                            context.fill(outer, with: .linearGradient(Gradient(colors: [
                                Color(red: 1, green: 0.22, blue: 0.02).opacity(0.30),
                                Color(red: 0.96, green: 0.36, blue: 0.035).opacity(0.37),
                                Color(red: 0.60, green: 0.10, blue: 0.015).opacity(0.22)
                            ]), startPoint: tip, endPoint: origin))
                            let inner = flame(base: CGPoint(x: x, y: base.y - unit * 0.008),
                                              width: w * 0.59, height: h * 0.65, lean: lean * 0.58)
                            context.fill(inner, with: .linearGradient(Gradient(colors: [
                                Color(red: 1, green: 0.49, blue: 0.04).opacity(0.32),
                                Color(red: 1, green: 0.76, blue: 0.22).opacity(0.52),
                                Color(red: 1, green: 0.91, blue: 0.55).opacity(0.42)
                            ]), startPoint: CGPoint(x: x, y: base.y - h * 0.65), endPoint: origin))
                        }
                        // Sparse warm sparks rise and fade; deterministic positions, no particle state or blur.
                        for i in 0..<13 {
                            let seed = Double(i)
                            let age = (time * (0.18 + seed.truncatingRemainder(dividingBy: 4) * 0.012) + seed * 0.173)
                                .truncatingRemainder(dividingBy: 1.0)
                            let x = base.x + unit * CGFloat(sin(seed * 2.39) * 0.14 + sin(age * 4.5 + seed) * 0.07)
                            let y = base.y - unit * CGFloat(0.12 + age * 0.55)
                            let radius = unit * CGFloat(0.002 + (1 - age) * 0.0027)
                            let opacity = sin(age * .pi) * 0.42
                            let dot = Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                              width: radius * 2, height: radius * 2))
                            context.fill(dot, with: .color(Color(red: 1, green: 0.55, blue: 0.13).opacity(opacity)))
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func flame(base: CGPoint, width: CGFloat, height: CGFloat, lean: CGFloat) -> Path {
        let x = base.x, y = base.y
        var p = Path()
        p.move(to: CGPoint(x: x - width * 0.52, y: y))
        p.addCurve(to: CGPoint(x: x - width * 0.20 + lean * 0.4, y: y - height * 0.58),
                   control1: CGPoint(x: x - width * 0.75, y: y - height * 0.19),
                   control2: CGPoint(x: x - width * 0.03, y: y - height * 0.32))
        p.addQuadCurve(to: CGPoint(x: x + lean, y: y - height),
                       control: CGPoint(x: x + width * 0.12 + lean, y: y - height * 0.78))
        p.addCurve(to: CGPoint(x: x + width * 0.48, y: y),
                   control1: CGPoint(x: x - width * 0.06 + lean, y: y - height * 0.62),
                   control2: CGPoint(x: x + width * 0.75, y: y - height * 0.23))
        p.addQuadCurve(to: CGPoint(x: x - width * 0.52, y: y),
                       control: CGPoint(x: x, y: y + width * 0.18))
        p.closeSubpath()
        return p
    }
}

private struct NeonOrbitBackground: View {''')
labels = {"en":"Fogata","ar":"وهج النار","de":"Feuerlicht","es":"Fogata","fr":"Feu de camp","hi":"अग्नि की चमक","ja":"焚き火","ko":"모닥불","ur":"آگ کی روشنی"}
for lang, label in labels.items():
    p = Path(f"ios/Sources/{lang}.lproj/Localizable.strings")
    s = p.read_text(encoding="utf-8")
    assert '"theme-firelight"' not in s
    p.write_text(s.rstrip()+f'\n"theme-firelight" = "{label}";\n', encoding="utf-8")
replace("ios/Tests/CoreTests.swift", "XCTAssertEqual(themes, [.system, .aurora, .snow, .lighthouse, .glass, .neonOrbit])", "XCTAssertEqual(themes, [.system, .aurora, .snow, .lighthouse, .glass, .neonOrbit, .firelight])")
replace("ios/Tests/CoreTests.swift", '        XCTAssertEqual(WatchView.resolveTheme(selection: "neonOrbit", legacyAuroraEnabled: true), .neonOrbit)', '        XCTAssertEqual(WatchView.resolveTheme(selection: "neonOrbit", legacyAuroraEnabled: true), .neonOrbit)\n        XCTAssertEqual(WatchView.resolveTheme(selection: "firelight", legacyAuroraEnabled: true), .firelight)')
replace("ios/UITests/IPAWatchUITests.swift", '        let names = ["lighthouse", "snow", "aurora", "glass", "system", "neonOrbit"]', '        let names = ["lighthouse", "snow", "aurora", "glass", "neonOrbit", "firelight", "system"]')
replace("ios/UITests/IPAWatchUITests.swift", '        options[4].tap()', '        options[6].tap()')
print("Fogata theme integrated; System permanently appended after custom choices.")


# Inventory matching: legacy GitHub/website tracked entries may have no saved
# bundleId even when the inspected IPA metadata identifies the app exactly.
replace("ios/Sources/Imports.swift", r'''        Set(apps.filter(\.inMyApps).compactMap { app in
            guard let bundle = app.bundleId else { return nil }
            let normalized = normalizedID(bundle)
            return normalized.isEmpty ? nil : normalized
        })''', r'''        Set(apps.filter(\.inMyApps).compactMap { app in
            // Explicit installed identity takes priority. Only fall back to
            // locally imported or previously verified package metadata.
            // Never classify by app name or accept unrelated catalog entries.
            let candidates = [app.bundleId, app.importedBundleId,
                              app.release?.verifiedPackage?.bundleID,
                              app.latest?.verifiedPackage?.bundleID,
                              app.feed?.verifiedPackage?.bundleID]
            return candidates.compactMap { $0.map(normalizedID) }.first {
                !$0.isEmpty
            }
        })''')
# Extend the existing targeted unit fixture so the workflow runs this regression.
replace("ios/Tests/CoreTests.swift", r'''        XCTAssertFalse(InventoryScanSelection.selectableIDs(records, tracked: tracked).contains("org.example.first"))
    }''', r'''        XCTAssertFalse(InventoryScanSelection.selectableIDs(records, tracked: tracked).contains("org.example.first"))

        let u = try XCTUnwrap(URL(string: "https://example.com/package.ipa"))
        var verified = Release(tag: "1.0", url: u, assets: [])
        verified.verifiedPackage = VerifiedPackage(bundleID: "org.example.second", version: "1.0", build: "1", assetURL: u)
        let github = TrackedApp(repo: "example/app", installed: "1.0", latest: verified, provider: .github)
        var imported = TrackedApp(repo: "", installed: "1.0", latest: nil, provider: .ipa, name: "Imported")
        imported.importedBundleId = " ORG.EXAMPLE.THIRD "
        let explicit = TrackedApp(repo: "example/other", installed: "1.0", latest: verified, provider: .github,
                                  bundleId: "org.example.explicit")
        let possibleCatalog = TrackedApp(repo: "", installed: "", latest: verified, provider: .source)
        XCTAssertEqual(InventoryScanSelection.trackedBundleIDs([github, imported]), ["org.example.second", "org.example.third"])
        XCTAssertEqual(InventoryScanSelection.trackedBundleIDs([explicit]), ["org.example.explicit"])
        XCTAssertTrue(InventoryScanSelection.trackedBundleIDs([possibleCatalog]).isEmpty)
        XCTAssertEqual(InventoryScanSelection.visibleEntries(records, tracked: InventoryScanSelection.trackedBundleIDs([github, imported]),
                                                             query: "", untrackedOnly: true).map(\.bundleId),
                       ["org.example.first", "org.example.catalog"])
    }''')
print("Scan matches saved or verified package bundle IDs; exact identity only.")
