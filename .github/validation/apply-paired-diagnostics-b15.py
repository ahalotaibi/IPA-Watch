from pathlib import Path

def edit(p, old, new):
    s = p.read_text()
    assert s.count(old) == 1, (str(p), old[:100], s.count(old))
    p.write_text(s.replace(old, new, 1))

root = Path("ios/Sources")
p = root / "DirectInventory.swift"
edit(p, '''        defer { installation_proxy_client_free(proxy) }
        var buffer: UnsafeMutableRawPointer?''','''        defer { installation_proxy_client_free(proxy) }
        return try readInventory(proxy: proxy)
    }

    // Same, bounded installation-proxy inventory parser used for Scan Apps
    // and paired install; does not open another tunnel.
    private static func readInventory(proxy: OpaquePointer) throws -> [InstalledAppRecord] {
        var buffer: UnsafeMutableRawPointer?''')
edit(p, '''    static func scan() throws -> [InstalledAppRecord] {
        guard let data = try? Data(contentsOf: pairingURL)''','''    static func scan() throws -> [InstalledAppRecord] {
        do { return try scanOnce() }
        catch let failure as DirectInventoryError where failure == .connection || failure == .inventory {
            // A single read-only retry for a stale cellular route; never touch
            // the user's airplane mode or change any network settings.
            Thread.sleep(forTimeInterval: 1.0)
            return try scanOnce()
        }
    }

    private static func scanOnce() throws -> [InstalledAppRecord] {
        guard let data = try? Data(contentsOf: pairingURL)''')
test = Path("ios/Tests/InstallTransportTests.swift")
edit(test, '''    func testPreserveExistingHTTPSAndRequireExplicitPairingPreference() {''','''    func testPairedReconnectOnlyBeforeTransferOrSubmission() {
        for stage in [PairedInstallFailure.tunnel, .proxy, .inventory, .afc] {
            XCTAssertTrue(stage.mayReconnect)
        }
        for stage in [PairedInstallFailure.unavailable, .pairing, .staging, .submitted, .selfUpdate] {
            XCTAssertFalse(stage.mayReconnect)
        }
    }

    func testPreserveExistingHTTPSAndRequireExplicitPairingPreference() {''')
w = root / "WatchView.swift"
edit(w, '''            if theme == .firelight || theme == .ronin {
                OriginalThemeDownloadRow(pack: theme == .firelight ? .fogata : .ronin, assets: originalThemeAssets)
                    .listRowBackground(settingsRowBackdrop)
            }''','''            if theme == .firelight || theme == .ronin {
                let pack: OriginalTendiePack = theme == .firelight ? .fogata : .ronin
                if OriginalTendieDisk.bundledFolder(pack) == nil {
                    OriginalThemeDownloadRow(pack: pack, assets: originalThemeAssets)
                        .listRowBackground(settingsRowBackdrop)
                }
            }''')
# Only a stage identifier; no device ID, pairing material, credential, or raw path.
strings = {
"local-paired-pairing-failed": ("Paired installation stopped at the saved pairing record (PAIR-01). No install submitted.", "توقف التثبيت عند سجل الاقتران المحفوظ (PAIR-01). لم يُرسل طلب تثبيت."),
"local-paired-tunnel-failed": ("Paired installation stopped at the remote tunnel (TUNNEL-02). No install submitted.", "توقف التثبيت عند اتصال النفق (TUNNEL-02). لم يُرسل طلب تثبيت."),
"local-paired-proxy-failed": ("Paired installation could not open the installation service (PROXY-03). No install submitted.", "تعذر فتح خدمة التثبيت بالاقتران (PROXY-03). لم يُرسل طلب تثبيت."),
"local-paired-inventory-failed": ("Paired installation could not read installed apps (SCAN-04). No install submitted.", "تعذر التحقق من التطبيقات المثبتة (SCAN-04). لم يُرسل طلب تثبيت."),
"local-paired-afc-failed": ("Paired installation could not connect to the file staging service (AFC-05). No install submitted.", "تعذر الاتصال بخدمة نقل الملف إلى التثبيت (AFC-05). لم يُرسل طلب تثبيت.")
}
for i,lang in enumerate(("en","ar")):
    p=root/(lang+".lproj")/"Localizable.strings"
    s=p.read_text()
    for k,v in strings.items():
        assert '"'+k+'"' not in s
        s += '\n"'+k+'" = "'+v[i]+'";'
    p.write_text(s+"\n")
