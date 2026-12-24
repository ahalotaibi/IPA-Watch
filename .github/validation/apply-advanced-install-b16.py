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
