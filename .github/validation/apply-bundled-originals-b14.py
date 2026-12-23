from pathlib import Path
p = Path("ios/Sources/OriginalTendie.swift")
s = p.read_text()
def edit(old, new):
    global s
    assert s.count(old) == 1, (old[:90], s.count(old))
    s = s.replace(old, new, 1)
edit('''    static func folder(_ pack: OriginalTendiePack) throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("OriginalTendies", isDirectory: true)
            .appendingPathComponent(pack.rawValue + "-" + String(pack.sha256.prefix(16)), isDirectory: true)
    }

    static func installed(_ pack: OriginalTendiePack) -> Bool {
        guard let folder = try? folder(pack),
              let marker = try? String(contentsOf: folder.appendingPathComponent("verified.sha256"), encoding: .utf8),
              marker == pack.sha256 else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("0.jpg").path)
            && FileManager.default.fileExists(atPath: folder.appendingPathComponent("\\(pack.frameCount - 1).jpg").path)
    }''','''    private static func directoryName(_ pack: OriginalTendiePack) -> String {
        pack.rawValue + "-" + String(pack.sha256.prefix(16))
    }

    private static func writableFolder(_ pack: OriginalTendiePack) throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("OriginalTendies", isDirectory: true)
            .appendingPathComponent(directoryName(pack), isDirectory: true)
    }

    // Private test packaging can include verified original JPEG frames as
    // immutable, app-signed resources. Never copy or download them at runtime.
    static func bundledFolder(_ pack: OriginalTendiePack,
                              resourceRoot: URL? = Bundle.main.resourceURL) -> URL? {
        guard let candidate = resourceRoot?
            .appendingPathComponent("BundledOriginalTendies", isDirectory: true)
            .appendingPathComponent(directoryName(pack), isDirectory: true),
              hasVerifiedFrames(pack, in: candidate) else { return nil }
        return candidate
    }

    static func folder(_ pack: OriginalTendiePack) throws -> URL {
        if let bundled = bundledFolder(pack) { return bundled }
        return try writableFolder(pack)
    }

    private static func hasVerifiedFrames(_ pack: OriginalTendiePack, in folder: URL) -> Bool {
        guard let marker = try? String(contentsOf: folder.appendingPathComponent("verified.sha256"), encoding: .utf8),
              marker == pack.sha256 else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("0.jpg").path)
            && FileManager.default.fileExists(atPath: folder.appendingPathComponent("\\(pack.frameCount - 1).jpg").path)
    }

    static func installed(_ pack: OriginalTendiePack) -> Bool {
        guard let folder = try? folder(pack) else { return false }
        return hasVerifiedFrames(pack, in: folder)
    }''')
edit('''        let destination = try folder(pack)
        let root = destination.deletingLastPathComponent()''','''        let destination = try writableFolder(pack)
        let root = destination.deletingLastPathComponent()''')
# Keep the original opt-in network fallback for builds without the private themed resource payload.
edit('''                let (temporary, response) = try await URLSession.shared.download(from: pack.downloadURL)
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
                else { throw URLError(.badServerResponse) }
                let job = Task.detached(priority: .utility) {
                    try OriginalTendieDisk.install(pack, archiveURL: temporary)
                }''','''                let (temporary, response) = try await URLSession.shared.download(from: pack.downloadURL)
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
                else { throw URLError(.badServerResponse) }
                let owned = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tendies")
                try FileManager.default.moveItem(at: temporary, to: owned)
                defer { try? FileManager.default.removeItem(at: owned) }
                let job = Task.detached(priority: .utility) {
                    try OriginalTendieDisk.install(pack, archiveURL: owned)
                }''')
# No extra download row for the embedded fixed theme (attribution remains).
edit('''            if assets.ready.contains(pack) {
                Label("theme-original-ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)''','''            if OriginalTendieDisk.bundledFolder(pack) != nil {
                Label("theme-original-bundled", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ipa-watch-bundled-original-theme")
            } else if assets.ready.contains(pack) {
                Label("theme-original-ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)''')
# Bundle resource path must be selected once for playback, not probe it per JPEG.
edit('''    static func loadFrame(_ pack: OriginalTendiePack, index: Int) -> CGImage? {
        guard (0..<pack.frameCount).contains(index), let dir = try? folder(pack),''','''    static func loadFrame(_ pack: OriginalTendiePack, index: Int, framesDirectory: URL? = nil) -> CGImage? {
        guard (0..<pack.frameCount).contains(index), let dir = framesDirectory ?? (try? folder(pack)),''')
edit('''            guard !reduceTransparency, assets.ready.contains(pack) else { frame = nil; return }
            var last = -1''','''            guard !reduceTransparency, assets.ready.contains(pack), let framesDirectory = try? OriginalTendieDisk.folder(pack) else { frame = nil; return }
            var last = -1''')
edit('''OriginalTendieDisk.loadFrame(pack, index: index)
                    }.value''','''OriginalTendieDisk.loadFrame(pack, index: index, framesDirectory: framesDirectory)
                    }.value''')
p.write_text(s)
p = Path("ios/Tests/OriginalTendieTests.swift"); t = p.read_text()
marker='''    func testInvalidDownloadCannotInstallTheme() throws {'''
assert t.count(marker)==1
t=t.replace(marker,'''    func testBundledOriginalFramesAreAvailableOfflineWithoutDownload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        for pack in OriginalTendiePack.allCases {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: pack.rawValue, withExtension: "tendies"))
            let folder = try OriginalTendieDisk.folder(pack)
            defer { try? fm.removeItem(at: folder) }
            try OriginalTendieDisk.install(pack, archiveURL: url)
            let bundle = root.appendingPathComponent("BundledOriginalTendies", isDirectory: true)
            try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
            let dest = bundle.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
            try fm.copyItem(at: folder, to: dest)
            let selected = try XCTUnwrap(OriginalTendieDisk.bundledFolder(pack, resourceRoot: root))
            XCTAssertEqual(selected.path, dest.path)
            let image = try XCTUnwrap(OriginalTendieDisk.loadFrame(pack, index: pack.frameCount / 2, framesDirectory: selected))
            XCTAssertEqual(image.width, 584)
            XCTAssertEqual(image.height, 1264)
            let wrongMarker = selected.appendingPathComponent("verified.sha256")
            try "wrong".write(to: wrongMarker, atomically: true, encoding: .utf8)
            XCTAssertNil(OriginalTendieDisk.bundledFolder(pack, resourceRoot: root))
        }
    }

''' + marker)
p.write_text(t)
for lang, value in [("en","Original theme included"),("ar","الثيم الأصلي مدمج")]:
    p=Path(f"ios/Sources/{lang}.lproj/Localizable.strings")
    t=p.read_text()
    assert '"theme-original-bundled"' not in t
    p.write_text(t + '\n"theme-original-bundled" = "' + value + '";\n')
