import CryptoKit
import Foundation
import XCTest
@testable import IPAWatch

final class BackgroundIPADownloadTests: XCTestCase {
    private let https = URL(string: "https://example.com/demo.ipa")!

    private func workspace() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func copyFixture(into directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sample = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "ipa"))
        let copy = directory.appendingPathComponent("session-tmp")
        try FileManager.default.copyItem(at: sample, to: copy)
        return copy
    }

    func testReceiptSurvivesFreshStorageAndVerifiedDownloadIsMoved() throws {
        let dir = workspace()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = try copyFixture(into: dir)
        let digest = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        let asset = Release.Asset(name: "demo.ipa", url: https, digest: "sha256:" + digest)
        let request = BackgroundIPARequest(asset: asset, installer: .share, expectedBundleID: "org.example.watch")
        let storage = BackgroundIPAStorage(root: dir.appendingPathComponent("transfers"))
        try storage.write(request)

        let restored = BackgroundIPAStorage(root: storage.root)
        XCTAssertEqual(restored.all(), [request])
        let response = try XCTUnwrap(HTTPURLResponse(url: https, statusCode: 200, httpVersion: nil, headerFields: nil))
        let staged = try restored.stage(file, response: response, request: request)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(staged.lastPathComponent, "demo.ipa")
        XCTAssertEqual(try IPAMetadata.read(staged).bundleId, "org.example.watch")
    }

    func testRejectsBadDigestWrongBundleAndNonHTTPSFinalResponse() throws {
        let dir = workspace()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = try copyFixture(into: dir)
        let storage = BackgroundIPAStorage(root: dir.appendingPathComponent("transfers"))
        let requests: [(BackgroundIPARequest, URL, Int)] = [
            (.init(asset: .init(name: "demo.ipa", url: https, digest: "sha256:" + String(repeating: "0", count: 64)),
                   installer: .share, expectedBundleID: nil), https, 200),
            (.init(asset: .init(name: "demo.ipa", url: https), installer: .share, expectedBundleID: "org.example.other"), https, 200),
            (.init(asset: .init(name: "demo.ipa", url: https), installer: .share, expectedBundleID: nil),
             URL(string: "http://example.com/demo.ipa")!, 200),
            (.init(asset: .init(name: "demo.ipa", url: https), installer: .share, expectedBundleID: nil), https, 404)
        ]
        for (request, url, code) in requests {
            try storage.write(request)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil))
            XCTAssertThrowsError(try storage.stage(file, response: response, request: request))
            let destination = try XCTUnwrap(storage.destination(request))
            XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        }
    }

    func testCancelledReceiptCannotStageLateResult() throws {
        let dir = workspace()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = try copyFixture(into: dir)
        let storage = BackgroundIPAStorage(root: dir.appendingPathComponent("transfers"))
        let request = BackgroundIPARequest(asset: .init(name: "../demo.ipa", url: https),
                                           installer: .lcSign, expectedBundleID: nil)
        try storage.write(request)
        XCTAssertEqual(storage.destination(request)?.lastPathComponent, "demo.ipa")
        XCTAssertEqual(storage.destination(request)?.deletingLastPathComponent(), storage.directory(request.id))
        storage.remove(request.id)
        XCTAssertNil(storage.read(request.id))
        let response = try XCTUnwrap(HTTPURLResponse(url: https, statusCode: 200, httpVersion: nil, headerFields: nil))
        XCTAssertThrowsError(try storage.stage(file, response: response, request: request))
    }
}
