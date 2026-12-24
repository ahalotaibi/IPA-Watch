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
