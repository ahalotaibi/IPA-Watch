from pathlib import Path
import hashlib, base64, json

def replace(path, old, new):
    p=Path(path); s=p.read_text(encoding="utf-8")
    assert s.count(old)==1,(path,old[:100],s.count(old))
    p.write_text(s.replace(old,new,1),encoding="utf-8")

art=base64.b64decode(Path("beta-overlay/.github/validation/ronin-original.jpg.b64").read_text().strip(),validate=True)
assert hashlib.sha256(art).hexdigest()=="85d9e59b4edcc812ed3302696eef627fbc9d261cb8903eafe9c839bec27492b1"
assets=Path("ios/Sources/Assets.xcassets/RoninBackdrop.imageset")
assets.mkdir(parents=True,exist_ok=False)
(assets/"ronin.jpg").write_bytes(art)
(assets/"Contents.json").write_text(json.dumps({"images":[{"filename":"ronin.jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}},indent=2))

core="ios/Sources/Core.swift"
watch="ios/Sources/WatchView.swift"
replace(core,"case system, aurora, snow, lighthouse, glass, neonOrbit, firelight","case system, aurora, snow, lighthouse, glass, neonOrbit, firelight, ronin")
replace(watch,"        case .neonOrbit, .firelight: .black","        case .neonOrbit, .firelight, .ronin: .black")
replace(watch,"        if theme == .firelight { return Color(red: 1.0, green: 0.68, blue: 0.36) }",
               "        if theme == .firelight { return Color(red: 1.0, green: 0.68, blue: 0.36) }\n        if theme == .ronin { return Color(red: 0.98, green: 0.47, blue: 0.50) }")
replace(watch,"        case .firelight: FirelightBackground(checking: store.checkingAll || manualCheckStarted != nil)",
               "        case .firelight: FirelightBackground(checking: store.checkingAll || manualCheckStarted != nil)\n        case .ronin: RoninBackground(checking: store.checkingAll || manualCheckStarted != nil)")
replace(watch,"            } else if theme == .neonOrbit || theme == .firelight {",
               "            } else if theme == .neonOrbit || theme == .firelight || theme == .ronin {")
replace(watch,'            (.firelight, "theme-firelight", "flame.fill")',
               '            (.firelight, "theme-firelight", "flame.fill"),\n            (.ronin, "theme-ronin", "moon.haze.fill")')
replace(watch,"private struct FirelightBackground: View {",r'''// Original illustrated samurai landscape; only sparse scarlet petals and embers animate.
private struct RoninBackground: View {
    let checking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
            if !reduceTransparency {
                GeometryReader { geo in
                    Image("RoninBackdrop")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .overlay(Color.black.opacity(0.14))
                }
                TimelineView(.animation(minimumInterval: checking ? 1.0 / 15.0 : 1.0 / 24.0,
                                        paused: reduceMotion || scenePhase != .active)) { timeline in
                    let time = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, size in
                        let unit = min(size.width, size.height)
                        for i in 0..<18 {
                            let seed = Double(i + 1)
                            let age = (time * (0.085 + seed.truncatingRemainder(dividingBy: 5) * 0.014) + seed * 0.193)
                                .truncatingRemainder(dividingBy: 1.0)
                            let drift = sin(seed * 2.399 + age * 4.1) * 0.08
                            let lane = (seed * 0.61803398875).truncatingRemainder(dividingBy: 1)
                            let x = size.width * CGFloat(max(0.04, min(0.96, lane + drift)))
                            let y = size.height * CGFloat(0.92 - age * 0.50)
                            let radius = unit * CGFloat(0.0018 + seed.truncatingRemainder(dividingBy: 3) * 0.0009)
                            let opacity = sin(age * Double.pi) * 0.5
                            let spark = Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                               width: radius * 2, height: radius * 2))
                            context.fill(spark, with: .color(Color(red: 1, green: 0.18, blue: 0.12).opacity(opacity)))
                            var streak = Path()
                            streak.move(to: CGPoint(x: x + radius * 0.75, y: y + radius * 5))
                            streak.addLine(to: CGPoint(x: x, y: y))
                            context.stroke(streak, with: .color(Color(red: 1, green: 0.22, blue: 0.14).opacity(opacity * 0.35)),
                                           style: StrokeStyle(lineWidth: radius * 0.8, lineCap: .round))
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FirelightBackground: View {''')
labels={"en":"Ronin","ar":"رونين","de":"Ronin","es":"Ronin","fr":"Ronin","hi":"रोनिन","ja":"浪人","ko":"로닌","ur":"رونن"}
for lang,label in labels.items():
    p=Path(f"ios/Sources/{lang}.lproj/Localizable.strings")
    t=p.read_text(encoding="utf-8")
    assert '"theme-ronin"' not in t
    p.write_text(t.rstrip()+f'\n"theme-ronin" = "{label}";\n',encoding="utf-8")
replace("ios/Tests/CoreTests.swift","XCTAssertEqual(themes, [.system, .aurora, .snow, .lighthouse, .glass, .neonOrbit, .firelight])",
                                   "XCTAssertEqual(themes, [.system, .aurora, .snow, .lighthouse, .glass, .neonOrbit, .firelight, .ronin])")
replace("ios/Tests/CoreTests.swift",'        XCTAssertEqual(WatchView.resolveTheme(selection: "firelight", legacyAuroraEnabled: true), .firelight)',
                                   '        XCTAssertEqual(WatchView.resolveTheme(selection: "firelight", legacyAuroraEnabled: true), .firelight)\n        XCTAssertEqual(WatchView.resolveTheme(selection: "ronin", legacyAuroraEnabled: true), .ronin)')
replace("ios/UITests/IPAWatchUITests.swift",'        let names = ["lighthouse", "snow", "aurora", "glass", "neonOrbit", "firelight", "system"]',
                                            '        let names = ["lighthouse", "snow", "aurora", "glass", "neonOrbit", "firelight", "ronin", "system"]')
replace("ios/UITests/IPAWatchUITests.swift",'        options[6].tap()',
                                            '        for _ in 0..<4 {\n            if options[7].isHittable { break }\n            app.swipeUp()\n        }\n        XCTAssertTrue(options[7].isHittable)\n        options[7].tap()')
print("Ronin original image and animated embers integrated. System remains the final option.")
