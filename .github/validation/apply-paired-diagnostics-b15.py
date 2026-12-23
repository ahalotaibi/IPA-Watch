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

# One shared full-window animation; UIKit page backdrops project the same
# frame into their coordinates so the status/header and tab bars match.
p = root / "OriginalTendie.swift"
edit(p, '''    @Published private(set) var failed: OriginalTendiePack?
    private var task: Task<Void, Never>?''','''    @Published private(set) var failed: OriginalTendiePack?
    let playback = OriginalFramePlayback()
    private var task: Task<Void, Never>?''')
s=p.read_text()
a=s.index("struct OriginalTendieBackdrop: View {")
b=s.index("struct OriginalThemeDownloadRow: View {",a)
s=s[:a]+r'''// Independent observable model: the root WatchView does not subscribe to
// the 24 fps frame updates. Exactly one root task decodes frames.
@MainActor
final class OriginalFramePlayback: ObservableObject {
    @Published private(set) var frame: CGImage?
    @Published private(set) var pack: OriginalTendiePack?
    @Published private(set) var windowFrame: CGRect?
    private var start = ProcessInfo.processInfo.systemUptime

    func rememberWindow(_ value: CGRect) {
        guard value.width > 0, value.height > 0, windowFrame != value else { return }
        windowFrame = value
    }

    nonisolated static func center(window: CGRect, page: CGRect) -> CGPoint {
        CGPoint(x: window.midX - page.minX, y: window.midY - page.minY)
    }

    func run(_ selected: OriginalTendiePack, ready: Bool, animated: Bool,
             reduceTransparency: Bool, checking: Bool) async {
        if pack != selected {
            frame = nil
            pack = selected
            start = ProcessInfo.processInfo.systemUptime
        }
        guard !reduceTransparency, ready, let folder = try? OriginalTendieDisk.folder(selected) else {
            frame = nil
            return
        }
        var last = -1
        repeat {
            guard !Task.isCancelled else { return }
            let tickStart = ProcessInfo.processInfo.systemUptime
            let elapsed = animated ? tickStart - start : 0
            let index = selected.frameIndex(at: elapsed)
            if index != last {
                let image = await Task.detached(priority: .utility) {
                    OriginalTendieDisk.loadFrame(selected, index: index, framesDirectory: folder)
                }.value
                guard !Task.isCancelled, pack == selected else { return }
                if let image { frame = image }
                last = index
            }
            if !animated { break }
            let interval = checking ? max(selected.cadence, 1.0 / 15.0) : selected.cadence
            let remaining = max(0.001, interval - (ProcessInfo.processInfo.systemUptime - tickStart))
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        } while !Task.isCancelled
    }
}

@MainActor
struct OriginalTendieBackdrop: View {
    let pack: OriginalTendiePack
    @ObservedObject var assets: OriginalThemeStore
    @ObservedObject private var playback: OriginalFramePlayback
    let checking: Bool
    let drivesPlayback: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    init(pack: OriginalTendiePack, assets: OriginalThemeStore, checking: Bool,
         drivesPlayback: Bool = false) {
        self.pack = pack
        self._assets = ObservedObject(wrappedValue: assets)
        self._playback = ObservedObject(wrappedValue: assets.playback)
        self.checking = checking
        self.drivesPlayback = drivesPlayback
    }

    private var animated: Bool { !reduceMotion && scenePhase == .active }
    private var key: String {
        "\(pack.rawValue)-\(assets.ready.contains(pack))-\(animated)-\(reduceTransparency)-\(checking)"
    }

    var body: some View {
        GeometryReader { geo in
            let page = geo.frame(in: .global)
            let window = drivesPlayback ? page : (playback.windowFrame ?? page)
            ZStack {
                Color.black
                if !reduceTransparency, playback.pack == pack, let frame = playback.frame,
                   window.width > 0, window.height > 0 {
                    Image(decorative: frame, scale: 1, orientation: .up)
                        .resizable().scaledToFill()
                        .frame(width: window.width, height: window.height)
                        .clipped()
                        .position(OriginalFramePlayback.center(window: window, page: page))
                }
            }
            .onAppear { if drivesPlayback { playback.rememberWindow(page) } }
            .onChange(of: page) { next in
                if drivesPlayback { playback.rememberWindow(next) }
            }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: key) {
            guard drivesPlayback else { return }
            await playback.run(pack, ready: assets.ready.contains(pack), animated: animated,
                               reduceTransparency: reduceTransparency, checking: checking)
        }
    }
}

'''+s[b:]
p.write_text(s)
w=root/"WatchView.swift"
edit(w, '''            } else if theme == .neonOrbit || theme == .firelight || theme == .ronin {
                Color.black.ignoresSafeArea() // The active page owns the single animated surface.''','''            } else if theme == .firelight || theme == .ronin {
                OriginalTendieBackdrop(pack: theme == .firelight ? .fogata : .ronin,
                    assets: originalThemeAssets, checking: store.checkingAll || manualCheckStarted != nil,
                    drivesPlayback: true)
            } else if theme == .neonOrbit {
                Color.black.ignoresSafeArea() // The active page owns the single animated surface.''')
# Keep only translucent protection behind navigation text on bright fire.
edit(w, '''                    if theme == .glass { glassSurface(Rectangle(), highlight: 0.035) }
                }
                content()''','''                    if theme == .glass { glassSurface(Rectangle(), highlight: 0.035) }
                    else if theme == .firelight || theme == .ronin {
                        Color.black.opacity(0.22).ignoresSafeArea(edges: .top)
                    }
                }
                content()''')
edit(w, '''        } else if reduceTransparency {
            isSnowDay ? navigationBarBackground : palette.bar
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func glassSurface''','''        } else if reduceTransparency {
            isSnowDay ? navigationBarBackground : palette.bar
        } else if theme == .firelight || theme == .ronin {
            Color.black.opacity(0.27)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func glassSurface''')
t=Path("ios/Tests/OriginalTendieTests.swift")
edit(t, '''    func testInvalidDownloadCannotInstallTheme() throws {''','''    func testOriginalFrameUsesSameWindowCropOnScrolledPage() {
        let whole = CGRect(x: 0, y: 0, width: 430, height: 932)
        let page = CGRect(x: 0, y: 120, width: 430, height: 700)
        XCTAssertEqual(OriginalFramePlayback.center(window: whole, page: whole), CGPoint(x: 215, y: 466))
        XCTAssertEqual(OriginalFramePlayback.center(window: whole, page: page), CGPoint(x: 215, y: 346))
    }

    func testInvalidDownloadCannotInstallTheme() throws {''')
