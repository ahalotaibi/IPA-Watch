#!/usr/bin/env python3
"""Synchronize actual maintenance UI state; write only the exact existing XCTest file."""
from pathlib import Path
import hashlib,sys
root=Path(sys.argv[1]).resolve()
p=root/'ios/UITests/CertificateMaintenanceUITests.swift'
before=p.read_bytes()
assert hashlib.sha256(before).hexdigest()=='8d7bce2451350c691b77ed52f0b0a005dbedee7180f7c0b926cf588ea798a5a7', 'Unexpected pre-correction exact UITest source'
s=before.decode()
def one(a,b):
    global s
    assert s.count(a)==1,(a[:120],s.count(a))
    s=s.replace(a,b,1)
one('    func testTLSMaintenanceRequiresExplicitExpansionAndLeavesNormalSigningClean() {','''    private func captureFailure(_ message: String, app: XCUIApplication) {
        let tree = app.debugDescription
        print("CERTIFICATE MAINTENANCE AX TREE ON TRANSITION FAILURE:\\n" + tree)
        let treeAttachment = XCTAttachment(string: tree)
        treeAttachment.name = "Certificate maintenance accessibility tree"
        treeAttachment.lifetime = .keepAlways
        add(treeAttachment)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Certificate maintenance simulator screen"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTFail(message + "\\n" + tree)
    }

    // A row can be reported as hittable while partly outside the useful Form
    // viewport. Center it first and prove the state, not merely a tap event.
    private func transition(_ header: XCUIElement, from: String, to: String,
                            in app: XCUIApplication, scrollingUp: Bool = false) {
        reveal(header, in: app, scrollingUp: scrollingUp)
        for _ in 0..<5 {
            let safe = app.frame.insetBy(dx: 0, dy: 90)
            if header.exists && header.isHittable && safe.contains(header.frame) { break }
            guard header.exists else { break }
            let destinationY: CGFloat = header.frame.midY < safe.midY ? 0.73 : 0.27
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: destinationY))
            origin.press(forDuration: 0.02, thenDragTo: destination)
        }
        let safe = app.frame.insetBy(dx: 0, dy: 90)
        guard header.exists && header.isHittable && safe.contains(header.frame),
              (header.value as? String) == from else {
            captureFailure("Expected fully visible maintenance header with state " + from, app: app)
            return
        }
        // Exactly one actual native tap; never retry until a desired result.
        header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let state = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in header.exists && (header.value as? String) == to },
            object: header)
        guard XCTWaiter.wait(for: [state], timeout: 8) == .completed else {
            captureFailure("Maintenance header did not transition from " + from + " to " + to, app: app)
            return
        }
    }

    private func waitAllAbsent(_ children: [XCUIElement], in app: XCUIApplication) {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in children.allSatisfy { !$0.exists } }, object: nil)
        guard XCTWaiter.wait(for: [gone], timeout: 12) == .completed else {
            captureFailure("Collapsed maintenance still exposes child controls", app: app)
            return
        }
    }

    func testTLSMaintenanceRequiresExplicitExpansionAndLeavesNormalSigningClean() {''')
one('''        reveal(maintenance, in: app, scrollingUp: true)
        maintenance.tap()
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)
        XCTAssertFalse(primaryImport.exists)
        XCTAssertFalse(backupRequest.exists)
        XCTAssertFalse(backupChain.exists)

        // Collapsing the parent also clears the nested visibility state.
        maintenance.tap()
        reveal(primary, in: app)
        reveal(advanced, in: app, scrollingUp: true)
        advanced.tap()
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)
        advanced.tap()
        reveal(maintenance, in: app)
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)''','''        transition(maintenance, from: "Expanded", to: "Collapsed", in: app, scrollingUp: true)
        waitAllAbsent([primary, backup, primaryImport, backupRequest, backupChain], in: app)
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)
        XCTAssertFalse(primaryImport.exists)
        XCTAssertFalse(backupRequest.exists)
        XCTAssertFalse(backupChain.exists)

        // Collapsing the parent also clears the nested visibility state.
        transition(maintenance, from: "Collapsed", to: "Expanded", in: app)
        reveal(primary, in: app)
        transition(advanced, from: "Expanded", to: "Collapsed", in: app, scrollingUp: true)
        waitAllAbsent([maintenance, primary, backup, primaryImport, backupRequest, backupChain], in: app)
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)
        transition(advanced, from: "Collapsed", to: "Expanded", in: app)
        reveal(maintenance, in: app)
        XCTAssertEqual(maintenance.value as? String, "Collapsed")
        waitAllAbsent([primary, backup, primaryImport, backupRequest, backupChain], in: app)
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(backup.exists)
        XCTAssertFalse(primaryImport.exists)
        XCTAssertFalse(backupRequest.exists)
        XCTAssertFalse(backupChain.exists)''')
# Preserve all original substantive assertions and avoid any hidden credential action.
for assertion in ['XCTAssertFalse(primary.exists)','XCTAssertFalse(backup.exists)',
                  'XCTAssertFalse(primaryImport.exists)','XCTAssertFalse(backupRequest.exists)',
                  'XCTAssertFalse(backupChain.exists)','reveal(primaryImport, in: app)',
                  'reveal(backupRequest, in: app)','reveal(backupChain, in: app)','profiles.tap()']:
    assert s.count(assertion)>=before.decode().count(assertion),assertion
assert 'captureFailure(' in s and 'app.screenshot()' in s
assert 'primaryImport.tap()' not in s and 'backupRequest.tap()' not in s and 'backupChain.tap()' not in s
assert s.count('testTLSMaintenanceRequiresExplicitExpansionAndLeavesNormalSigningClean')==1
p.write_text(s)
print('Exact test-only file:',p)
print('Previous UITest SHA256:',hashlib.sha256(before).hexdigest())
print('Updated UITest SHA256: ',hashlib.sha256(s.encode()).hexdigest())
print('Strict original hidden assertions retained; added actual expanded/collapsed state, one centered tap, bounded synchronization and failure tree/screenshot.')
