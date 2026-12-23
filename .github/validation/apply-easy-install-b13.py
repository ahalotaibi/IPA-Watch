from pathlib import Path
import sys
root = Path("ios/Sources")
overlay = Path(sys.argv[1])
def edit(p, old, new):
    s = p.read_text()
    assert s.count(old) == 1, (p, old[:90], s.count(old))
    p.write_text(s.replace(old, new, 1))
direct = root / "DirectInventory.swift"
direct.write_text(direct.read_text() + "\n" + (overlay/"PairedInstall.swift").read_text())
p = root/"LocalSigning.swift"
edit(p, '    @State private var hasPermission = false', '''    @State private var hasPermission = false
    @State private var showAdvancedSigning = false
    @State private var missingAdditionalProfile = false
    @State private var preferPairedInstall = false
    @State private var needsInstallSetup = false''')
edit(p, '''                if source == nil {
                    Button(LocalizedStringKey(savedName == nil ? "local-sign-save-identity" : "local-sign-replace-identity")) {''','''                if !useSaved || savedName == nil {
                    Button(LocalizedStringKey(savedName == nil ? "local-sign-save-identity" : "local-sign-replace-identity")) {''')
# Hide optional profile/TLS administration by default; retain recovery controls.
a = p.read_text()
start=a.index('    @ViewBuilder private var setupSections:')
end=a.index('    @ViewBuilder private var actionSection:', start)
a=a[:start]+'''    private var installTransport: InstallTransport {
#if IPA_WATCH_DIRECT_SCAN && IPA_WATCH_ONDEVICE_INSTALL
        return .resolve(hasHTTPS: LoopbackInstallCoordinator.hasChain,
                        hasPairing: DirectInventory.hasPairing, preferPaired: preferPairedInstall)
#elseif IPA_WATCH_ONDEVICE_INSTALL
        return .resolve(hasHTTPS: LoopbackInstallCoordinator.hasChain, hasPairing: false, preferPaired: false)
#else
        return .unavailable
#endif
    }

    @ViewBuilder private var setupSections: some View {
#if IPA_WATCH_ONDEVICE_INSTALL
        Section {
            DisclosureGroup("local-sign-advanced", isExpanded: $showAdvancedSigning) {
#if IPA_WATCH_WIDGET_SIGNING
                Button("Add provisioning profiles") { pickingInput = .widgetProfiles }
                if (try? WidgetProfileStore.paths().isEmpty) == false {
                    Button("Remove saved profiles", role: .destructive) { confirmClearWidgets = true }
                }
                Text("App & extension profiles").font(.caption).foregroundStyle(.secondary)
#endif
                LocalInstallEnrollmentControls(pickChain: { tlsChainSelection = nil; pickingInput = .tlsChain }, importStatus: tlsChainSelection)
            }
            .accessibilityIdentifier("ipa-watch-signing-advanced")
        }
        .listRowBackground(rowBackdrop)
        .disabled(inProgress)
#endif
    }

'''+a[end:]
p.write_text(a)
edit(p, '''            Button {
                guard LoopbackInstallCoordinator.hasChain else {
                    status = "local-install-setup-needed"
                    return
                }
                start()
            } label: {''','''#if IPA_WATCH_DIRECT_SCAN
            if DirectInventory.hasPairing && LoopbackInstallCoordinator.hasChain {
                Toggle("local-paired-prefer", isOn: $preferPairedInstall)
                    .accessibilityIdentifier("ipa-watch-prefer-paired-install")
                    .disabled(inProgress)
            }
            if installTransport == .paired {
                Text("local-paired-requires-tunnel").font(.caption).foregroundStyle(.secondary)
            }
#endif
            Button {
                guard installTransport != .unavailable else {
                    needsInstallSetup = true
                    status = "local-paired-needs-setup"
                    return
                }
                needsInstallSetup = false
                start()
            } label: {''')
edit(p, '''            if let phase { ProgressView(phase) }
            if let status { Text(status).accessibilityIdentifier("ipa-watch-local-sign-status") }''','''            if let phase { ProgressView(phase) }
            if let status { Text(status).accessibilityIdentifier("ipa-watch-local-sign-status") }
#if IPA_WATCH_WIDGET_SIGNING
            if missingAdditionalProfile {
                Button("local-sign-add-needed-profile") { pickingInput = .widgetProfiles }
                    .accessibilityIdentifier("ipa-watch-add-needed-profile")
                    .disabled(inProgress)
            }
            if let widgetMessage { Text(verbatim: widgetMessage).font(.footnote) }
#endif
#if IPA_WATCH_ONDEVICE_INSTALL
            if needsInstallSetup {
                Button("local-sign-advanced") { showAdvancedSigning = true }
            }
#endif''')
edit(p, '''            do { widgetMessage = "Saved extension profiles: " + String(try WidgetProfileStore.add(urls)) }
            catch { widgetMessage = "These profiles could not be saved. Choose valid Apple provisioning profiles." }''','''            do {
                widgetMessage = "Saved profiles: " + String(try WidgetProfileStore.add(urls))
                missingAdditionalProfile = false
                status = "local-sign-profile-added"
            }
            catch { widgetMessage = "These profiles could not be saved. Choose valid Apple provisioning profiles." }''')
# Capture route once, before signing. No retry with a different transport once submitted.
edit(p, '''        let trimmedBundleID = replacementBundleID.trimmingCharacters(in: .whitespacesAndNewlines)''','''        let transport = installTransport
        missingAdditionalProfile = false
        let trimmedBundleID = replacementBundleID.trimmingCharacters(in: .whitespacesAndNewlines)''')
edit(p, '''                    phase = "local-sign-preparing-install"
                    do {
                        let launch = try await LoopbackInstallCoordinator.shared.start(signedIPA: signed, expectedBundleID: overrideID ?? chosen?.bundleID)''','''                    phase = "local-sign-preparing-install"
#if IPA_WATCH_DIRECT_SCAN
                    if transport == .paired {
                        phase = "local-paired-installing"
                        defer { try? FileManager.default.removeItem(at: signed.deletingLastPathComponent()) }
                        do {
                            try await DirectInventory.installSignedPackage(signed, expectedBundleID: overrideID ?? chosen?.bundleID)
                            status = "local-paired-verified"
                        } catch let err as PairedInstallFailure {
                            status = LocalizedStringKey(err.rawValue)
                        } catch {
                            status = "local-paired-unavailable"
                        }
                        return
                    }
#endif
                    do {
                        let launch = try await LoopbackInstallCoordinator.shared.start(signedIPA: signed, expectedBundleID: overrideID ?? chosen?.bundleID)''')
edit(p, '''                    case .primaryProfileMismatch(let id, let reason, let scope, let savedCount):
                        switch reason {''','''                    case .primaryProfileMismatch(let id, let reason, let scope, let savedCount):
                        missingAdditionalProfile = true
                        switch reason {''')
edit(p, '''                    case .missingWidgetProfile(let id):
                        status = LocalizedStringKey("Missing compatible provisioning profile for extension " + id + ". Add it under Signing & Installation → App & extension profiles.")''','''                    case .missingWidgetProfile(let id):
                        missingAdditionalProfile = true
                        status = LocalizedStringKey("Missing compatible provisioning profile for extension " + id + ".")
''')
# Normal signing uses the same verified selector already used for widget/replacement signing.
widget = root / "WidgetSigningOperation.swift"
edit(widget, '''    static func explicitBundleID(for profile: URL) throws -> String? {''','''    static func automaticPrimary(bundleID: String, preferred: URL, additional: [URL],
                                 identity: URL, password: String) throws -> URL {
        guard let certificate = Zsign.localP12Certificate(identity.path, password: password) else {
            throw WidgetSigningError.invalidIdentity
        }
        let main = try loadProfile(preferred)
        let saved = try additional.map(loadProfile)
        let now = Date()
        do {
            guard let profile = try WidgetSigningPlan.ordinarySignerInput(bundleID: bundleID, preferred: main,
                saved: saved, certificate: certificate, now: now) else {
                throw WidgetSigningError.primaryProfileMismatch(bundleID, main.whyIncompatible(bundleID, cert: certificate, now: now) ?? .bundleIdentifier,
                                                               main.diagnosticScope, saved.count)
            }
            return URL(fileURLWithPath: profile.path)
        } catch WidgetSigningPlan.Failure.ambiguousProfile { throw WidgetSigningError.ambiguousProfile }
    }

    static func explicitBundleID(for profile: URL) throws -> String? {''')
edit(p, '''        if !didSignWidgets {
        // Only normal identity-based signing''','''        if !didSignWidgets {
#if IPA_WATCH_WIDGET_SIGNING
        let effectiveProfile = try WidgetSigningOperation.automaticPrimary(bundleID: bundle, preferred: profile,
            additional: WidgetProfileStore.paths(), identity: certificate, password: password)
#else
        let effectiveProfile = profile
#endif
        // Only normal identity-based signing''')
edit(p, 'Zsign.sign(appPath: app.path, provisionPath: profile.path,','Zsign.sign(appPath: app.path, provisionPath: effectiveProfile.path,')
edit(p, 'let originalData = try? Data(contentsOf: profile),','let originalData = try? Data(contentsOf: effectiveProfile),')
edit(p, '''              embeddedData == originalData,
              fm.fileExists(atPath: app.appendingPathComponent("_CodeSignature/CodeResources").path)''','''              embeddedData == originalData,
              let signedInfoData = try? Data(contentsOf: info),
              let signedInfo = (try? PropertyListSerialization.propertyList(from: signedInfoData, options: [], format: nil)) as? [String: Any],
              signedInfo["CFBundleIdentifier"] as? String == bundle,
              fm.fileExists(atPath: app.appendingPathComponent("_CodeSignature/CodeResources").path)''')

plan = root / "WidgetSigningPlan.swift"
edit(plan, '''    struct Selection {''','''    // Only selects input for the existing ordinary root-only signer. This is
    // not an entitlement/installation authorization decision. The profile
    // must be Apple-verified and bound to the selected certificate; iOS still
    // validates eligibility. Widget and explicit retarget plans remain strict.
    static func ordinarySignerInput(bundleID: String, preferred: Profile, saved: [Profile],
                                    certificate: Data, now: Date) throws -> Profile? {
        if let matching = try selectPrimary(bundleID: bundleID, preferred: preferred, saved: saved,
                                            certificate: certificate, now: now) { return matching }
        if preferred.whyIncompatible(bundleID, cert: certificate, now: now) == .bundleIdentifier { return preferred }
        return nil
    }

    struct Selection {''')
test = Path("ios/Tests/WidgetSigningPlanTests.swift")
edit(test, '''    func testUnauthorizedGroupAndUnrecognizedLayoutAreDenied() throws {''','''    func testOrdinarySignerPreservesLegacyInputWithoutRetargetingOrWeakeningStrictPlan() throws {
        let original = try profile("org.ipawatch.unrelated")
        let exact = try profile(app.bundleID)
        let expired = try profile("org.ipawatch.unrelated", expire: true)
        let wrongCertificate = try profile("org.ipawatch.unrelated", cert: Data([0]))
        XCTAssertNil(try WidgetSigningPlan.selectPrimary(bundleID: app.bundleID, preferred: original, saved: [], certificate: cert, now: date))
        XCTAssertEqual(try WidgetSigningPlan.ordinarySignerInput(bundleID: app.bundleID, preferred: original, saved: [], certificate: cert, now: date)?.path, original.path)
        XCTAssertEqual(try WidgetSigningPlan.ordinarySignerInput(bundleID: app.bundleID, preferred: original, saved: [exact], certificate: cert, now: date)?.path, exact.path)
        XCTAssertNil(try WidgetSigningPlan.ordinarySignerInput(bundleID: app.bundleID, preferred: expired, saved: [], certificate: cert, now: date))
        XCTAssertNil(try WidgetSigningPlan.ordinarySignerInput(bundleID: app.bundleID, preferred: wrongCertificate, saved: [], certificate: cert, now: date))
    }

    func testUnauthorizedGroupAndUnrecognizedLayoutAreDenied() throws {''')

translations = {
"local-sign-advanced": ("Advanced signing settings", "إعدادات التوقيع المتقدمة"),
"local-sign-add-needed-profile": ("Add required profile", "إضافة البروفايل المطلوب"),
"local-sign-profile-added": ("Profile saved. Tap Sign & Install again.", "تم حفظ البروفايل. اضغط توقيع وتثبيت مرة أخرى."),
"local-paired-prefer": ("Try paired installation (Beta)", "جرّب التثبيت بالاقتران (بيتا)"),
"local-paired-requires-tunnel": ("Uses your paired iPhone and local tunnel; no HTTPS setup required for this route.", "يستخدم اقتران الآيفون والنفق المحلي دون إعداد HTTPS لهذا المسار."),
"local-paired-needs-setup": ("Pair this iPhone in Settings and connect the local tunnel first, or configure local installation in Advanced.", "اربط الآيفون من الإعدادات وشغّل النفق المحلي، أو اضبط التثبيت المحلي من الإعدادات المتقدمة."),
"local-paired-unavailable": ("Paired installation could not connect. Check the local tunnel. No install was submitted.", "تعذر الاتصال بالاقتران. تحقق من النفق المحلي. لم يُرسل طلب تثبيت."),
"local-paired-staging-failed": ("Could not transfer the signed IPA. No install was submitted.", "تعذر نقل ملف IPA الموقع. لم يُرسل طلب تثبيت."),
"local-paired-submitted-unverified": ("Install request sent, but the result could not be verified. Check the Home Screen before retrying.", "تم إرسال طلب التثبيت لكن لم يتم التحقق من النتيجة. تحقق من الشاشة الرئيسية قبل المحاولة مرة أخرى."),
"local-paired-self-update": ("Use the HTTPS installation method to update IPA Watch itself.", "استخدم طريقة تثبيت HTTPS لتحديث IPA Watch نفسه."),
"local-paired-installing": ("Installing through paired iPhone…", "جارٍ التثبيت عبر اقتران الآيفون…"),
"local-paired-verified": ("Installation verified on this iPhone.", "تم التحقق من التثبيت على هذا الآيفون.")
}
for idx,lang in enumerate(["en","ar"]):
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    for k,v in translations.items():
        assert k not in s
        s+='\n"'+k+'" = "'+v[idx]+'";'
    q.write_text(s+"\n")
Path("ios/Tests/InstallTransportTests.swift").write_text('''#if IPA_WATCH_ONDEVICE_INSTALL
import XCTest
@testable import IPAWatch
final class InstallTransportTests: XCTestCase {
    func testPreserveExistingHTTPSAndRequireExplicitPairingPreference() {
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: true, hasPairing: true, preferPaired: false), .https)
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: true, hasPairing: true, preferPaired: true), .paired)
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: false, hasPairing: true, preferPaired: false), .paired)
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: true, hasPairing: false, preferPaired: true), .https)
        XCTAssertEqual(InstallTransport.resolve(hasHTTPS: false, hasPairing: false, preferPaired: true), .unavailable)
    }
}
#endif
''')
