import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications

@main
struct IPAWatchApp: App {
    @StateObject private var store = WatchStore()
    @UIApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { WatchView(store: store) }
            .backgroundTask(.appRefresh(WatchStore.refreshID)) {
                await store.runBackgroundCheck()
            }
    }
}

final class WatchAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}

@MainActor
final class WatchStore: ObservableObject {
    static let refreshID = "org.ipawatch.app.refresh"
    @Published private(set) var apps: [TrackedApp] = []
    @Published private(set) var pending: Set<String> = []
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var hasToken = false
    @Published private(set) var blockedUntil: Date?
    @Published private(set) var checkingAll = false
    @Published private(set) var automatic = true
    @Published private(set) var notifications = false
    @Published private(set) var importing = false
    @Published private(set) var importCount: Int?
    @Published private(set) var importFailed = 0
    @Published var notice: String?
    private let storageKey = "ipa-watch-v1"
    private let resetKey = "ipa-watch-anonymous-reset"
    private let authenticatedResetKey = "ipa-watch-authenticated-reset"
    private let client = ReleaseClient()
    private let sources = SourceClient()
    private let websites = WebsiteClient()
    private var anonymousReset: Date?
    private var retryTask: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private var isActive = false
    private var lastPeriodic: Date?

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            do { apps = try JSONDecoder().decode([TrackedApp].self, from: data) }
            catch { notice = "storage" }
        }
        anonymousReset = UserDefaults.standard.object(forKey: resetKey) as? Date
        let token = GitHubToken.load()
        hasToken = token != nil
        client.setToken(token, anonymousReset: anonymousReset)
        if hasToken { client.blockedUntil = UserDefaults.standard.object(forKey: authenticatedResetKey) as? Date }
        blockedUntil = client.blockedUntil
        automatic = UserDefaults.standard.object(forKey: "ipa-watch-periodic") as? Bool ?? true
        notifications = UserDefaults.standard.bool(forKey: "ipa-watch-notifications")
        lastPeriodic = UserDefaults.standard.object(forKey: "ipa-watch-last-periodic") as? Date
        for index in apps.indices where apps[index].channel == nil {
            apps[index].channel = .stable
            if let latest = apps[index].latest, !ReleaseChannel.stable.matches(latest.tag) {
                apps[index].latest = nil
            }
            apps[index].feed = nil
            apps[index].retry = apps[index].latest == nil
        }
    }

    private func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(apps), forKey: storageKey) }
        catch { notice = "storage" }
    }

    func add(_ input: String, installed: String, channel: ReleaseChannel) -> String? {
        guard let repo = repository(input) else { notice = "invalid"; return nil }
        guard !apps.contains(where: { $0.repo == repo }) else { notice = "duplicate"; return nil }
        notice = nil
        apps.append(TrackedApp(repo: repo, installed: installed, latest: nil, channel: channel))
        save()
        return repo
    }

    func edit(_ id: String, installed: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].installed = installed
        save()
    }

    func remove(_ id: String) {
        apps.removeAll { $0.id == id }
        errors[id] = nil
        save()
        scheduleRetry()
    }

    func attachRepository(_ input: String, to id: String) -> String? {
        guard let repo = repository(input), let index = apps.firstIndex(where: { $0.id == id }) else {
            notice = "invalid"
            return nil
        }
        if let other = apps.firstIndex(where: { $0.id != id && $0.repo == repo }) {
            let imported = apps[index]
            if let currentBundle = apps[other].bundleId, currentBundle.lowercased() != imported.bundleId?.lowercased() {
                notice = "bundle-mismatch"
                return nil
            }
            let existingID = apps[other].id
            apps[other].name = imported.name ?? apps[other].name
            apps[other].bundleId = imported.bundleId
            apps[other].iconData = imported.iconData ?? apps[other].iconData
            apps[other].importedVersion = imported.importedVersion ?? apps[other].importedVersion
            if apps[other].installed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                apps[other].installed = imported.installed
            }
            apps.remove(at: index)
            notice = nil
            save()
            return existingID
        }
        apps[index].repo = repo
        apps[index].provider = .github
        notice = nil
        save()
        return id
    }

    func useImportedVersion(_ id: String) {
        guard let app = apps.first(where: { $0.id == id }), let version = app.importedVersion else { return }
        edit(id, installed: version)
    }

    func importRepositories(_ input: String) async {
        let repos = bulkRepositories(input).filter { repo in !apps.contains(where: { $0.repo == repo }) }
        guard !repos.isEmpty, repos.count <= 100 else { notice = "noImport"; return }
        apps.append(contentsOf: repos.map { TrackedApp(repo: $0, installed: "", latest: nil, channel: .stable) })
        finishImport(repos.count)
        await checkBatch(repos)
    }

    func importSourceURL(_ input: String) async {
        guard !importing, let url = publicURL(input.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            notice = "source-invalid"
            return
        }
        importing = true
        defer { importing = false }
        do { finishImport(mergeSource(try await sources.read(url))) }
        catch { notice = "source-unavailable" }
    }

    func addWebsite(_ input: String, installed: String, direct: Bool) -> String? {
        guard let url = publicURL(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            notice = "website-invalid"
            return nil
        }
        components.fragment = nil
        guard let canonical = components.url else { notice = "website-invalid"; return nil }
        let id = "website:" + canonical.absoluteString
        guard !apps.contains(where: { $0.id == id }) else { notice = "duplicate"; return nil }
        apps.append(TrackedApp(repo: "", installed: installed, latest: nil, channel: .stable, key: id,
                               provider: .website, name: canonical.host, sourceURL: canonical, websiteDirect: direct))
        notice = nil
        save()
        return id
    }

    func importFiles(_ urls: [URL], isIPA: Bool) async {
        guard !importing, !urls.isEmpty else { return }
        importing = true
        defer { importing = false }
        if !isIPA {
            do {
                let url = urls[0]
                let data = try await Task.detached {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                          size <= 8 * 1024 * 1024 else { throw ImportError.invalidSource }
                    return try Data(contentsOf: url)
                }.value
                finishImport(mergeSource(try sourceApps(data)))
            } catch { notice = "source-invalid" }
            return
        }
        var count = 0
        var failures = 0
        for url in urls {
            do {
                let metadata = try await Task.detached { try IPAMetadata.read(url) }.value
                mergeIPA(metadata)
                count += 1
            } catch { failures += 1 }
        }
        finishImport(count, failures: failures)
    }

    private func mergeSource(_ entries: [TrackedApp]) -> Int {
        for entry in entries {
            guard let index = apps.firstIndex(where: { $0.bundleId?.lowercased() == entry.bundleId?.lowercased() }) else {
                apps.append(entry)
                continue
            }
            apps[index].name = entry.name
            apps[index].iconURL = entry.iconURL ?? apps[index].iconURL
            if apps[index].kind != .github {
                apps[index].provider = .source
                apps[index].sourceURL = entry.sourceURL ?? apps[index].sourceURL
                apps[index].latest = entry.latest ?? apps[index].latest
            }
        }
        return entries.count
    }

    private func mergeIPA(_ metadata: IPAMetadata) {
        if let index = apps.firstIndex(where: { $0.bundleId?.lowercased() == metadata.bundleId.lowercased() }) {
            apps[index].name = metadata.name
            apps[index].importedVersion = metadata.version
            apps[index].iconData = metadata.icon ?? apps[index].iconData
        } else {
            apps.append(TrackedApp(repo: "", installed: "", latest: nil, channel: .stable,
                                   key: "ipa:" + metadata.bundleId.lowercased(), provider: .ipa,
                                   name: metadata.name, bundleId: metadata.bundleId,
                                   iconData: metadata.icon, importedVersion: metadata.version))
        }
    }

    private func finishImport(_ count: Int, failures: Int = 0) {
        notice = nil
        importCount = count
        importFailed = failures
        save()
    }

    func changeChannel(_ id: String, to channel: ReleaseChannel) async {
        guard !pending.contains(id), let index = apps.firstIndex(where: { $0.id == id }),
              apps[index].selectedChannel != channel else { return }
        apps[index].channel = channel
        apps[index].latest = nil
        apps[index].feed = nil
        apps[index].retry = false
        save()
        await check(id)
    }

    func setToken(_ token: String?) {
        guard pending.isEmpty else { return }
        guard GitHubToken.save(token) else { notice = "keychain"; return }
        notice = nil
        hasToken = token != nil
        client.setToken(token, anonymousReset: anonymousReset)
        UserDefaults.standard.removeObject(forKey: authenticatedResetKey)
        blockedUntil = client.blockedUntil
        errors.removeAll()
        scheduleRetry()
    }

    func check(_ id: String) async {
        guard let app = apps.first(where: { $0.id == id }), app.canCheck, pending.insert(id).inserted else { return }
        errors[id] = nil
        defer {
            pending.remove(id)
            scheduleRetry()
        }
        let result: ReleaseResult
        var sourceMetadata: TrackedApp?
        var websiteMetadata: WebsiteRelease?
        var websiteUnavailable = false
        if let url = app.sourceURL, app.kind == .website {
            do { websiteMetadata = try await websites.check(url, direct: app.websiteDirect == true) }
            catch { websiteUnavailable = true }
            result = ReleaseResult()
        } else if let url = app.sourceURL, app.kind == .source {
            do {
                sourceMetadata = try await sources.read(url).first { $0.bundleId?.lowercased() == app.bundleId?.lowercased() }
                if let entry = sourceMetadata, let release = entry.latest { result = ReleaseResult(release: release) }
                else { result = ReleaseResult(warning: .missing) }
            } catch { result = ReleaseResult(warning: .failed) }
        } else {
            result = await client.check(app.repo, cached: app.latest, feed: app.feed, channel: app.selectedChannel)
        }
        blockedUntil = client.blockedUntil
        if hasToken {
            UserDefaults.standard.set(blockedUntil, forKey: authenticatedResetKey)
        } else {
            anonymousReset = blockedUntil
            UserDefaults.standard.set(anonymousReset, forKey: resetKey)
        }
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if let sourceMetadata {
            apps[index].name = sourceMetadata.name
            apps[index].iconURL = sourceMetadata.iconURL
        }
        if let site = websiteMetadata, let sourceURL = app.sourceURL {
            apps[index].name = site.name ?? apps[index].name
            apps[index].iconURL = site.iconURL ?? apps[index].iconURL
            apps[index].bundleId = site.bundleID ?? apps[index].bundleId
            apps[index].websiteAsset = site.asset
            apps[index].websiteChecked = site.checked
            apps[index].latest = site.version.map {
                Release(tag: $0, url: sourceURL, assets: site.asset.map { [$0] } ?? [], checked: site.checked)
            }
        }
        if let release = result.release {
            apps[index].latest = release
            apps[index].feed = nil
        }
        if let feed = result.feed { apps[index].feed = feed }
        if let found = result.release ?? result.feed, apps[index].name == nil, app.kind == .github,
           found.url.pathComponents.count > 2 {
            apps[index].name = found.url.pathComponents[2]
                .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
        }
        errors[id] = websiteUnavailable ? "website-unavailable" : result.warning?.rawValue
        apps[index].retry = result.warning == .limited
        save()
    }

    func checkAll() async {
        await checkBatch(apps.map(\.id))
    }

    func setActive(_ active: Bool) {
        isActive = active
        scheduleRetry()
        schedulePeriodic()
        if active {
            Task { await scheduleBackground() }
        }
    }

    private func checkBatch(_ ids: [String]) async {
        guard !checkingAll else { return }
        checkingAll = true
        for id in ids {
            if Task.isCancelled { break }
            await check(id)
        }
        checkingAll = false
        scheduleRetry()
    }

    func setAutomatic(_ enabled: Bool) {
        automatic = enabled
        UserDefaults.standard.set(enabled, forKey: "ipa-watch-periodic")
        schedulePeriodic()
        if enabled { Task { await scheduleBackground() } }
        else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID) }
    }

    func setNotifications(_ enabled: Bool) async {
        if enabled {
            notifications = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
            if !notifications { notice = "notificationsDenied" }
        } else { notifications = false }
        UserDefaults.standard.set(notifications, forKey: "ipa-watch-notifications")
    }

    private func schedulePeriodic() {
        periodicTask?.cancel()
        periodicTask = nil
        guard isActive, automatic else { return }
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.performPeriodic()
                do { try await Task.sleep(for: .seconds(60)) }
                catch { return }
            }
        }
    }

    private func performPeriodic() async {
        guard automatic, !checkingAll, pending.isEmpty, apps.contains(where: \.canCheck),
              lastPeriodic.map({ Date().timeIntervalSince($0) >= 1800 }) ?? true else { return }
        lastPeriodic = .now
        UserDefaults.standard.set(lastPeriodic, forKey: "ipa-watch-last-periodic")
        await checkAll()
        guard notifications, !Task.isCancelled else { return }
        let updates = apps.filter { $0.hasUpdate && $0.lastNotified != $0.release?.tag }
        guard !updates.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = String(format: NSLocalizedString("Updates (%lld)", comment: ""), Int64(updates.count))
        content.body = updates.prefix(3).map(\.displayName).joined(separator: ", ")
        content.sound = .default
        let request = UNNotificationRequest(identifier: "ipa-watch-new-updates", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
            for app in updates {
                if let index = apps.firstIndex(where: { $0.id == app.id }) {
                    apps[index].lastNotified = app.release?.tag
                }
            }
            save()
        } catch {}
    }

    func runBackgroundCheck() async {
        await scheduleBackground()
        await performPeriodic()
    }

    private func scheduleBackground() async {
        guard automatic else { return }
        let requests: [BGTaskRequest] = await withCheckedContinuation { continuation in
            BGTaskScheduler.shared.getPendingTaskRequests { continuation.resume(returning: $0) }
        }
        guard automatic, !requests.contains(where: { $0.identifier == Self.refreshID }) else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date().addingTimeInterval(1800)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = nil
        guard isActive, pending.isEmpty, !checkingAll else { return }
        if let reset = blockedUntil, reset <= .now {
            blockedUntil = nil
            client.blockedUntil = nil
            if !hasToken { anonymousReset = nil }
            UserDefaults.standard.removeObject(forKey: hasToken ? authenticatedResetKey : resetKey)
        }
        let retryIDs = apps.filter { $0.retry == true }.map(\.id)
        guard blockedUntil != nil || !retryIDs.isEmpty else { return }
        let reset = blockedUntil
        retryTask = Task { [weak self] in
            if let reset {
                while reset > .now {
                    do { try await Task.sleep(for: .seconds(max(0, min(reset.timeIntervalSinceNow, 3600)))) }
                    catch { return }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            guard self.isActive, self.pending.isEmpty, !self.checkingAll else { return }
            if retryIDs.isEmpty { self.scheduleRetry() }
            else { await self.checkBatch(retryIDs) }
        }
    }
}
