from pathlib import Path

def edit(path, old, new):
    p=Path(path)
    s=p.read_text()
    assert s.count(old)==1,(path,old[:100],s.count(old))
    p.write_text(s.replace(old,new,1))

plan="ios/Sources/WidgetSigningPlan.swift"
op="ios/Sources/WidgetSigningOperation.swift"
ui="ios/Sources/LocalSigning.swift"

# Retarget identity only, then apply the existing strict profile/entitlement plan.
edit(plan,'    static func match(root: Target, widgets: [Target], primary: Profile, extra: [Profile], certificate: Data, now: Date = Date()) throws -> [Selection] {\n        guard !widgets.isEmpty, widgets.count < maxTargets,',r'''    static func retarget(_ target: Target, originalRoot: String, replacementRoot: String) throws -> Target {
        guard validBundleIdentifier(originalRoot), validBundleIdentifier(replacementRoot),
              validBundleIdentifier(target.bundleID) else { throw Failure.unsupportedLayout }
        let next: String
        if target.path == "/" {
            guard target.bundleID == originalRoot else { throw Failure.unsupportedLayout }
            next = replacementRoot
        } else {
            guard target.bundleID.hasPrefix(originalRoot + ".") else { throw Failure.unsupportedLayout }
            next = replacementRoot + String(target.bundleID.dropFirst(originalRoot.count))
        }
        guard validBundleIdentifier(next) else { throw Failure.unsupportedLayout }
        var entitlements = target.originalEntitlements
        if let value = entitlements["application-identifier"] {
            guard let oldID = value as? String else { throw Failure.unauthorizedEntitlement }
            let parts = oldID.split(separator: ".", maxSplits: 1)
            guard parts.count == 2, validIdentityPrefix(String(parts[0])),
                  parts[1] == Substring(target.bundleID) else { throw Failure.unauthorizedEntitlement }
            let newID = String(parts[0]) + "." + next
            entitlements["application-identifier"] = newID
            if let groups = entitlements["keychain-access-groups"] as? [String] {
                entitlements["keychain-access-groups"] = groups.map { $0 == oldID ? newID : $0 }
            }
        }
        // Other entitlements, including app groups, remain intact and must be
        // granted by the chosen Apple profile. Nothing is silently stripped.
        return Target(path: target.path, bundleID: next, originalEntitlements: entitlements)
    }

    static func match(root: Target, widgets: [Target], primary: Profile, extra: [Profile], certificate: Data, now: Date = Date(), allowRootOnly: Bool = false) throws -> [Selection] {
        guard (allowRootOnly || !widgets.isEmpty), widgets.count < maxTargets,''')

edit(op,'    private static func readTarget(_ root: URL, path: String) throws -> (WidgetSigningPlan.Target, URL) {',r'''    static func explicitBundleID(for profile: URL) throws -> String? {
        let scope = try loadProfile(profile).diagnosticScope
        return WidgetSigningPlan.validBundleIdentifier(scope) ? scope : nil
    }

    private static func readTarget(_ root: URL, path: String) throws -> (WidgetSigningPlan.Target, URL) {''')
edit(op,'''                     primary: URL, additional: [URL], workspace: URL) throws {
        let base = try readTarget(app, path: "/")
        let widgets = try widgetPaths.sorted().map { try readTarget(app, path: $0) }''',r'''                     primary: URL, additional: [URL], workspace: URL, replacementBundleID: String? = nil) throws {
        let originalBase = try readTarget(app, path: "/")
        let originalWidgets = try widgetPaths.sorted().map { try readTarget(app, path: $0) }
        let base: (WidgetSigningPlan.Target, URL)
        let widgets: [(WidgetSigningPlan.Target, URL)]
        if let replacementBundleID {
            base = (try WidgetSigningPlan.retarget(originalBase.0, originalRoot: originalBase.0.bundleID, replacementRoot: replacementBundleID), originalBase.1)
            widgets = try originalWidgets.map {
                (try WidgetSigningPlan.retarget($0.0, originalRoot: originalBase.0.bundleID, replacementRoot: replacementBundleID), $0.1)
            }
        } else {
            base = originalBase
            widgets = originalWidgets
        }''')
edit(op,'extra: more, certificate: cert, now: now)\n        } catch WidgetSigningPlan.Failure.ambiguousProfile', 'extra: more, certificate: cert, now: now, allowRootOnly: replacementBundleID != nil)\n        } catch WidgetSigningPlan.Failure.ambiguousProfile')
edit(op,'        let plistPaths = try plan.enumerated().map { index, row in',r'''        // Only modify the private staging copy after every target has passed
        // Apple profile, identity, and entitlement preflight.
        if replacementBundleID != nil {
            let originals = [originalBase.0] + originalWidgets.map { $0.0 }
            guard originals.count == plan.count else { throw WidgetSigningError.layout }
            for (index, row) in plan.enumerated() {
                let original = originals[index]
                guard original.path == row.target.path else { throw WidgetSigningError.layout }
                let folder = row.target.path == "/" ? app : app.appendingPathComponent(row.target.path, isDirectory: true)
                let infoURL = folder.appendingPathComponent("Info.plist")
                var info = try plist(boundedData(infoURL, limit: 524_288))
                guard info["CFBundleIdentifier"] as? String == original.bundleID else { throw WidgetSigningError.layout }
                info["CFBundleIdentifier"] = row.target.bundleID
                let output = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
                try output.write(to: infoURL, options: [.atomic, .completeFileProtection])
            }
        }
        let plistPaths = try plan.enumerated().map { index, row in''')
edit(op,'            guard actual == expected, NSDictionary(dictionary: row.entitlements).isEqual(to: signed),', '''            let finalInfo = try plist(boundedData(folder.appendingPathComponent("Info.plist"), limit: 524_288))
            guard finalInfo["CFBundleIdentifier"] as? String == row.target.bundleID,
                  actual == expected, NSDictionary(dictionary: row.entitlements).isEqual(to: signed),''')

# The vendor's strict explicit-target path previously required an extension.
# Allow a single root ONLY with the same exact profile and strict signing checks.
# Existing regular signing is not modified.
edit("ios/Vendor/Zsign/src/bundle.cpp", "assets.size() < 2 || assets.size() > 12", "assets.empty() || assets.size() > 12")
edit("ios/Vendor/Zsign/swift/zsign.mm", "if (n < 2 || n > 12 || profiles.count != n || entitlements.count != n) return false;", "if (n < 1 || n > 12 || profiles.count != n || entitlements.count != n) return false;")

edit(ui,'    case verification = "local-sign-output-verification-failed"','    case verification = "local-sign-output-verification-failed"\n    case invalidBundleID = "local-sign-invalid-bundle-id"')
edit(ui,'    let expectedBundleID: String?\n\n    private static let queue', '    let expectedBundleID: String?\n    var replacementBundleID: String? = nil\n\n    private static let queue')
edit(ui,'''#if IPA_WATCH_WIDGET_SIGNING
        if !widgetPaths.isEmpty {
            try WidgetSigningOperation.sign(app: app, widgetPaths: Array(widgetPaths), identity: certificate,
                                            password: password, primary: profile,
                                            additional: WidgetProfileStore.paths(), workspace: working)
        }
        let didSignWidgets = !widgetPaths.isEmpty
#else
        let didSignWidgets = false
#endif''','''#if IPA_WATCH_WIDGET_SIGNING
        if let requested = replacementBundleID, !WidgetSigningPlan.validBundleIdentifier(requested) {
            throw LocalSigningFailure.invalidBundleID
        }
        let changedID: String? = replacementBundleID.flatMap { $0 == bundle ? nil : $0 }
        let didSignWidgets = !widgetPaths.isEmpty || changedID != nil
        if didSignWidgets {
            try WidgetSigningOperation.sign(app: app, widgetPaths: Array(widgetPaths), identity: certificate,
                                            password: password, primary: profile,
                                            additional: WidgetProfileStore.paths(), workspace: working,
                                            replacementBundleID: changedID)
        }
#else
        if replacementBundleID != nil { throw LocalSigningFailure.invalidBundleID }
        let didSignWidgets = false
#endif''')
edit(ui,'    @State private var hasPermission = false','''    @State private var hasPermission = false
    @State private var replacementBundleID = ""
    @State private var bundleMessage: LocalizedStringKey?''')
edit(ui,'''            .padding(.vertical, 6)
        }
        .listRowBackground(rowBackdrop)
    }

    @ViewBuilder private var identitySection''','''            .padding(.vertical, 6)
#if IPA_WATCH_WIDGET_SIGNING
            if hasPackage {
                TextField("local-sign-edit-bundle-id", text: $replacementBundleID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .accessibilityIdentifier("ipa-watch-local-sign-bundle-id")
                    .disabled(inProgress)
                Button("local-sign-use-profile-id", action: fillProfileBundleID)
                    .accessibilityIdentifier("ipa-watch-local-sign-profile-bundle-id")
                    .disabled(!hasSigningIdentity || inProgress)
                if !replacementBundleID.isEmpty {
                    Button("local-sign-keep-original-id") { replacementBundleID = ""; bundleMessage = nil }
                        .disabled(inProgress)
                    Text("local-sign-bundle-id-help").font(.caption).foregroundStyle(.secondary)
                }
                if let bundleMessage { Text(bundleMessage).font(.caption).foregroundStyle(.secondary) }
            }
#endif
        }
        .listRowBackground(rowBackdrop)
    }

#if IPA_WATCH_WIDGET_SIGNING
    // Read only the Apple-verified profile's explicit App ID. The actual
    // signing operation independently validates certificate and permissions.
    private func fillProfileBundleID() {
        bundleMessage = nil
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPAWatchProfilePreview-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let url: URL
            if useSaved && savedName != nil {
                guard let identity = try keychain.load() else { throw LocalSigningFailure.identity }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                        attributes: [.protectionKey: FileProtectionType.complete,
                                                                     .posixPermissions: 0o700])
                url = directory.appendingPathComponent("Profile.mobileprovision")
                try identity.profile.write(to: url, options: [.atomic, .completeFileProtection])
            } else if let selected = inputs[.profile] {
                url = selected
            } else { throw LocalSigningFailure.identity }
            guard let exact = try WidgetSigningOperation.explicitBundleID(for: url) else {
                bundleMessage = "local-sign-profile-id-wildcard"
                return
            }
            replacementBundleID = exact
        } catch {
            bundleMessage = "local-sign-profile-id-invalid"
        }
    }
#endif

    @ViewBuilder private var identitySection''')
edit(ui,'''            inputs[kind] = target
            chosenNames[kind] = selected.lastPathComponent''','''            inputs[kind] = target
            if kind == .ipa { replacementBundleID = ""; bundleMessage = nil }
            chosenNames[kind] = selected.lastPathComponent''')
edit(ui,'''        let localIPA = inputs[.ipa]
        let chosen = source''','''        let localIPA = inputs[.ipa]
        let chosen = source
        let trimmedBundleID = replacementBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let overrideID: String? = trimmedBundleID.isEmpty ? nil : trimmedBundleID
#if IPA_WATCH_WIDGET_SIGNING
        if let overrideID, !WidgetSigningPlan.validBundleIdentifier(overrideID) {
            status = "local-sign-invalid-bundle-id"
            return
        }
#endif''')
edit(ui,'''password: secret, expectedBundleID: chosen?.bundleID)
                let signed = try await operation.run()''','''password: secret, expectedBundleID: chosen?.bundleID,
                                                     replacementBundleID: overrideID)
                let signed = try await operation.run()''')
edit(ui,'''LoopbackInstallCoordinator.shared.start(signedIPA: signed, expectedBundleID: chosen?.bundleID)''','''LoopbackInstallCoordinator.shared.start(signedIPA: signed, expectedBundleID: overrideID ?? chosen?.bundleID)''')

# Regression tests: root only/new ID plus separately authorized extension,
# mismatched profile and IDs denied, original app groups never broadened.
test="ios/Tests/WidgetSigningPlanTests.swift"
edit(test,'    func testUnauthorizedGroupAndUnrecognizedLayoutAreDenied() throws {',r'''    func testAuthorizedBundleIDRetargetingPreservesEntitlementChecks() throws {
        let oldID = "org.ipawatch.fixture"
        let newID = "org.ipawatch.sandbox"
        let original = WidgetSigningPlan.Target(path: "/", bundleID: oldID,
            originalEntitlements: ["application-identifier": team + "." + oldID,
                                   "com.apple.security.application-groups": ["group.fixture.shared"]])
        let root = try WidgetSigningPlan.retarget(original, originalRoot: oldID, replacementRoot: newID)
        XCTAssertEqual(root.bundleID, newID)
        let correct = try profile(newID, ["group.fixture.shared", "group.extra"])
        let result = try WidgetSigningPlan.match(root: root, widgets: [], primary: correct, extra: [],
                                                 certificate: cert, now: date, allowRootOnly: true)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.entitlements["application-identifier"] as? String, team + "." + newID)
        XCTAssertEqual(result.first?.entitlements["com.apple.security.application-groups"] as? [String], ["group.fixture.shared"])
        XCTAssertThrowsError(try WidgetSigningPlan.match(root: root, widgets: [], primary: profile(oldID, ["group.fixture.shared"]),
                                                        extra: [], certificate: cert, now: date, allowRootOnly: true))
        XCTAssertThrowsError(try WidgetSigningPlan.match(root: root, widgets: [], primary: profile(newID, ["group.other"]),
                                                        extra: [], certificate: cert, now: date, allowRootOnly: true))
        XCTAssertThrowsError(try WidgetSigningPlan.match(root: root, widgets: [], primary: correct,
                                                        extra: [], certificate: cert, now: date))
        let renamedWidget = try WidgetSigningPlan.retarget(widget, originalRoot: oldID, replacementRoot: newID)
        XCTAssertEqual(renamedWidget.bundleID, newID + ".widgets")
        XCTAssertThrowsError(try WidgetSigningPlan.match(root: root, widgets: [renamedWidget], primary: correct,
                                                        extra: [], certificate: cert, now: date, allowRootOnly: true))
        XCTAssertEqual(try WidgetSigningPlan.match(root: root, widgets: [renamedWidget], primary: correct,
                      extra: [profile(renamedWidget.bundleID, ["group.fixture.shared"])],
                      certificate: cert, now: date, allowRootOnly: true).count, 2)
        XCTAssertThrowsError(try WidgetSigningPlan.retarget(original, originalRoot: oldID, replacementRoot: "*"))
        let malformed = WidgetSigningPlan.Target(path: "/", bundleID: oldID,
            originalEntitlements: ["application-identifier": team + ".org.unrelated.app"])
        XCTAssertThrowsError(try WidgetSigningPlan.retarget(malformed, originalRoot: oldID, replacementRoot: newID))
    }

    func testUnauthorizedGroupAndUnrecognizedLayoutAreDenied() throws {''')
labels = {
 "local-sign-invalid-bundle-id": ("Enter a valid Bundle ID permitted by your profile.", "أدخل معرّف تطبيق صالحًا يسمح به البروفايل."),
 "local-sign-edit-bundle-id": ("New Bundle ID (optional)", "معرّف تطبيق جديد (اختياري)"),
 "local-sign-use-profile-id": ("Use profile Bundle ID", "استخدم معرّف البروفايل"),
 "local-sign-keep-original-id": ("Keep original Bundle ID", "احتفظ بالمعرّف الأصلي"),
 "local-sign-bundle-id-help": ("A changed Bundle ID installs as a separate app. Existing app data may not carry over. All required profiles and permissions still apply.", "قد يُثبّت المعرّف المختلف التطبيق كنسخة منفصلة دون بياناته السابقة. يجب تطابق جميع البروفايلات والصلاحيات."),
 "local-sign-profile-id-wildcard": ("This profile has no single explicit Bundle ID. Enter an authorized Bundle ID.", "لا يحتوي البروفايل على معرّف محدد واحد. أدخل معرّفًا مسموحًا."),
 "local-sign-profile-id-invalid": ("Could not verify the profile's Bundle ID.", "تعذر التحقق من معرّف البروفايل.")
}
for index,lang in enumerate(("en","ar")):
    p=Path(f"ios/Sources/{lang}.lproj/Localizable.strings")
    s=p.read_text()
    for key,values in labels.items():
        assert f'"{key}"' not in s
        s+=f'\n"{key}" = "{values[index]}";'
    p.write_text(s+"\n")
print("Authorized bundle ID edit integrated; all preflight and post-sign checks retained.")
