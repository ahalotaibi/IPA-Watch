from pathlib import Path
root=Path("ios/Sources")
def edit(p,old,new):
    s=p.read_text()
    assert s.count(old)==1,(str(p),old[:100],s.count(old))
    p.write_text(s.replace(old,new,1))
p=root/"LocalSigning.swift"
edit(p,'    case archive = "local-sign-invalid-archive"','''    case archive = "local-sign-invalid-archive"
    case expandedLimit = "local-sign-expanded-limit"
    case insufficientSpace = "local-sign-insufficient-space"''')
edit(p,'    private static let maximumExpandedBytes: UInt64 = 1024 * 1024 * 1024','''    // Bounded archive expansion. Never remove path, symlink, entry-count,
    // signature, identity or entitlement checks to accommodate large IPAs.
    private static let maximumExpandedBytes: UInt64 = 3 * 1024 * 1024 * 1024

    static func archiveExpansionFits(existing: UInt64, entry: UInt64) -> Bool {
        entry <= maximumExpandedBytes && existing <= maximumExpandedBytes - entry
    }

    static func hasWorkspaceCapacity(expanded: UInt64, free: UInt64) -> Bool {
        // Allow for extracted contents and a second output copy, plus reserve.
        guard expanded <= maximumExpandedBytes else { return false }
        return free >= expanded * 2 + 256 * 1024 * 1024
    }''')
edit(p,'''                  seen.count <= 30_000, UInt64(entry.uncompressedSize) <= Self.maximumExpandedBytes - expanded
            else { throw LocalSigningFailure.archive }
            expanded += UInt64(entry.uncompressedSize)''','''                  seen.count <= 30_000
            else { throw LocalSigningFailure.archive }
            guard Self.archiveExpansionFits(existing: expanded, entry: UInt64(entry.uncompressedSize))
            else { throw LocalSigningFailure.expandedLimit }
            expanded += UInt64(entry.uncompressedSize)''')
edit(p,'''        guard appRoots.count == 1, let root = appRoots.first else { throw LocalSigningFailure.archive }
        for (entry, destination) in files.sorted(by: { $0.1.path < $1.1.path }) {''','''        guard appRoots.count == 1, let root = appRoots.first else { throw LocalSigningFailure.archive }
        guard let space = try? fm.attributesOfFileSystem(forPath: inputRoot.path),
              let free = space[.systemFreeSize] as? NSNumber,
              Self.hasWorkspaceCapacity(expanded: expanded, free: free.uint64Value)
        else { throw LocalSigningFailure.insufficientSpace }
        for (entry, destination) in files.sorted(by: { $0.1.path < $1.1.path }) {''')
translations={
"local-sign-expanded-limit":("The uncompressed IPA exceeds the 3 GB limit (IPA-03).","حجم ملف IPA بعد فك الضغط يتجاوز الحد 3 GB (IPA-03)."),
"local-sign-insufficient-space":("Not enough available storage to safely unpack and re-sign this IPA (IPA-04).","المساحة المتاحة لا تكفي لفك وتوقيع ملف IPA بأمان (IPA-04).")
}
for i,lang in enumerate(("en","ar")):
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    for k,v in translations.items():
        assert k not in s
        s+='\n"'+k+'" = "'+v[i]+'";'
    q.write_text(s+"\n")
Path("ios/Tests/LocalSigningCapacityTests.swift").write_text('''#if IPA_WATCH_LOCAL_SIGNING
import XCTest
@testable import IPAWatch

final class LocalSigningCapacityTests: XCTestCase {
    func testExpansionLimitIncludesMadeiraSizedPayloadAndRejectsOverflow() {
        let limit: UInt64 = 3 * 1024 * 1024 * 1024
        XCTAssertTrue(LocalSigningOperation.archiveExpansionFits(existing: 0, entry: 1_691_271_072))
        XCTAssertTrue(LocalSigningOperation.archiveExpansionFits(existing: limit - 1, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: limit, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: UInt64.max, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: 0, entry: UInt64.max))
    }

    func testDiskSpaceMustAccommodateTwoCopiesAndReserve() {
        let expanded: UInt64 = 1_691_271_072
        let needed = expanded * 2 + 256 * 1024 * 1024
        XCTAssertTrue(LocalSigningOperation.hasWorkspaceCapacity(expanded: expanded, free: needed))
        XCTAssertFalse(LocalSigningOperation.hasWorkspaceCapacity(expanded: expanded, free: needed - 1))
        XCTAssertFalse(LocalSigningOperation.hasWorkspaceCapacity(expanded: UInt64.max, free: UInt64.max))
    }
}
#endif
''')

# User-facing wording only; provider selection, key storage and consent are unchanged.
edit(root/"en.lproj"/"Localizable.strings",
     '"personal-ai-toggle" = "Use your API key";',
     '"personal-ai-toggle" = "Choose your AI agent";')
edit(root/"ar.lproj"/"Localizable.strings",
     '"personal-ai-toggle" = "استخدم مفتاحك";',
     '"personal-ai-toggle" = "اختر وكيل الذكاء الاصطناعي";')
