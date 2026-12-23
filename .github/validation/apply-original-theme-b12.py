from pathlib import Path
import shutil

p=Path("ios/Sources/WatchView.swift")
s=p.read_text()
def edit(a,b):
    global s
    assert s.count(a)==1,(a[:80],s.count(a))
    s=s.replace(a,b,1)

edit("struct WatchView: View {","struct WatchView: View {\n    @StateObject private var originalThemeAssets = OriginalThemeStore()")
edit("        case .firelight: FirelightBackground(checking: store.checkingAll || manualCheckStarted != nil)",
     "        case .firelight: OriginalTendieBackdrop(pack: .fogata, assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil)")
edit("        case .ronin: RoninBackground(checking: store.checkingAll || manualCheckStarted != nil)",
     "        case .ronin: OriginalTendieBackdrop(pack: .ronin, assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil)")
a=s.index("// Original illustrated samurai landscape;")
b=s.index("private struct NeonOrbitBackground: View {",a)
assert "private struct FirelightBackground:" in s[a:b] and "private struct RoninBackground:" in s[a:b]
s=s[:a]+s[b:]
edit("            settingsThemeRow.listRowBackground(Color.clear)\n            if theme == .aurora {",'''            settingsThemeRow.listRowBackground(Color.clear)
            if theme == .firelight || theme == .ronin {
                OriginalThemeDownloadRow(pack: theme == .firelight ? .fogata : .ronin, assets: originalThemeAssets)
                    .listRowBackground(settingsRowBackdrop)
            }
            if theme == .aurora {''')
# Your Photo always immediately precedes System regardless of future built-in themes.
edit('            (.glass, "theme-glass", "photo"),\n','')
edit('customChoices + [(.system, "theme-system", "gearshape")]',
     'customChoices + [(.glass, "theme-glass", "photo"), (.system, "theme-system", "gearshape")]')
p.write_text(s)
ui=Path("ios/UITests/IPAWatchUITests.swift")
u=ui.read_text()
a='let names = ["lighthouse", "snow", "aurora", "glass", "neonOrbit", "firelight", "ronin", "system"]'
b='let names = ["lighthouse", "snow", "aurora", "neonOrbit", "firelight", "ronin", "glass", "system"]'
assert u.count(a)==1
ui.write_text(u.replace(a,b,1))
art=Path("ios/Sources/Assets.xcassets/RoninBackdrop.imageset")
assert art.is_dir()
shutil.rmtree(art)
shutil.copyfile("beta-overlay/.github/validation/OriginalTendie.swift","ios/Sources/OriginalTendie.swift")
shutil.copyfile("beta-overlay/.github/validation/OriginalTendieTests.swift","ios/Tests/OriginalTendieTests.swift")
# Add labels at least in English and Arabic; other locales fall back to English.
labels={
"en": {"theme-download-original":"Download original theme", "theme-downloading-original":"Downloading original theme…", "theme-original-ready":"Original theme downloaded", "theme-original-download-failed":"Download or verification failed. Try again.", "theme-original-source":"Original artwork · TendieMaker Gallery"},
"ar": {"theme-download-original":"تنزيل الثيم الأصلي", "theme-downloading-original":"جارٍ تنزيل الثيم الأصلي…", "theme-original-ready":"تم تنزيل الثيم الأصلي", "theme-original-download-failed":"تعذّر التنزيل أو التحقق؛ حاول مرة ثانية.", "theme-original-source":"العمل الأصلي · معرض TendieMaker"}
}
for lang,values in labels.items():
    p=Path(f"ios/Sources/{lang}.lproj/Localizable.strings")
    t=p.read_text()
    for key,value in values.items():
        assert f'"{key}"' not in t
        t+=f'\n"{key}" = "{value}";'
    p.write_text(t+"\n")
print("Original Fogata and Ronin linked to verified developer packs; generated replacements removed.")
# Original publisher downloads are simulator test fixtures and never part of the app bundle.
project=Path("ios/project.yml")
y=project.read_text()
old="      - Tests\n"
new="""      - path: Tests
        excludes: [OriginalThemeFixtures]
      - path: Tests/OriginalThemeFixtures/Fogata.tendies
        buildPhase: resources
      - path: Tests/OriginalThemeFixtures/Ronin.tendies
        buildPhase: resources
"""
assert y.count(old)==1
project.write_text(y.replace(old,new,1))
