import Foundation
import XCTest
@testable import IPAWatch

final class PrivateUpdateManifestTests: XCTestCase {
    private let manifest = URL(string: "https://qa.example.net/ipa/manifest.plist")!
    private let package = "https://qa.example.net/ipa/IPA-Watch-1.3.1-build-64-signed.ipa"

    private func offer(_ build: String = "64", bundle: String = "org.ipawatch.app",
                       package: String? = nil) throws -> SelfUpdate? {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "items": [["assets": [["kind": "software-package", "url": package ?? self.package]],
                       "metadata": ["bundle-identifier": bundle, "bundle-version": build, "kind": "software"]]]
        ], format: .xml, options: 0)
        return PrivateUpdateManifest.candidate(data: data, at: manifest, installedVersion: "1.3.1",
                                              installedBuild: "63", currentBundle: "org.ipawatch.app")
    }

    func testValidPrivateManifestOffersSystemInstall() throws {
        let update = try XCTUnwrap(offer())
        XCTAssertTrue(update.isPrivateTest)
        XCTAssertEqual(update.build, 64)
        XCTAssertNil(update.assetURL)
        let components = URLComponents(url: try XCTUnwrap(update.installURL), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.scheme, "itms-services")
        XCTAssertEqual(components?.queryItems?.first { $0.name == "url" }?.value, manifest.absoluteString)
    }

    func testRejectsDowngradeWrongAppAndOffOriginPackage() throws {
        XCTAssertNil(try offer("63"))
        XCTAssertNil(try offer(bundle: "other.app"))
        XCTAssertNil(try offer(package: package.replacingOccurrences(of: "qa.example.net", with: "elsewhere.invalid")))
        XCTAssertNil(try offer(package: package.replacingOccurrences(of: "https:", with: "http:")))
        XCTAssertNil(try offer(package: package.replacingOccurrences(of: "-signed", with: "-unsigned")))
        XCTAssertNil(try offer(package: package.replacingOccurrences(of: "/ipa/", with: "/other/")))
        XCTAssertNil(try offer(package: package + "?token=secret"))
    }
}
