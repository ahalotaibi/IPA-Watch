from pathlib import Path
root=Path("ios/Sources")
def edit(p, old, new):
    s=p.read_text()
    assert s.count(old)==1,(str(p),old[:100],s.count(old))
    p.write_text(s.replace(old,new,1))
p=root/"LocalSigning.swift"
edit(p,'    @State private var preferPairedInstall = false','''    @State private var preferPairedInstall = false
    @State private var offerPairedInstall = false''')
old='''#if IPA_WATCH_DIRECT_SCAN
            if DirectInventory.hasPairing && LoopbackInstallCoordinator.hasChain {
                Toggle("local-paired-prefer", isOn: $preferPairedInstall)
                    .accessibilityIdentifier("ipa-watch-prefer-paired-install")
                    .disabled(inProgress)
            }
            if installTransport == .paired {
                Text("local-paired-requires-tunnel").font(.caption).foregroundStyle(.secondary)
            }
#endif'''
edit(p,old,'''#if IPA_WATCH_DIRECT_SCAN
            if installTransport == .paired {
                Text("local-paired-active-method").font(.caption).foregroundStyle(.secondary)
            }
#endif''')
edit(p,'''            DisclosureGroup("local-sign-advanced", isExpanded: $showAdvancedSigning) {
#if IPA_WATCH_WIDGET_SIGNING''','''            DisclosureGroup("local-sign-advanced", isExpanded: $showAdvancedSigning) {
#if IPA_WATCH_DIRECT_SCAN
                Toggle("local-paired-prefer", isOn: $preferPairedInstall)
                    .accessibilityIdentifier("ipa-watch-prefer-paired-install")
                    .disabled(inProgress || !DirectInventory.hasPairing)
                Text("local-paired-optional-guide").font(.caption).foregroundStyle(.secondary)
                if !DirectInventory.hasPairing {
                    Text("local-paired-pair-first").font(.caption).foregroundStyle(.secondary)
                }
#endif
#if IPA_WATCH_WIDGET_SIGNING''')
edit(p,'''            if let status { Text(status).accessibilityIdentifier("ipa-watch-local-sign-status") }
#if IPA_WATCH_WIDGET_SIGNING''','''            if let status { Text(status).accessibilityIdentifier("ipa-watch-local-sign-status") }
#if IPA_WATCH_DIRECT_SCAN && IPA_WATCH_ONDEVICE_INSTALL
            if offerPairedInstall && !preferPairedInstall {
                Text("local-paired-dns-guide").font(.caption).foregroundStyle(.secondary)
                Button("local-paired-open-settings") { showAdvancedSigning = true }
                    .accessibilityIdentifier("ipa-watch-paired-dns-help")
                    .disabled(inProgress)
            }
#endif
#if IPA_WATCH_WIDGET_SIGNING''')
edit(p,'''        let transport = installTransport
        missingAdditionalProfile = false''','''        let transport = installTransport
        offerPairedInstall = false
        missingAdditionalProfile = false''')
edit(p,'''                        status = LocalizedStringKey(LocalInstallDiagnostics.key(for: error))''','''                        let diagnostic = LocalInstallDiagnostics.key(for: error)
                        status = LocalizedStringKey(diagnostic)
                        offerPairedInstall = diagnostic == "local-install-diag-dns"''')
direct=root/"DirectInventory.swift"
edit(direct,'''        if hasHTTPS { return .https }
        if hasPairing { return .paired }
        return .unavailable''','''        if hasHTTPS { return .https }
        return .unavailable''')
test=Path("ios/Tests/InstallTransportTests.swift")
edit(test,'''        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: false, hasPairing: true, preferPaired: false), .paired)''','''        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: false, hasPairing: true, preferPaired: false), .unavailable)
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: false, hasPairing: true, preferPaired: true), .paired)''')
translations={
"local-paired-active-method":("Installation method: Paired (Beta). Change in Advanced signing settings.","طريقة التثبيت: الاقتران (بيتا). يمكنك تغييرها من الإعدادات المتقدمة."),
"local-paired-optional-guide":("Optional alternative to ordinary installation. Connect LocalDevVPN and turn this on only if you want to install through pairing.","بديل اختياري للتثبيت العادي. شغّل LocalDevVPN وفعّل الخيار فقط إذا أردت التثبيت بالاقتران."),
"local-paired-pair-first":("Pair this iPhone in Settings first.","اربط هذا الآيفون من الإعدادات أولاً."),
"local-paired-dns-guide":("The local HTTPS address could not be verified. Try another network or enable optional paired installation in Advanced settings after connecting LocalDevVPN.","تعذر التحقق من عنوان HTTPS المحلي. جرّب شبكة أخرى أو فعّل التثبيت الاختياري بالاقتران من الإعدادات المتقدمة بعد تشغيل LocalDevVPN."),
"local-paired-open-settings":("Open paired installation settings","فتح إعدادات التثبيت بالاقتران")
}
for i,lang in enumerate(("en","ar")):
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    for k,v in translations.items():
        assert k not in s
        s+='\n"'+k+'" = "'+v[i]+'";'
    q.write_text(s+"\n")
# Source guard: paired opt-in appears only inside the collapsed advanced section.
s=p.read_text()
advanced=s[s.index("    @ViewBuilder private var setupSections:"):s.index("    @ViewBuilder private var actionSection:")]
assert s.count('Toggle("local-paired-prefer"')==1 and 'Toggle("local-paired-prefer"' in advanced
assert 'showAdvancedSigning = false' in s and 'preferPairedInstall = false' in s
assert 'Button("local-paired-open-settings") { showAdvancedSigning = true }' in s

# Requested catalog changes, without deleting any saved user application.
watch=root/"WatchView.swift"
url="https://gitlab.com/ayman707-ux/vysetvdownloads/-/releases/permalink/latest/downloads/VyseTV-unsigned.ipa"
bundle="com.vyse.vyseTv"
icon="https://gitlab.com/ayman707-ux/vysetv/-/raw/main/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@3x.png"
edit(watch, '        ("rootshell", "", "https://apps.apple.com/us/app/rootshell-local-terminal-ssh/id6755794662"),\n','')
edit(watch,'        ("Mori", "com.mori.downloader", "https://github.com/coflyn/Mori"),','        ("Mori", "com.mori.downloader", "https://github.com/coflyn/Mori"),\n        ("VyseTV", "'+bundle+'", "'+url+'"),')
edit(watch,'"GestaltX", "iCTRL", "rootshell", "Minis"','"GestaltX", "iCTRL", "Minis"')
edit(watch,'"Nuvio", "Harbor", "VidGrab", "Mori"]','"Nuvio", "Harbor", "VidGrab", "Mori", "VyseTV"]')
edit(watch, '        "rootshell": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/71/e6/9a/71e69a81-eee5-a79e-d5e3-405d9d1a8fd7/AppIcon-0-0-1x_U007epad-0-1-0-0-sRGB-85-220.png/512x512bb.jpg",\n', '        "VyseTV": "'+icon+'",\n')
# Official latest direct iPhone IPA is not the publisher's tvOS-only JSON source.
# Resolve its existing package metadata before creating the record.
app=root/"IPAWatchApp.swift"
edit(app,'''        guard let entries = try? await sources.read(source),
              let entry = entries.first(where: { $0.catalogVariant == identity && $0.latest != nil }) else {''','''        if name == "VyseTV", bundleID == "'''+bundle+'''",
           source.absoluteString == "'''+url+'''" {
            guard let site = try? await websites.check(source, direct: true, refresh: true),
                  site.version != nil, site.asset != nil,
                  site.bundleID?.caseInsensitiveCompare(bundleID) == .orderedSame else { return false }
            if apps.contains(where: { $0.inMyApps && $0.bundleId?.caseInsensitiveCompare(bundleID) == .orderedSame }) {
                notice = "already-tracked"
                return true
            }
            guard let id = addWebsite(source.absoluteString, installed: installed, direct: true),
                  let index = apps.firstIndex(where: { $0.id == id }) else { return false }
            apps[index].name = name
            apps[index].bundleId = bundleID
            apps[index].sourceAddedBundleID = true
            save()
            await check(id)
            return true
        }
        guard let entries = try? await sources.read(source),
              let entry = entries.first(where: { $0.catalogVariant == identity && $0.latest != nil }) else {''')
# Preserve publisher-provided icon link instead of embedding another developer's asset.
import json
q=root/"PublisherShowcases.json"
cards=json.loads(q.read_text())
assert not any(c["name"]=="VyseTV" for c in cards)
cards.append({"name":"VyseTV","bundle":bundle,"source":url,"description":"A media player for iPhone and iPad.","features":["Browse and play your media","Connect your own playlists"],"screenshots":[]})
q.write_text(json.dumps(cards,ensure_ascii=False,indent=2)+"\n")

# Three approved Entertainment emulator suggestions from ryP0's current catalog.
ryp0="https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/repo.json"
emulators=[["Ymir-iOS","io.github.jmillz269.ymir","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/io.github.jmillz269.ymir-f0589928f315.png","v0.4.3","https://github.com/JMillz269/Ymir-iOS/releases/download/v0.4.3/ymir-ios-arm64-3fefa614.ipa"],["DolphiniOS (nightly)","me.oatmealDome.DolphiniOS","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/DolphiniOS-icon.png","5.0.0b6","https://github.com/Sami-Wali/ryP0-repository/releases/download/nightly/dolphinios.ipa"],["ARMSX2 (Stable)","com.armsx2.stable","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/ARMSX2-icon.png","iOSv2.6.1","https://github.com/Sami-Wali/ryP0-repository/releases/download/nightly-2/armsx2-stable-iOSv2.6.1-bc656ab8376e.ipa"]]
anchor='        ("VyseTV", "'+bundle+'", "'+url+'"),'
edit(watch,anchor,anchor+"\n"+"\n".join('        ("'+name+'", "'+bid+'", "'+ryp0+'"),' for name,bid,_,_,_ in emulators))
edit(watch,'"VidGrab", "Mori", "VyseTV"]','"VidGrab", "Mori", "VyseTV", '+", ".join(json.dumps(row[0]) for row in emulators)+']')
icon_anchor='        "VyseTV": "'+icon+'",'
edit(watch,icon_anchor,icon_anchor+"\n"+"\n".join('        "'+name+'": "'+img+'",' for name,_,img,_,_ in emulators))
# Minimal catalog fixture tests matching bundle/name for each distinct variant.
test=Path("ios/Tests/SourceCatalogTests.swift")
test_rows=[{"name":name,"bundleIdentifier":bid,"versions":[{"version":version,"downloadURL":asset}]} for name,bid,_,version,asset in emulators]
fixture=json.dumps({"name":"ryP0 test selection","apps":test_rows},ensure_ascii=False)
method='''    func testSelectedRYPOEmulatorsKeepDistinctCatalogIdentities() throws {
        let url = try XCTUnwrap(URL(string: "'''+ryp0+'''"))
        let data = Data(#"'''+fixture+'''"#.utf8)
        let entries = try sourceApps(data, url: url)
        XCTAssertEqual(entries.count, 3)
        let expected: [String] = ['''+", ".join('sourceVariant("'+bid+'", "'+name+'")' for name,bid,_,_,_ in emulators)+''']
        XCTAssertEqual(Set(entries.compactMap(\\.catalogVariant)), Set(expected))
    }

'''
edit(test,"final class SourceCatalogTests: XCTestCase {\n","final class SourceCatalogTests: XCTestCase {\n"+method)

# Amer selected four additional Social Media apps. Use exact ryP0 variants
# for Apollo, Unbound, and X; YTKACE retains its original GitHub variant controls.
social=[["Apollo for Reddit","com.christianselig.Apollo","https://raw.githubusercontent.com/Balackburn/Apollo/main/public/images/image_0.webp","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/repo.json"],["NeoFreeBird-sideloaded-X","com.atebits.Tweetie2","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/com.atebits.Tweetie2-37f8561448d6.png","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/repo.json"],["Unbound","com.hammerandchisel.discord","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/com.hammerandchisel.discord-6017971493d9.png","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/repo.json"],["ytkace","com.google.ios.youtube","https://raw.githubusercontent.com/Sami-Wali/ryP0-repository/main/icons/com.google.ios.youtube-5b4570509eae.png","https://github.com/itzzace/ytkace"]]
anchor='        ("RyukGram (Duplicate)", "com.ryuk.ryukgram", "https://source.ryuksign.com/")'
edit(watch,anchor,anchor+",\n"+",\n".join('        ("'+name+'", "'+bid+'", "'+source+'")' for name,bid,_,source in social))
edit(watch,'"RyukGram", "RyukGram (Duplicate)"]','"RyukGram", "RyukGram (Duplicate)", '+", ".join(json.dumps(row[0]) for row in social)+']')
icon_anchor='        "RyukGram (Duplicate)": "https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/30/e5/f2/30e5f206-5a5b-c586-5d94-619f69c53448/Placeholder.ill/400x400bb-75.png"'
# The original URL's literal spelling is sourced from the existing icon map.
s=watch.read_text()
line=next(x for x in s.splitlines() if x.startswith('        "RyukGram (Duplicate)":'))
assert not line.endswith(',')
edit(watch,line,line+",\n"+",\n".join('        "'+name+'": "'+img+'"' for name,_,img,_ in social))
# Verify the curated groups contain ten entries, without changing tracked storage.
import re
s=watch.read_text()
for key in ("suggested-tools","suggested-signing","suggested-social","suggested-entertainment"):
    m=re.search(r'\("'+key+r'", \[(.*?)\]\)',s)
    assert m and len(re.findall(r'"[^"]+"',m.group(1)))==10,key

# Amer approved filling Car with useful official App Store apps from the video.
car=[["Pelican","https://apps.apple.com/kw/app/pelican-automotive-assistant/id1663683832","Vehicle dashboard and maintenance tools.","Dashboard widgets and vehicle information"],["MyRadar","https://apps.apple.com/kw/app/myradar-weather-radar-forecast/id322439990","Weather maps and forecast information.","Weather radar and route awareness"],["Brave","https://apps.apple.com/kw/app/brave-browser-private-web/id1052879175","A web browser with a playlist for audio in CarPlay.","Listen to saved audio while driving"],["Pocket Casts","https://apps.apple.com/kw/app/pocket-casts-podcast-player/id414834813","A podcast player with CarPlay support.","Play podcasts and manage a listening queue"],["Waze","https://apps.apple.com/kw/app/waze-navigation-live-traffic/id323229106","Navigation with live traffic updates and CarPlay support.","Turn-by-turn directions and traffic conditions"]]
anchor='        ("CarCanvas", "com.carcanvas.wq", "https://linkpass888.github.io/Sideload/source.json"),'
edit(watch,anchor,anchor+"\n"+"\n".join('        ("'+name+'", "", "'+link+'"),' for name,link,_,_ in car))
edit(watch,'"Carlizu", "CastCar", "CarScreen", "APTV", "CarCanvas"]','"Carlizu", "CastCar", "CarScreen", "APTV", "CarCanvas", '+", ".join(json.dumps(row[0]) for row in car)+']')
cards=json.loads(q.read_text())
for name,link,desc,feature in car:
    assert not any(c["name"]==name for c in cards)
    cards.append({"name":name,"bundle":"","source":link,"description":desc,"features":[feature],"screenshots":[]})
q.write_text(json.dumps(cards,ensure_ascii=False,indent=2)+"\n")
s=watch.read_text()
for key in ("suggested-tools","suggested-signing","suggested-social","suggested-entertainment","suggested-car"):
    m=re.search(r'\("'+key+r'", \[(.*?)\]\)',s)
    assert m,key
    names=re.findall(r'"([^"]+)"',m.group(1))
    assert len(names)==10 and len(set(names))==10,key
m=re.search(r'private let addFeaturedNames = \[(.*?)\]',s)
assert m and len(set(re.findall(r'"([^"]+)"',m.group(1))))==10
