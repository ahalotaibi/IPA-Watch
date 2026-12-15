import XCTest
import UIKit
@testable import IPAWatch

final class CheckResumeTests: XCTestCase {
    private func makeDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "IPAWatch.CheckResumeTests." + UUID().uuidString))
    }

    private func makeApps(_ count: Int) -> [TrackedApp] {
        (1...count).map { number in
            TrackedApp(repo: "ipa-watch-fixture/resume-\(number)", installed: "1.0", latest: nil,
                       channel: .stable, name: "Resume \(number)", monitorUpdates: true)
        }
    }

    @MainActor
    private func makeStore(_ defaults: UserDefaults, background: CheckBackgroundExecution? = nil) -> WatchStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CheckResumeFixtureProtocol.self]
        let client = ReleaseClient(session: URLSession(configuration: configuration))
        return WatchStore(defaults: defaults, notificationDelivery: QuietNotifications(), releaseClient: client,
                          checkBackground: background)
    }

    @MainActor
    func testInterruptedQueueResumesWithoutRepeatingCompletedRequests() async throws {
        let defaults = try makeDefaults()
        let apps = makeApps(3)
        defaults.set(try JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
        let completed = Array(apps.prefix(2))
        let session = WatchStore.CheckSession(orderedIDs: apps.map(\.id),
                                              completedIDs: completed.map(\.id),
                                              checkedIDs: completed.map(\.id),
                                              skippedIDs: [], refresh: true)
        defaults.set(try JSONEncoder().encode(session), forKey: "ipa-watch-check-session")
        CheckResumeFixtureProtocol.reset()

        let store = makeStore(defaults)
        XCTAssertEqual(store.checkProgress?.total ?? -1, 3)
        XCTAssertEqual(store.checkProgress?.completed ?? -1, 2)
        XCTAssertTrue(store.checkProgress?.active == true)

        let resumed = await store.resumeInterruptedCheckIfNeeded()
        XCTAssertTrue(resumed)
        XCTAssertEqual(store.checkProgress?.completed ?? -1, 3)
        XCTAssertFalse(store.checkProgress?.active == true)
        XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: apps[0].id), 0)
        XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: apps[1].id), 0)
        XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: apps[2].id), 1)

        // The finished summary survives a relaunch and is not checked again.
        let reopened = makeStore(defaults)
        XCTAssertEqual(reopened.checkProgress?.completed ?? -1, 3)
        XCTAssertFalse(reopened.checkProgress?.active == true)
        let resumedAgain = await reopened.resumeInterruptedCheckIfNeeded()
        XCTAssertFalse(resumedAgain)
        XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: apps[2].id), 1)
    }

    @MainActor
    func testSecondCheckDoesNotStartWhileTheFirstStillRuns() async throws {
        let defaults = try makeDefaults()
        let apps = makeApps(3)
        defaults.set(try JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        CheckResumeFixtureProtocol.reset()
        CheckResumeFixtureProtocol.delay = 0.3
        let store = makeStore(defaults)

        async let first: Bool = store.checkAll()
        try await Task.sleep(for: .milliseconds(100))
        async let second: Bool = store.checkAll()
        let completion = await (first, second)
        XCTAssertTrue(completion.0)
        XCTAssertFalse(completion.1)

        for app in apps {
            XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: app.id), 1)
        }
        XCTAssertEqual(store.checkProgress?.completed ?? -1, 3)
        XCTAssertFalse(store.checkProgress?.active == true)
    }

    @MainActor
    func testCancelledBatchKeepsFinishedIDsAndResumesTheRestOnce() async throws {
        let defaults = try makeDefaults()
        let apps = makeApps(5)
        defaults.set(try JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        CheckResumeFixtureProtocol.reset()
        CheckResumeFixtureProtocol.delay = 0.6
        CheckResumeFixtureProtocol.delayByRepo = [apps[1].id: 0.05, apps[2].id: 0.1]
        let store = makeStore(defaults)

        let task = Task { await store.checkAll() }
        for _ in 0..<100 {
            if (store.checkProgress?.completed ?? 0) >= 2 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        task.cancel()
        _ = await task.value

        let saved = try XCTUnwrap(store.checkProgress)
        XCTAssertTrue(saved.active)
        XCTAssertGreaterThanOrEqual(saved.completed, 2)
        XCTAssertLessThan(saved.completed, apps.count)
        let data = try XCTUnwrap(defaults.data(forKey: "ipa-watch-check-session"))
        let persisted = try JSONDecoder().decode(WatchStore.CheckSession.self, from: data)
        let completedIDs = Set(persisted.completedIDs)
        XCTAssertEqual(completedIDs.count, saved.completed)
        XCTAssertFalse(completedIDs.contains(apps[0].id), "A slow first item must not hold up later items.")
        let finished = apps.filter { completedIDs.contains($0.id) }
        let before = Dictionary(uniqueKeysWithValues: finished.map {
            ($0.id, CheckResumeFixtureProtocol.requestCount(repo: $0.id))
        })

        CheckResumeFixtureProtocol.delay = 0.05
        let reopened = makeStore(defaults)
        XCTAssertEqual(reopened.checkProgress?.completed ?? -1, saved.completed)
        XCTAssertTrue(reopened.checkProgress?.active == true)
        let resumed = await reopened.resumeInterruptedCheckIfNeeded()
        XCTAssertTrue(resumed)
        XCTAssertEqual(reopened.checkProgress?.completed ?? -1, apps.count)
        XCTAssertFalse(reopened.checkProgress?.active == true)

        for app in finished {
            XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: app.id), before[app.id] ?? -1,
                           "\(app.id) was requested again after it had already finished.")
        }
        for app in apps where !completedIDs.contains(app.id) {
            let count = CheckResumeFixtureProtocol.requestCount(repo: app.id)
            XCTAssertTrue((1...2).contains(count), "\(app.id) should resume once if unfinished.")
        }
        XCTAssertEqual(CheckResumeFixtureProtocol.peakRequests, 4)
    }

    @MainActor
    func testManualCheckExpiresAndRestartsOnlyUnfinishedRecords() async throws {
        let defaults = try makeDefaults()
        let apps = makeApps(5)
        defaults.set(try JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        CheckResumeFixtureProtocol.reset()
        CheckResumeFixtureProtocol.delay = 0.4
        CheckResumeFixtureProtocol.delayByRepo = [apps[0].id: 0.02]
        var expiration: (() -> Void)?
        var beginCount = 0
        var ended: [UIBackgroundTaskIdentifier] = []
        let token = UIBackgroundTaskIdentifier(rawValue: 41)
        let background = CheckBackgroundExecution(begin: { handler in
            beginCount += 1
            expiration = handler
            return token
        }, end: { ended.append($0) })
        let store = makeStore(defaults, background: background)
        let check = Task { await store.checkAll() }
        for _ in 0..<100 where store.checkProgress?.completed != 1 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(store.checkProgress?.completed, 1)
        store.setActive(false)
        try XCTUnwrap(expiration)()
        XCTAssertEqual(ended, [token])
        await check.value
        XCTAssertEqual(store.checkProgress?.completed, 1)
        XCTAssertEqual(ended, [token])
        let checkpoint = try XCTUnwrap(defaults.data(forKey: "ipa-watch-check-session"))
        let saved = try JSONDecoder().decode(WatchStore.CheckSession.self, from: checkpoint)
        XCTAssertEqual(saved.completedIDs, [apps[0].id])
        XCTAssertEqual(saved.remainingIDs, Array(apps.dropFirst()).map(\.id))
        CheckResumeFixtureProtocol.delay = 0.01
        store.setActive(true)
        for _ in 0..<200 where ended.count < 2 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(store.checkProgress?.completed, apps.count)
        XCTAssertEqual(CheckResumeFixtureProtocol.requestCount(repo: apps[0].id), 1)
        XCTAssertEqual(beginCount, 2)
        XCTAssertEqual(ended, [token, token])
    }

    private func catalogEntry(_ name: String, version: String, url: URL) -> TrackedApp {
        TrackedApp(repo: "", installed: "", latest: Release(tag: version, url: url, assets: []),
                   key: "fixture-" + name, provider: .source, name: name, bundleId: "fixture." + name,
                   sourceURL: url, catalogID: url.absoluteString)
    }

    @MainActor
    func testCheckAllRefreshesUntrackedSourcesAndKeepsExistingAppsOnFailure() async throws {
        let defaults = try makeDefaults()
        let good = try XCTUnwrap(URL(string: "https://example.com/good.json"))
        let bad = try XCTUnwrap(URL(string: "https://example.com/bad.json"))
        let old = catalogEntry("Existing", version: "1", url: good)
        let protected = catalogEntry("Preserved", version: "1", url: bad)
        defaults.set(try JSONEncoder().encode([old, protected]), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        var hits: Set<URL> = []
        let store = WatchStore(defaults: defaults, notificationDelivery: QuietNotifications(), catalogLoader: { url, refresh in
            XCTAssertTrue(refresh)
            XCTAssertTrue(hits.insert(url).inserted)
            if url == bad { throw URLError(.timedOut) }
            return [self.catalogEntry("Existing", version: "2", url: good),
                    self.catalogEntry("New", version: "1", url: good)]
        })

        let done = await store.checkAll()
        XCTAssertTrue(done)
        XCTAssertEqual(hits, Set([good, bad]))
        XCTAssertEqual(store.apps.first(where: { $0.id == old.id })?.latest?.tag, "2")
        XCTAssertTrue(store.apps.contains(where: { $0.name == "New" }))
        XCTAssertTrue(store.apps.contains(where: { $0.id == protected.id && $0.latest?.tag == "1" }))
        XCTAssertFalse(store.apps.contains(where: { $0.inMyApps }))
        XCTAssertEqual(store.checkProgress?.catalogTotal, 2)
        XCTAssertEqual(store.checkProgress?.catalogsCompleted, 2)
        XCTAssertEqual(store.checkProgress?.catalogsFailed, 1)
    }

    @MainActor
    func testCatalogUsesIdleSlotBeforeSlowAppEnds() async throws {
        let defaults = try makeDefaults()
        let url = try XCTUnwrap(URL(string: "https://example.com/parallel.json"))
        let catalog = catalogEntry("Catalog", version: "1", url: url)
        let apps = makeApps(5)
        defaults.set(try JSONEncoder().encode(apps + [catalog]), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        CheckResumeFixtureProtocol.reset()
        CheckResumeFixtureProtocol.delay = 0.05
        CheckResumeFixtureProtocol.delayByRepo = [apps[0].id: 1.5]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CheckResumeFixtureProtocol.self]
        let store = WatchStore(defaults: defaults, notificationDelivery: QuietNotifications(),
                               releaseClient: ReleaseClient(session: URLSession(configuration: configuration)),
                               catalogLoader: { _, _ in [catalog] })
        let check = Task { await store.checkAll() }
        for _ in 0..<100 where store.checkProgress?.catalogsCompleted != 1 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let interim = try XCTUnwrap(store.checkProgress)
        XCTAssertTrue(interim.active)
        XCTAssertEqual(interim.catalogsCompleted, 1)
        XCTAssertLessThan(interim.completed, apps.count)
        XCTAssertEqual(interim.overallTotal, 6)
        XCTAssertEqual(interim.overallCompleted, interim.completed + 1)
        let completed = await check.value
        XCTAssertTrue(completed)
        XCTAssertEqual(store.checkProgress?.overallCompleted, 6)
    }

    @MainActor
    func testReopenedCheckResumesOnlyUnfinishedCatalogsAfterAppsFinish() async throws {
        let defaults = try makeDefaults()
        let doneURL = try XCTUnwrap(URL(string: "https://example.com/done.json"))
        let nextURL = try XCTUnwrap(URL(string: "https://example.com/next.json"))
        let done = catalogEntry("Done", version: "1", url: doneURL)
        let next = catalogEntry("Next", version: "1", url: nextURL)
        defaults.set(try JSONEncoder().encode([done, next]), forKey: "ipa-watch-v1")
        defaults.set(false, forKey: "ipa-watch-periodic")
        let checkpoint = WatchStore.CheckSession(orderedIDs: [], refresh: true, userInitiated: true,
                                                 catalogURLs: [doneURL, nextURL], completedCatalogURLs: [doneURL])
        defaults.set(try JSONEncoder().encode(checkpoint), forKey: "ipa-watch-check-session")
        var hits: [URL] = []
        let store = WatchStore(defaults: defaults, notificationDelivery: QuietNotifications(), catalogLoader: { url, _ in
            hits.append(url)
            return [self.catalogEntry("Next", version: "2", url: nextURL)]
        })
        XCTAssertTrue(store.checkProgress?.active == true)
        let resumed = await store.resumeInterruptedCheckIfNeeded()
        XCTAssertTrue(resumed)
        XCTAssertEqual(hits, [nextURL])
        XCTAssertEqual(store.checkProgress?.catalogsCompleted, 2)
        XCTAssertFalse(store.checkProgress?.active == true)
        let resumedAgain = await store.resumeInterruptedCheckIfNeeded()
        XCTAssertFalse(resumedAgain)
    }

    @MainActor
    func testRepeatedPackageMetadataBenchmarkAcross25Records() async throws {
        let slow = try XCTUnwrap(URL(string: "https://slow.example.com/App.ipa"))
        let failing = try XCTUnwrap(URL(string: "https://offline.example.com/App.ipa"))
        let fast = try XCTUnwrap(URL(string: "https://fast.example.com/App.ipa"))
        let records: [Release.Asset] = (0..<25).map { index in
            if index < 12 { return .init(name: "App.ipa", url: slow) }
            if index < 17 { return .init(name: "App.ipa", url: failing) }
            if index < 22 { return .init(name: "App.ipa", url: fast) }
            return .init(name: "App.ipa", url: fast, digest: "variant-\(index)")
        }
        var baseline: [TimeInterval] = []
        var optimized: [TimeInterval] = []
        for _ in 0..<3 {
            for reuse in [false, true] {
                var loads = 0
                let inspect: @MainActor (Release.Asset) async throws -> VerifiedPackage = { asset in
                    loads += 1
                    try await Task.sleep(for: .milliseconds(asset.url == slow ? 90 : 20))
                    if asset.url == failing { throw URLError(.timedOut) }
                    return VerifiedPackage(bundleID: "com.example.fixture", version: "2.0", build: "3", assetURL: asset.url)
                }
                let batch = CheckPackageBatch(load: inspect)
                let start = Date()
                var outcomes: [Bool] = []
                for offset in stride(from: 0, to: records.count, by: 4) {
                    let slice = Array(records[offset..<min(offset + 4, records.count)])
                    let wave = await withTaskGroup(of: (Int, Bool).self, returning: [Bool].self) { group in
                        for (index, asset) in slice.enumerated() {
                            group.addTask {
                                let package: VerifiedPackage?
                                if reuse { package = try? await batch.read(asset) }
                                else { package = try? await inspect(asset) }
                                return (index, package?.bundleID == "com.example.fixture" && package?.build == "3")
                            }
                        }
                        var values = Array(repeating: false, count: slice.count)
                        for await (index, found) in group { values[index] = found }
                        return values
                    }
                    outcomes.append(contentsOf: wave)
                }
                let elapsed = Date().timeIntervalSince(start)
                XCTAssertEqual(outcomes, records.map { $0.url != failing })
                XCTAssertEqual(loads, reuse ? 6 : 25)
                if reuse { optimized.append(elapsed) } else { baseline.append(elapsed) }
            }
        }
        let before = baseline.sorted()[1]
        let after = optimized.sorted()[1]
        print("CHECK ALL METADATA FIXTURE: 25 records, 25 → 6 requests, median \(before)s → \(after)s")
        XCTAssertLessThan(after, before)
    }

    @MainActor
    func testBatchReusesSuccessfulAndFailedCatalogFetchesButNextBatchRetries() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/apps.json"))
        let failing = try XCTUnwrap(URL(string: "https://example.com/offline.json"))
        let app = makeApps(1)[0]
        var counts: [URL: Int] = [:]
        let load: @MainActor (URL) async throws -> [TrackedApp] = { url in
            counts[url, default: 0] += 1
            try await Task.sleep(for: .milliseconds(20))
            if url == failing { throw URLError(.timedOut) }
            return [app]
        }
        let batch = CheckCatalogBatch(load: load)
        async let first = batch.read(url)
        async let second = batch.read(url)
        let concurrent = try await (first, second)
        let later = try await batch.read(url)
        XCTAssertEqual([concurrent.0[0].id, concurrent.1[0].id, later[0].id], [app.id, app.id, app.id])
        for _ in 0..<2 {
            do {
                _ = try await batch.read(failing)
                XCTFail("The catalog should fail without a second request.")
            } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
        }
        XCTAssertEqual(counts[url], 1)
        XCTAssertEqual(counts[failing], 1)
        _ = try await CheckCatalogBatch(load: load).read(url)
        XCTAssertEqual(counts[url], 2)
    }
}

@MainActor
private final class QuietNotifications: NotificationDelivery {
    private static let allowed = NotificationAccess(authorization: .authorized, alerts: false,
                                                    notificationCenter: false, badges: false)
    func settings() async -> NotificationAccess { Self.allowed }
    func requestPermission() async throws {}
    func setBadgeCount(_ count: Int) async throws {}
    func postUpdate(_ update: UpdateNotice) async throws {}
    func postTest() async throws {}
}

private final class CheckResumeFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var counts: [String: Int] = [:]
    static var delay: TimeInterval = 0
    static var delayByRepo: [String: TimeInterval] = [:]
    private static var current = 0
    private static var peak = 0
    private var running = false
    private var stopped = false

    static var peakRequests: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    private func finishRequest() -> Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if running {
            running = false
            Self.current -= 1
        }
        return !stopped
    }

    static func requestCount(repo: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts["/repos/\(repo)/releases", default: 0]
    }

    static func reset() {
        lock.lock()
        counts.removeAll()
        delay = 0
        delayByRepo = [:]
        current = 0
        peak = 0
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, url.host == "api.github.com" else { return false }
        return url.path.hasPrefix("/repos/ipa-watch-fixture/resume-") && url.path.hasSuffix("/releases")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        Self.counts[url.path, default: 0] += 1
        let repo = url.path.split(separator: "/").dropFirst().dropLast().joined(separator: "/")
        let delay = Self.delayByRepo[repo] ?? Self.delay
        running = true
        Self.current += 1
        Self.peak = max(Self.peak, Self.current)
        Self.lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.finishRequest() else { return }
            let name = url.path.split(separator: "/").dropLast().last.map(String.init) ?? "resume-1"
            let payload = #"[{"tag_name":"2.0","html_url":"https://github.com/ipa-watch-fixture/\#(name)/releases/tag/2.0","draft":false,"prerelease":false,"assets":[]}]"#
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                 headerFields: ["Content-Type": "application/json"]) else {
                self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: Data(payload.utf8))
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        Self.lock.lock()
        stopped = true
        if running {
            running = false
            Self.current -= 1
        }
        Self.lock.unlock()
    }
}
