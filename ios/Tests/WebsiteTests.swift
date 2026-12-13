import Foundation
import XCTest
@testable import IPAWatch

final class WebsiteTests: XCTestCase {
    @MainActor
    func testESignOfficialSource() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "esign-website", withExtension: "json"))
        let data = try Data(contentsOf: fixture)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebsiteFixtureProtocol.self]
        WebsiteFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://esignreborn.com/source.json")
            let headers = ["Content-Type": "application/json", "Content-Length": String(data.count)]
            return (200, headers, data)
        }
        defer { WebsiteFixtureProtocol.handler = nil }
        let client = WebsiteClient(session: URLSession(configuration: configuration))
        let release = try await client.check(URL(string: "https://esignreborn.com/")!, direct: false)
        XCTAssertEqual(release.name, "ESign Reborn")
        XCTAssertEqual(release.version, "7.1.4")
        XCTAssertEqual(release.bundleID, "dev.esignreborn.app")
        XCTAssertEqual(release.asset?.url.absoluteString, "https://downloads.esignreborn.com/ESignReborn-7.1.4.ipa")
    }

    func testHTMLVersionAndAmbiguousDownload() {
        let url = URL(string: "https://example.com/")!
        let plain = websitePage("<title>App</title><a href='/App-99.9.ipa'>Download</a>", url: url)
        XCTAssertNil(plain.version)
        XCTAssertEqual(plain.asset?.url.absoluteString, "https://example.com/App-99.9.ipa")
        let ambiguous = websitePage("<a href='/first.ipa'>A</a><a href='/second.ipa'>B</a>", url: url)
        XCTAssertNil(ambiguous.asset)
        let explicit = websitePage("""
        <script type="application/ld+json">
        {"@type":"SoftwareApplication","softwareVersion":"1.2.3","downloadUrl":"/download.ipa"}
        </script>
        """, url: url)
        XCTAssertEqual(explicit.version, "1.2.3")
        XCTAssertEqual(explicit.asset?.url.absoluteString, "https://example.com/download.ipa")
    }

    @MainActor
    func testGitLabLatestUsesBoundedReadsFromOneResolvedIPA() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "ipa"))
        let data = try Data(contentsOf: fixture)
        let source = try XCTUnwrap(URL(string: "https://gitlab.com/example/app/-/releases/permalink/latest/downloads/App.ipa"))
        let asset = try XCTUnwrap(URL(string: "https://gitlab.com/api/v4/projects/123/packages/generic/app/2.3.4/App.ipa"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebsiteFixtureProtocol.self]
        WebsiteFixtureProtocol.responseURL = { _ in asset }
        WebsiteFixtureProtocol.handler = { request in
            let range = request.value(forHTTPHeaderField: "Range")
            if request.url == source {
                guard range == "bytes=0-0" else {
                    XCTFail("Only the probe should follow the latest link.")
                    return (416, [:], Data())
                }
            } else {
                XCTAssertEqual(request.url, asset)
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept-Encoding"), "identity")
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            let ends = range?.dropFirst(6).split(separator: "-").compactMap { Int($0) } ?? []
            guard ends.count == 2, ends[0] >= 0, ends[1] >= ends[0], ends[1] < data.count else {
                return (416, [:], Data())
            }
            let part = data.subdata(in: ends[0]..<(ends[1] + 1))
            return (206, ["Content-Length": String(part.count),
                          "Content-Range": "bytes \(ends[0])-\(ends[1])/\(data.count)", "ETag": "same-asset"], part)
        }
        defer {
            WebsiteFixtureProtocol.handler = nil
            WebsiteFixtureProtocol.responseURL = nil
        }
        let client = WebsiteClient(session: URLSession(configuration: configuration))
        let result = try await client.check(source, direct: true, refresh: true)
        XCTAssertEqual(result.version, "2.3.4")
        XCTAssertEqual(result.verifiedPackage?.assetURL, source)
    }

    @MainActor
    func testLiveVyseTVGitLabAssetVerification() async throws {
        guard ProcessInfo.processInfo.environment["IPAWATCH_VERIFY_LIVE_VYSE"] == "1" else { throw XCTSkip("Opt-in live probe") }
        let source = try XCTUnwrap(URL(string: "https://gitlab.com/ayman707-ux/vysetvdownloads/-/releases/permalink/latest/downloads/VyseTV-unsigned.ipa"))
        let result = try await WebsiteClient().check(source, direct: true, refresh: true)
        let package = try XCTUnwrap(result.verifiedPackage)
        XCTAssertEqual(package.bundleID.lowercased(), "com.vyse.vysetv")
        XCTAssertNotNil(VersionParts(package.version))
    }

    @MainActor
    func testDirectIPAReadsOnlyRanges() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "ipa"))
        let data = try Data(contentsOf: fixture)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebsiteFixtureProtocol.self]
        WebsiteFixtureProtocol.handler = { request in
            if request.httpMethod == "HEAD" {
                XCTFail("Direct IPA verification should work without HEAD support.")
                return (405, [:], Data())
            }
            guard let range = request.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes=") else {
                XCTFail("The app should inspect only ZIP byte ranges.")
                return (416, [:], Data())
            }
            let bounds = range.dropFirst(6).split(separator: "-").compactMap { Int($0) }
            guard bounds.count == 2, bounds[0] >= 0, bounds[1] >= bounds[0], bounds[1] < data.count else {
                return (416, [:], Data())
            }
            let part = data.subdata(in: bounds[0]..<(bounds[1] + 1))
            return (206, ["Content-Length": String(part.count),
                          "Content-Range": "bytes \(bounds[0])-\(bounds[1])/\(data.count)"], part)
        }
        defer { WebsiteFixtureProtocol.handler = nil }
        let client = WebsiteClient(session: URLSession(configuration: configuration))
        let release = try await client.check(URL(string: "https://example.com/extensionless")!, direct: true)
        XCTAssertEqual(release.version, "2.3.4")
        XCTAssertEqual(release.name, "Demo Watch")
        XCTAssertEqual(release.asset?.url.absoluteString, "https://example.com/extensionless")
        let verified = try XCTUnwrap(release.verifiedPackage)
        let suite = "ipawatch-direct-confirm-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tracked = TrackedApp(repo: "", installed: "2.3.3", latest: nil, key: "direct:demo",
                                 provider: .website, name: "Demo Watch", bundleId: verified.bundleID,
                                 sourceURL: verified.assetURL, websiteDirect: true)
        defaults.set(try JSONEncoder().encode([tracked]), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        let store = WatchStore(defaults: defaults, websiteClient: client)
        await store.check(tracked.id)
        XCTAssertEqual(store.apps.first?.markableVersion, "2.3.4")
        XCTAssertEqual(store.markInstalled(tracked.id, version: "2.3.3"), "install-confirm-version-changed")
        XCTAssertNil(store.markInstalled(tracked.id, version: "2.3.4"))
        let restored = WatchStore(defaults: defaults)
        XCTAssertEqual(restored.apps.first?.installed, "2.3.4")
        XCTAssertEqual(restored.apps.first?.installedBuild, verified.build)
        XCTAssertEqual(restored.updateCount, 0)
    }
}

private final class WebsiteFixtureProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, [String: String], Data))?
    static var responseURL: ((URL) -> URL)?

    override class func canInit(with request: URLRequest) -> Bool { handler != nil }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let (status, headers, data) = Self.handler?(request),
              let response = HTTPURLResponse(url: Self.responseURL?(url) ?? url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !data.isEmpty { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
