from pathlib import Path
import re
root=Path("ios/Sources")
def edit(p, old, new):
    s=p.read_text()
    assert s.count(old)==1,(str(p),old[:100],s.count(old))
    p.write_text(s.replace(old,new,1))
original=root/"OriginalTendie.swift"
edit(original,'    case fogata = "Fogata", ronin = "Ronin"','    case fogata = "Fogata", ronin = "Ronin", icu = "I_C_U"')
edit(original,'    var duration: Double { self == .fogata ? 5.067655429002428 : 18.33333318763309 }','''    var duration: Double {
        switch self {
        case .fogata: return 5.067655429002428
        case .ronin: return 18.33333318763309
        case .icu: return 20.0
        }
    }''')
edit(original,'    var sizeText: String { self == .fogata ? "23.3 MB" : "47.9 MB" }','''    var sizeText: String {
        switch self {
        case .fogata: return "23.3 MB"
        case .ronin: return "47.9 MB"
        case .icu: return "28.9 MB"
        }
    }''')
edit(original,'''        self == .fogata
        ? "ee44e673de0178170f6ef98653fa2d6193f554f240e41f89a9fea88b0c8568bd"
        : "8017f2d5e0d528cee83d8b6e2138836b0cf07260fcf52fb4bf9afe20c715bfa5"''','''        switch self {
        case .fogata: return "ee44e673de0178170f6ef98653fa2d6193f554f240e41f89a9fea88b0c8568bd"
        case .ronin: return "8017f2d5e0d528cee83d8b6e2138836b0cf07260fcf52fb4bf9afe20c715bfa5"
        case .icu: return "51ab9ba74dc69fc609a988eb938a6e849e8b43bdfdea05cc5dcbcd110631530e"
        }''')
w=root/"WatchView.swift"
edit(w,'    @ViewBuilder\n    private var themeBackground: some View {','''    // The persisted neonOrbit identifier is intentionally retained to migrate
    // older preferences to the new original I_C_U artwork.
    private var originalThemePack: OriginalTendiePack? {
        switch theme {
        case .neonOrbit: return .icu
        case .firelight: return .fogata
        case .ronin: return .ronin
        default: return nil
        }
    }

    @ViewBuilder
    private var themeBackground: some View {''')
edit(w,'        case .neonOrbit: NeonOrbitBackground(checking: store.checkingAll || manualCheckStarted != nil)','        case .neonOrbit: OriginalTendieBackdrop(pack: .icu, assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil)')
edit(w,'''            } else if theme == .firelight || theme == .ronin {
                OriginalTendieBackdrop(pack: theme == .firelight ? .fogata : .ronin,
                    assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil,
                    drivesPlayback: true)
            } else if theme == .neonOrbit {
                Color.black.ignoresSafeArea() // The active page owns the single animated surface.''','''            } else if let pack = originalThemePack {
                OriginalTendieBackdrop(pack: pack,
                    assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil,
                    drivesPlayback: true)''')
edit(w,'''            if theme == .firelight || theme == .ronin {
                let pack: OriginalTendiePack = theme == .firelight ? .fogata : .ronin
                if OriginalTendieDisk.bundledFolder(pack) == nil {
                    OriginalThemeDownloadRow(pack: pack, assets: originalThemeAssets)
                        .listRowBackground(settingsRowBackdrop)
                }
            }''','''            if let pack = originalThemePack, OriginalTendieDisk.bundledFolder(pack) == nil {
                OriginalThemeDownloadRow(pack: pack, assets: originalThemeAssets)
                    .listRowBackground(settingsRowBackdrop)
            }''')
s=w.read_text()
assert s.count('else if theme == .firelight || theme == .ronin {')==2
s=s.replace('else if theme == .firelight || theme == .ronin {','else if originalThemePack != nil {')
assert s.count('(.neonOrbit, "theme-neon-orbit", "circle.dashed")')==1
s=s.replace('(.neonOrbit, "theme-neon-orbit", "circle.dashed")','(.neonOrbit, "theme-icu", "eye")')
assert s.count('if theme == .neonOrbit { return Color(red: 0.57, green: 0.88, blue: 0.98) }')==1
s=s.replace('if theme == .neonOrbit { return Color(red: 0.57, green: 0.88, blue: 0.98) }','if theme == .neonOrbit { return Color(red: 0.34, green: 0.96, blue: 0.75) }')
a=s.index('private struct NeonOrbitBackground: View {')
b=s.index('private struct AuroraBackground: View {',a)
s=s[:a]+s[b:]
assert 'NeonOrbitBackground' not in s
w.write_text(s)
for p in root.glob("*.lproj/Localizable.strings"):
    s=p.read_text()
    s,n=re.subn(r'"theme-neon-orbit"\s*=\s*"[^"]*";','"theme-icu" = "I_C_U";',s)
    assert n==1,(str(p),n)
    p.write_text(s)
test=Path("ios/Tests/OriginalTendieTests.swift")
edit(test,'''        XCTAssertEqual(ron.frameCount, 400)
        XCTAssertEqual(fog.duration''','''        XCTAssertEqual(ron.frameCount, 400)
        let icu = OriginalTendiePack.icu
        XCTAssertEqual(icu.frameCount, 400)
        XCTAssertEqual(icu.duration, 20.0, accuracy: 0.000001)
        XCTAssertEqual(icu.downloadURL.lastPathComponent, "I_C_U.tendies")
        XCTAssertEqual(fog.duration''')
edit(test,'        for pack in [fog, ron] {','        for pack in [fog, ron, icu] {')
project=Path("ios/project.yml")
edit(project,'''      - path: Tests/OriginalThemeFixtures/Ronin.tendies
        buildPhase: resources''','''      - path: Tests/OriginalThemeFixtures/Ronin.tendies
        buildPhase: resources
      - path: Tests/OriginalThemeFixtures/I_C_U.tendies
        buildPhase: resources''')
