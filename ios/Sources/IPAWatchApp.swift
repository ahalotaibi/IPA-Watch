import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications

@main
struct IPAWatchApp: App {
    @StateObject private var store = Self.makeStore()
    @AppStorage(WatchLanguage.preference) private var languageChoice = ""

    @MainActor
    private static func makeStore() -> WatchStore {
        #if DEBUG
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--test-inline-catalog"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-inline-catalog." + ProcessInfo.processInfo.arguments[index + 1]) {
            let source = URL(string: "https://example.org/inline-catalog.json")!
            let apps = (1...2).map { number in
                TrackedApp(repo: "", installed: "", latest: nil, key: "inline-catalog-\(number)",
                           provider: .source, name: "Catalog Example \(number)", bundleId: "org.ipawatch.example\(number)",
                           sourceURL: source, monitorUpdates: false, catalogID: "inline-catalog", catalogLabel: "Example Source")
            }
            defaults.set(try? JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
            defaults.set(false, forKey: "ipa-watch-periodic")
            return WatchStore(defaults: defaults)
        }
        if ProcessInfo.processInfo.arguments.contains("--test-reset-folders") {
            UserDefaults.standard.removeObject(forKey: "ipa-watch-app-folders")
        }
        if ProcessInfo.processInfo.arguments.contains("--test-duplicate-folders") {
            // Build 42 could leave the same app in two folders. Seed that shape so
            // UI tests can prove a save preserves it until the user unchecks it.
            let folders = """
            [{"id":"11111111-1111-1111-1111-111111111111","name":"Tools","appIDs":["ipa-watch-fixture/sidestore"]},\
            {"id":"22222222-2222-2222-2222-222222222222","name":"Car","appIDs":["ipa-watch-fixture/sidestore","ipa-watch-fixture/itorrent"]}]
            """
            UserDefaults.standard.set(Data(folders.utf8), forKey: "ipa-watch-app-folders")
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--test-featured-keyreach"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-featured-keyreach." + ProcessInfo.processInfo.arguments[index + 1]) {
            defaults.set(false, forKey: "ipa-watch-periodic")
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [UpdateFixtureProtocol.self]
            let fixtureSession = URLSession(configuration: configuration)
            return WatchStore(defaults: defaults, releaseClient: ReleaseClient(session: fixtureSession),
                              websiteClient: WebsiteClient(session: fixtureSession))
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--test-check-motion"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-check-motion." + ProcessInfo.processInfo.arguments[index + 1]) {
            defaults.set(false, forKey: "ipa-watch-periodic")
            let app = TrackedApp(repo: "ahalotaibi/KeyReach-Releases", installed: "1.0", latest: nil,
                                 channel: .stable, name: "KeyReach", bundleId: "dev.keyreach.beta",
                                 monitorUpdates: true)
            defaults.set(try? JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [UpdateFixtureProtocol.self]
            let fixtureSession = URLSession(configuration: configuration)
            return WatchStore(defaults: defaults, releaseClient: ReleaseClient(session: fixtureSession),
                              websiteClient: WebsiteClient(session: fixtureSession))
        }
        if ProcessInfo.processInfo.arguments.contains("--test-badge") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [UpdateFixtureProtocol.self]
            return WatchStore(defaults: launchDefaults(), releaseClient: ReleaseClient(session: URLSession(configuration: configuration)))
        }
        if ProcessInfo.processInfo.arguments.contains("--test-folder-apps"),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-folder-apps") {
            if defaults.data(forKey: "ipa-watch-v1") == nil {
                let apps = [
                    TrackedApp(repo: "ipa-watch-fixture/sidestore", installed: "2.0", latest: nil,
                               channel: .stable, name: "SideStore", installedBuild: "1", monitorUpdates: false),
                    TrackedApp(repo: "ipa-watch-fixture/itorrent", installed: "1.0", latest: nil,
                               channel: .stable, name: "iTorrent", installedBuild: "2", monitorUpdates: false)
                ]
                defaults.set(try? JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
                defaults.set(false, forKey: "ipa-watch-periodic")
            }
            return WatchStore(defaults: defaults)
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--test-check-resume"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-check-resume." + ProcessInfo.processInfo.arguments[index + 1]) {
            if defaults.data(forKey: "ipa-watch-v1") == nil {
                let includeUnverified = ProcessInfo.processInfo.arguments.contains("--test-check-unverified")
                let apps = (1...21).map { number in
                    TrackedApp(repo: "ipa-watch-fixture/resume-\(number)",
                               installed: includeUnverified && number <= 2 ? "1.0.1" : "1.0", latest: nil,
                               channel: .stable, name: "Resume \(number)", monitorUpdates: true)
                }
                defaults.set(try? JSONEncoder().encode(apps), forKey: "ipa-watch-v1")
            }
            defaults.set(false, forKey: "ipa-watch-periodic")
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CheckResumeFixtureProtocol.self, UpdateFixtureProtocol.self]
            let fixtureSession = URLSession(configuration: configuration)
            return WatchStore(defaults: defaults, releaseClient: ReleaseClient(session: fixtureSession),
                              websiteClient: WebsiteClient(session: fixtureSession))
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--test-version-editor"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-version-editor." + ProcessInfo.processInfo.arguments[index + 1]) {
            if ProcessInfo.processInfo.environment["IPAWATCH_SOURCE_FIXTURE"] != nil {
                let current = URL(string: "https://example.org/repo.lite.json")!
                let id = "source-fixture-wallpapers"
                let original = TrackedApp(repo: "", installed: "2.8.4",
                                          latest: Release(tag: "2.8.4", url: current, assets: []),
                                          key: id, provider: .source, name: "Wallpapers", bundleId: "com.ispazio.Wallpapers-Central",
                                          sourceURL: current, monitorUpdates: false, trackedExplicit: true)
                defaults.set(try? JSONEncoder().encode([original]), forKey: "ipa-watch-v1")
                defaults.set(false, forKey: "ipa-watch-periodic")
                let store = WatchStore(defaults: defaults)
                store.seedSourcePickerTest(id: id)
                return store
            }
            if defaults.data(forKey: "ipa-watch-v1") == nil {
                let app = TrackedApp(repo: "ipa-watch-fixture/test-app", installed: "1.3.5", latest: nil,
                                     channel: .beta, name: "Version Test", installedBuild: "7", monitorUpdates: false)
                defaults.set(try? JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
                defaults.set(false, forKey: "ipa-watch-periodic")
            }
            return WatchStore(defaults: defaults)
        }
        #endif
        return WatchStore(allowsContinuedCheck: true)
    }

    private static func launchDefaults() -> UserDefaults {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--test-badge"),
           let defaults = UserDefaults(suiteName: "org.ipawatch.test-badge"),
           let url = URL(string: "https://example.com/update") {
            defaults.set(false, forKey: "ipa-watch-periodic")
            defaults.set(true, forKey: "ipa-watch-notifications")
            let installFixture = ProcessInfo.processInfo.arguments.contains("--test-install-confirmation")
            let latest = installFixture || ProcessInfo.processInfo.arguments.contains("--test-compact-cards") ? "2.0" : "1.0"
            var release = Release(tag: latest, url: url, assets: [], checked: .now, channel: .stable)
            if installFixture, let fixtureAsset = URL(string: "https://example.invalid/Fixture.ipa") {
                release.assets = [Release.Asset(name: "Fixture.ipa", url: fixtureAsset)]
                release.verifiedPackage = VerifiedPackage(bundleID: "dev.ipawatch.fixture",
                                                          version: "2.0", build: "20", assetURL: fixtureAsset)
            }
            let app = TrackedApp(repo: "ipa-watch-fixture/test-app", installed: "1.0",
                                 latest: release, channel: .stable, provider: .github, name: "Badge Test")
            defaults.set(try? JSONEncoder().encode([app]), forKey: "ipa-watch-v1")
            return defaults
        }
        #endif
        return .standard
    }

    @UIApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate

    var body: some Scene {
        let language = WatchLanguage.resolve(languageChoice)
        WindowGroup {
            WatchView(store: store)
                .environment(\.locale, Locale(identifier: language.rawValue))
                .environment(\.layoutDirection, language.rightToLeft ? .rightToLeft : .leftToRight)
                .onReceive(appDelegate.$selectedUpdate) { id in
                    if let id { store.openUpdate(id) }
                }
        }
            .backgroundTask(.appRefresh(WatchStore.refreshID)) {
                await store.runBackgroundCheck()
            }
    }
}

@MainActor
final class WatchAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @Published private(set) var selectedUpdate: String?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        selectedUpdate = response.notification.request.content.userInfo["updateAppID"] as? String
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == BackgroundIPADownloads.sessionIdentifier else {
            completionHandler()
            return
        }
        BackgroundIPADownloads.shared.receiveBackgroundEvents(completionHandler)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        let identifier = notification.request.identifier
        await MainActor.run {
            if identifier == SystemNotificationDelivery.testID {
                NotificationCenter.default.post(name: SystemNotificationDelivery.testDelivered, object: nil)
            } else if notification.request.content.userInfo["updateAppID"] != nil {
                NotificationCenter.default.post(name: SystemNotificationDelivery.updateDelivered,
                                                object: notification.request.content.title)
            }
        }
        return [.banner, .list, .sound]
    }
}

@MainActor
struct CheckBackgroundExecution {
    var begin: (@escaping () -> Void) -> UIBackgroundTaskIdentifier
    var end: (UIBackgroundTaskIdentifier) -> Void

    static let system = CheckBackgroundExecution(
        begin: { UIApplication.shared.beginBackgroundTask(withName: "IPA Watch Check All", expirationHandler: $0) },
        end: { UIApplication.shared.endBackgroundTask($0) }
    )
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
    struct CheckProgress {
        let total: Int
        var completed = 0
        var checkedIDs: [String] = []
        var skippedIDs: [String] = []
        var active = true
        var catalogTotal = 0
        var catalogsCompleted = 0
        var catalogsFailed = 0
        var overallCompleted: Int { completed + catalogsCompleted }
        var overallTotal: Int { total + catalogTotal }
    }

    /// A check queue that survives backgrounding and relaunches. Completed IDs
    /// are never requested again; an interrupted run resumes at the first app
    /// that did not finish.
    struct CheckSession: Codable, Equatable {
        var orderedIDs: [String]
        var completedIDs: [String] = []
        var checkedIDs: [String] = []
        var skippedIDs: [String] = []
        var refresh = false
        var userInitiated: Bool? = nil
        var startedAt = Date()
        var finishedAt: Date?
        // Optional for compatibility with queues persisted by earlier builds.
        var catalogURLs: [URL]? = nil
        var completedCatalogURLs: [URL]? = nil
        var failedCatalogURLs: [URL]? = nil

        var remainingCatalogURLs: [URL] {
            let completed = Set(completedCatalogURLs ?? [])
            return (catalogURLs ?? []).filter { !completed.contains($0) }
        }

        var remainingIDs: [String] { orderedIDs.filter { !completedIDs.contains($0) } }
        var isComplete: Bool { remainingIDs.isEmpty && remainingCatalogURLs.isEmpty }
        var progress: CheckProgress {
            CheckProgress(total: orderedIDs.count, completed: completedIDs.count,
                          checkedIDs: checkedIDs, skippedIDs: skippedIDs, active: !isComplete,
                          catalogTotal: catalogURLs?.count ?? 0, catalogsCompleted: completedCatalogURLs?.count ?? 0,
                          catalogsFailed: failedCatalogURLs?.count ?? 0)
        }
    }

    /// A catalog waiting for confirmation on the Add Source sheet. Its apps are
    /// saved as source entries only; none of them are tracked automatically.
    struct CatalogPreview: Identifiable {
        let id: String
        let name: String
        let count: Int
        let entries: [TrackedApp]
    }

    struct SourceBatchFailure: Identifiable {
        let url: String
        let reason: String
        var id: String { url }
    }

    struct SourceBatchReport {
        let saved: Int
        let skipped: Int
        let failures: [SourceBatchFailure]
    }

    @Published private(set) var deliveredUpdateName: String?
    @Published private(set) var checkProgress: CheckProgress?
    private var checkSession: CheckSession?
    #if DEBUG
    var checkFixtureCompletion: String {
        guard ProcessInfo.processInfo.arguments.contains("--test-check-resume"),
              let ended = checkSession?.finishedAt else { return "" }
        return String(ended.timeIntervalSince1970)
    }
    #endif
    @Published private(set) var lastSuccessfulCheck: Date?
    @Published private(set) var testingToken = false
    @Published private(set) var tokenQuota: ReleaseClient.TokenQuota?
    @Published private(set) var tokenTestError: String?
    @Published private(set) var updateDestination: String?
    @Published private(set) var notifications = false
    @Published private(set) var homeScreenBadge = true
    @Published private(set) var notificationAccess = NotificationAccess.undetermined
    @Published private(set) var notificationActionInProgress = false
    @Published private(set) var testNotificationStatus: String?
    @Published private(set) var inventoryPreview: [InstalledAppRecord]?
    @Published private(set) var sourcePreview: [TrackedApp]?
    @Published private(set) var catalogPreview: CatalogPreview?
    @Published private(set) var sourceBatchReport: SourceBatchReport?
    @Published private(set) var sourceBatchBusy = false
    @Published private(set) var sourceSuggestions: [String: [DiscoveryCandidate]] = [:]
    @Published private(set) var rejectedSourceLinks: [String: [String: String]] = [:]
    private static let rejectedSourceLinksKey = "ipa-watch-rejected-source-links"
    @Published private(set) var findingSources = Set<String>()
    @Published private(set) var importing = false
    @Published private(set) var importCount: Int?
    @Published private(set) var importFailed = 0
    @Published var notice: String?
    private let storageKey = "ipa-watch-v1"
    private let checkSessionKey = "ipa-watch-check-session"
    private let resetKey = "ipa-watch-anonymous-reset"
    private let authenticatedResetKey = "ipa-watch-authenticated-reset"
    private let defaults: UserDefaults
    private let notificationDelivery: NotificationDelivery
    private let client: ReleaseClient
    private let discovery: SourceDiscovery
    private let sources = SourceClient()
    private let showcaseClient = AppShowcaseClient()
    private let catalogLoader: (@MainActor (URL, Bool) async throws -> [TrackedApp])?
    private let websites: WebsiteClient
    private var anonymousReset: Date?
    private var retryTask: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private var isActive = false
    private let checkBackground: CheckBackgroundExecution
    private let allowsContinuedCheck: Bool
    private var continuedCheckID: UUID?
    private var backgroundCheckID: UIBackgroundTaskIdentifier = .invalid
    private var manualCheck: Task<Bool, Never>?
    private var lastPeriodic: Date?
    private var notificationTask: Task<Void, Never>?
    private var queuedAlerts = Set<String>()
    private var notificationSyncNeeded = false
    @Published private(set) var lastBadge: Int?
    private var badgeTask: Task<Void, Never>?
    private var backgroundSubmissionPending = false

    var updateCount: Int { apps.filter(\.hasUpdate).count }

    init(defaults: UserDefaults = .standard, notificationDelivery: NotificationDelivery? = nil,
         releaseClient: ReleaseClient? = nil, checkBackground: CheckBackgroundExecution? = nil,
         websiteClient: WebsiteClient? = nil,
         catalogLoader: (@MainActor (URL, Bool) async throws -> [TrackedApp])? = nil,
         allowsContinuedCheck: Bool = false) {
        self.catalogLoader = catalogLoader
        self.allowsContinuedCheck = allowsContinuedCheck && checkBackground == nil
        self.websites = websiteClient ?? WebsiteClient()
        self.checkBackground = checkBackground ?? .system
        self.defaults = defaults
        self.rejectedSourceLinks = defaults.object(forKey: Self.rejectedSourceLinksKey) as? [String: [String: String]] ?? [:]
        self.client = releaseClient ?? ReleaseClient()
        self.discovery = SourceDiscovery(defaults: defaults)
        self.notificationDelivery = notificationDelivery ?? SystemNotificationDelivery()
        if let data = defaults.data(forKey: storageKey) {
            do { apps = try JSONDecoder().decode([TrackedApp].self, from: data) }
            catch { notice = "storage" }
        }
        anonymousReset = defaults.object(forKey: resetKey) as? Date
        let token = GitHubToken.load()
        hasToken = token != nil
        client.setToken(token, anonymousReset: anonymousReset)
        if hasToken { client.blockedUntil = defaults.object(forKey: authenticatedResetKey) as? Date }
        blockedUntil = client.blockedUntil
        automatic = defaults.object(forKey: "ipa-watch-periodic") as? Bool ?? true
        notifications = defaults.bool(forKey: "ipa-watch-notifications")
        homeScreenBadge = defaults.object(forKey: "ipa-watch-home-screen-badge") as? Bool ?? true
        lastPeriodic = defaults.object(forKey: "ipa-watch-last-periodic") as? Date
        lastSuccessfulCheck = (defaults.object(forKey: "ipa-watch-last-success") as? Date) ??
            apps.compactMap { $0.release?.checked }.max()
        if let data = defaults.data(forKey: checkSessionKey),
           let session = try? JSONDecoder().decode(CheckSession.self, from: data) {
            checkSession = session
            checkProgress = session.progress
        }
        for index in apps.indices where apps[index].channel == nil {
            apps[index].channel = .stable
            if let latest = apps[index].latest, !ReleaseChannel.stable.matches(latest.tag) {
                apps[index].latest = nil
            }
            apps[index].feed = nil
            apps[index].retry = apps[index].latest == nil
        }
        var changed = false
        for index in apps.indices {
            if apps[index].normalizeInstalled() { changed = true }
        }
        if changed { save(syncBadge: false) }
    }

    private func save(syncBadge: Bool = true) {
        do { defaults.set(try JSONEncoder().encode(apps), forKey: storageKey) }
        catch { notice = "storage" }
        if syncBadge { syncNotifications() }
    }

    func add(_ input: String, installed: String, channel: ReleaseChannel, name: String? = nil) -> String? {
        guard let repo = repository(input) else { notice = "invalid"; return nil }
        guard !apps.contains(where: { $0.repo == repo }) else { notice = "duplicate"; return nil }
        notice = nil
        var app = TrackedApp(repo: repo, installed: installed, latest: nil, channel: channel, name: name)
        app.normalizeInstalled()
        apps.append(app)
        save()
        Task { await scheduleBackground() }
        return repo
    }

    func showcaseMetadata(_ app: TrackedApp) async -> AppShowcase? {
        if let media = app.showcase { return media }
        if app.kind == .github, let repo = repository(app.repo) {
            if let verified = PublisherShowcase.lookup(app) { return verified }
            return await showcaseClient.github(repo)
        }
        guard let url = app.sourceURL else { return nil }
        if isAppStoreURL(url) { return await websites.appStoreShowcase(url, bundleID: app.bundleId) }
        guard let variant = app.catalogVariant else { return nil }
        let label = app.sourceEntryName ?? app.displayName
        let match = app.bundleId.map { sourceVariant($0, label) } ?? variant
        let entries = try? await sources.read(url)
        return entries?.first { $0.catalogVariant == match }?.showcase
    }

    func searchNewApps(_ query: String) async -> [DiscoveryCandidate] {
        let draft = TrackedApp(repo: "", installed: "", latest: nil, name: query)
        return await discovery.find(draft, items: [], catalogs: sources, websites: websites, releases: client)
            .filter { $0.repo != nil && $0.bundleID != nil && $0.release != nil }
    }

    func searchAppsWithAI(_ query: String, route: PersonalAIRoute) async throws -> [DiscoveryCandidate] {
        let draft = TrackedApp(repo: "", installed: "", latest: nil, name: query)
        return try await discovery.findWithAI(draft, items: apps, catalogs: sources, websites: websites,
                                             releases: client, confirmedRoute: route, appSearch: true)
    }

    func trackSearchResult(_ candidate: DiscoveryCandidate, installed: String) -> String? {
        guard let repo = candidate.repo, repository(candidate.url.absoluteString) == repo,
              let bundle = candidate.bundleID, candidate.release != nil else { return nil }
        let variant = sourceVariant(bundle, candidate.name)
        guard !apps.contains(where: { $0.inMyApps && $0.catalogVariant == variant }) else {
            notice = "already-tracked"
            return nil
        }
        guard let id = add(repo, installed: installed, channel: .stable, name: candidate.name),
              let index = apps.firstIndex(where: { $0.id == id }) else { return nil }
        apps[index].bundleId = bundle
        apps[index].sourceAddedBundleID = true
        apps[index].sourceIconURL = candidate.iconURL
        apps[index].iconData = candidate.iconData
        apps[index].developerName = candidate.developer
        save()
        return id
    }

    func saveInstalledVersion(_ id: String, version: String, build: String,
                              tweak: String, tweakBuild: String) -> String? {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return "version-save-missing" }
        let version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let tweak = tweak.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = build.trimmingCharacters(in: .whitespacesAndNewlines)
        let tweakBuild = tweakBuild.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (version.isEmpty || VersionParts(version) != nil),
              (!apps[index].tracksTweak || tweak.isEmpty || VersionParts(tweak) != nil) else { return "version-save-invalid" }
        guard (build.isEmpty || buildNumber(build) != nil && !version.isEmpty),
              (!apps[index].tracksTweak || tweakBuild.isEmpty || buildNumber(tweakBuild) != nil && !tweak.isEmpty)
        else { return "version-save-invalid-build" }

        var updated = apps
        if (VersionParts(updated[index].installed)?.version ?? updated[index].installed) != (VersionParts(version)?.version ?? version) ||
            updated[index].installedBuild != (buildNumber(build) ?? VersionParts(version)?.build) {
            updated[index].installedCommit = nil
            updated[index].installedRollingFingerprint = nil
        }
        updated[index].installed = version
        updated[index].installedBuild = buildNumber(build)
        if updated[index].tracksTweak {
            updated[index].installedTweak = tweak.isEmpty ? nil : tweak
            updated[index].installedTweakBuild = buildNumber(tweakBuild)
        }
        updated[index].normalizeInstalled()
        do {
            let data = try JSONEncoder().encode(updated)
            defaults.set(data, forKey: storageKey)
            apps = updated
            syncNotifications()
            return nil
        } catch {
            return "storage"
        }
    }

    func edit(_ id: String, installed: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if (VersionParts(apps[index].installed)?.version ?? apps[index].installed) !=
            (VersionParts(installed)?.version ?? installed) {
            apps[index].installedBuild = nil
            apps[index].installedCommit = nil
            apps[index].installedRollingFingerprint = nil
        }
        apps[index].installed = installed
        if let build = VersionParts(installed)?.build { apps[index].installedBuild = build }
        apps[index].normalizeInstalled()
        save()
    }

    func editTweak(_ id: String, version: String? = nil, build: String? = nil) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if let version {
            if (VersionParts(apps[index].installedTweak ?? "")?.version ?? apps[index].installedTweak ?? "") !=
                (VersionParts(version)?.version ?? version) { apps[index].installedTweakBuild = nil }
            apps[index].installedTweak = version.isEmpty ? nil : version
            if let embedded = VersionParts(version)?.build { apps[index].installedTweakBuild = embedded }
        }
        if let build { apps[index].installedTweakBuild = buildNumber(build) }
        apps[index].normalizeInstalled()
        save()
    }

    func remove(_ id: String) {
        guard !pending.contains(id), let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if let entry = apps[index].untrackedCatalogEntry {
            apps[index] = entry
        } else {
            apps.remove(at: index)
        }
        errors[id] = nil
        sourceSuggestions[id] = nil
        save()
        if !apps.contains(where: \.monitorsUpdates) {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
        }
        scheduleRetry()
    }

    func resetTrackedApps() {
        guard pending.isEmpty, !checkingAll, !importing else { return }
        let removed = Set(apps.filter(\.inMyApps).map(\.id))
        apps = apps.compactMap { app in
            guard removed.contains(app.id) else { return app }
            return app.untrackedCatalogEntry
        }
        for id in removed {
            errors[id] = nil
            sourceSuggestions[id] = nil
        }
        checkProgress = nil
        checkSession = nil
        defaults.removeObject(forKey: checkSessionKey)
        save()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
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
            apps[other].importedBuild = imported.importedBuild ?? apps[other].importedBuild
            if apps[other].installed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                apps[other].installed = imported.installed
                apps[other].installedBuild = imported.installedBuild
                apps[other].installedTweak = imported.installedTweak ?? apps[other].installedTweak
                apps[other].installedTweakBuild = imported.installedTweakBuild ?? apps[other].installedTweakBuild
                apps[other].installationConfirmed = imported.installationConfirmed ?? apps[other].installationConfirmed
            }
            apps.remove(at: index)
            notice = nil
            save()
            return existingID
        }
        apps[index].repo = repo
        if apps[index].repo == "faroukbmiled/ryukgram" { apps[index].versionLayout = "split" }
        apps[index].provider = .github
        notice = nil
        save()
        Task { await scheduleBackground() }
        return id
    }

    func useImportedVersion(_ id: String) {
        guard let app = apps.first(where: { $0.id == id }), app.canUseImportedVersion,
              let version = app.importedVersion else { return }
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].installed = version
        apps[index].installedBuild = app.importedBuild
        apps[index].installedCommit = app.importedCommit
        apps[index].installedRollingFingerprint = nil
        apps[index].normalizeInstalled()
        apps[index].installationConfirmed = true
        save()
    }

    struct PendingInstall: Codable {
        let appID: String
        let version: String
        let label: String
    }

    func selectIPA(_ name: String, for id: String) async {
        guard let index = apps.firstIndex(where: { $0.id == id }),
              !pending.contains(id),
              apps[index].release?.assets.contains(where: { $0.name == name }) == true else { return }
        apps[index].preferredIPAName = name
        save()
        await check(id, refresh: true)
    }

    func ignoreIPAReview(_ id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }),
              let reason = errors[id], let key = apps[index].ipaReviewKey(reason) else { return }
        apps[index].ignoredIPAReview = key
        save()
    }

    func showsReview(_ app: TrackedApp) -> Bool {
        guard let error = errors[app.id] else { return false }
        return app.ipaReviewKey(error).map { $0 != app.ignoredIPAReview } ?? true
    }

    func checkReviewReason(_ app: TrackedApp) -> String? {
        if let error = errors[app.id] { return showsReview(app) ? error : nil }
        guard !app.installedVersionLabel.isEmpty else { return "installed-unknown" }
        guard let release = app.release else { return "unchecked-card" }
        if app.kind == .github, release.rolling == nil, release.verifiedPackage == nil {
            return "ipa-package-unverified"
        }
        if app.isAppStoreSource && !app.comparesOfficialVersion { return "app-store-reference" }
        switch app.comparison(with: release) {
        case .current, .update, .ahead: return nil
        case .buildUnverified: return nil // A matching version with incomplete build metadata is informational.
        case .nightlyUnverified: return "nightlyUnverified"
        case .unknown: return "comparison-unavailable"
        }
    }

    // Only inspect packages advertised by the app's existing sources. Never
    // assume a remote build is the installed build or change tracking here.
    func discoverInstalledVersionChoices(_ id: String) async -> [InstalledVersionChoice] {
        guard let app = apps.first(where: { $0.id == id }),
              let expected = app.bundleId ?? app.importedBundleId ?? app.release?.verifiedPackage?.bundleID,
              !app.isAppStoreSource else { return [] }
        let releases = [app.feed, app.latest].compactMap { $0 }
        let verified = releases.compactMap(\.verifiedPackage)
        let assets = releases.flatMap(\.assets) + (app.websiteAsset.map { [$0] } ?? [])
        var seenURLs = Set<URL>()
        var seenVersions = Set<String>()
        var choices: [InstalledVersionChoice] = []
        let advertised = assets.filter { isAppIPA($0.name) && publicURL($0.url.absoluteString) != nil }
        let cached = verified.map { package in
            Release.Asset(name: package.assetURL.lastPathComponent, url: package.assetURL)
        }.filter { publicURL($0.url.absoluteString) != nil }
        for asset in (cached + advertised).filter({ seenURLs.insert($0.url).inserted }).prefix(6) {
            guard !Task.isCancelled else { return [] }
            let package: VerifiedPackage?
            if let known = verified.first(where: { $0.assetURL == asset.url }) {
                package = known
            } else {
                package = try? await websites.verifyPackage(asset)
            }
            guard let package, let choice = InstalledVersionChoice(package: package, expectedBundle: expected,
                                                                    assetName: asset.name),
                  seenVersions.insert(choice.id).inserted else { continue }
            choices.append(choice)
        }
        return choices
    }

    func verifyInstallPackage(_ asset: Release.Asset, for id: String) async -> VerifiedPackage? {
        guard let app = apps.first(where: { $0.id == id }),
              let metadata = try? await websites.verifyPackage(asset),
              let bundle = app.bundleId ?? app.release?.verifiedPackage?.bundleID,
              bundle.caseInsensitiveCompare(metadata.bundleID) == .orderedSame else { return nil }
        return metadata
    }

    func verifyDownloadedPackage(_ file: URL, asset: Release.Asset, for id: String) async -> VerifiedPackage? {
        guard let app = apps.first(where: { $0.id == id }),
              let bundle = app.bundleId ?? app.release?.verifiedPackage?.bundleID else { return nil }
        let metadata = await Task.detached { try? IPAMetadata.read(file) }.value
        guard let metadata, let version = metadata.version, let build = metadata.build,
              bundle.caseInsensitiveCompare(metadata.bundleId) == .orderedSame else { return nil }
        if let index = apps.firstIndex(where: { $0.id == id }), apps[index].iconData == nil, apps[index].iconURL == nil,
           apps[index].sourceIconURL == nil, let icon = metadata.icon {
            apps[index].iconData = icon
            save()
        }
        return VerifiedPackage(bundleID: metadata.bundleId, version: version, build: build, assetURL: asset.url)
    }

    func recordVerifiedInstallation(_ package: VerifiedPackage, for id: String) {
        guard let release = apps.first(where: { $0.id == id })?.release else { return }
        var verified = release
        verified.verifiedPackage = package
        recordVersionForInstallation(release.tag, for: id, snapshot: verified, promptOnReturn: true)
    }

    func recordVersionForInstallation(_ version: String?, for id: String, snapshot: Release? = nil,
                                      promptOnReturn: Bool = false) {
        guard let version, let index = apps.firstIndex(where: { $0.id == id }) else { return }
        let candidate = snapshot ?? apps[index].release
        apps[index].downloadedPackageVerified = candidate?.verifiedPackage != nil
        apps[index].downloadedVersion = version
        apps[index].downloadedRolling = nil
        if let release = candidate, release.tag == version {
            let parts = apps[index].releaseVersions(release)
            apps[index].downloadedBase = parts.base?.version
            apps[index].downloadedBuild = release.verifiedPackage?.build ?? release.rolling?.build ?? release.build ?? parts.base?.build
            apps[index].downloadedRolling = release.rolling
            apps[index].downloadedTweak = parts.tweak?.version
            apps[index].downloadedTweakBuild = release.tweakBuild ?? parts.tweak?.build
        } else {
            apps[index].downloadedBase = nil
            apps[index].downloadedBuild = nil
            apps[index].downloadedTweak = nil
            apps[index].downloadedTweakBuild = nil
        }
        if promptOnReturn {
            let pending = PendingInstall(appID: id, version: version, label: candidate?.verifiedPackage?.label ?? candidate?.versionLabel ?? version)
            defaults.set(try? JSONEncoder().encode(pending), forKey: "ipa-watch-pending-install")
        }
        save()
    }

    func takePendingInstall() -> PendingInstall? {
        let key = "ipa-watch-pending-install"
        guard let data = defaults.data(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        guard let pending = try? JSONDecoder().decode(PendingInstall.self, from: data),
              let app = apps.first(where: { $0.id == pending.appID }),
              app.downloadedVersion == pending.version,
              app.markableVersion == pending.version else { return nil }
        return pending
    }

    @discardableResult
    func markInstalled(_ id: String, version: String) -> String? {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return "version-save-missing" }
        var app = apps[index]
        guard app.markableVersion == version else { return "install-confirm-version-changed" }
        let release = app.release
        let pending = app.downloadedVersion == version
        if app.kind == .github || release?.assets.isEmpty == false {
            guard pending ? app.downloadedPackageVerified == true : release?.verifiedPackage != nil else {
                return "install-confirm-package-unverified"
            }
        }
        let rolling = pending ? app.downloadedRolling : release?.rolling
        let parts = release.flatMap { $0.tag == version && !pending ? app.releaseVersions($0) : nil }
        let plain = VersionParts(version)
        let base = pending
            ? app.downloadedBase ?? (app.isRyukGramRepository ? nil : plain?.version)
            : parts?.base?.version
        let tweak = pending
            ? app.downloadedTweak ?? (app.isRyukGramRepository ? plain?.version : nil)
            : parts?.tweak?.version
        guard base != nil || tweak != nil || rolling != nil else { return "install-confirm-version-changed" }
        if let base {
            app.installed = base
            app.installedBuild = pending ? app.downloadedBuild ?? plain?.build :
                release?.verifiedPackage?.build ?? rolling?.build ?? release?.build ?? parts?.base?.build
        }
        if let tweak {
            app.installedTweak = tweak
            app.installedTweakBuild = pending ? app.downloadedTweakBuild : release?.tweakBuild ?? parts?.tweak?.build
        }
        app.installedCommit = rolling?.commit
        app.installedRollingFingerprint = rolling?.fingerprint
        app.installationConfirmed = true
        app.downloadedRolling = nil
        app.downloadedBuild = nil
        app.downloadedBase = nil
        app.downloadedTweak = nil
        app.downloadedTweakBuild = nil
        app.downloadedVersion = nil
        app.downloadedPackageVerified = nil
        var updated = apps
        updated[index] = app
        do { defaults.set(try JSONEncoder().encode(updated), forKey: storageKey) }
        catch { return "storage" }
        apps = updated
        if let data = defaults.data(forKey: "ipa-watch-pending-install"),
           let prompt = try? JSONDecoder().decode(PendingInstall.self, from: data),
           prompt.appID == id { defaults.removeObject(forKey: "ipa-watch-pending-install") }
        let notificationSync = syncNotifications()
        if !app.hasUpdate {
            Task {
                await notificationSync.value
                if apps.first(where: { $0.id == id })?.hasUpdate == false {
                    await notificationDelivery.clearUpdates(for: id)
                }
            }
        }
        return nil
    }

    func importRepositories(_ input: String) async {
        let repos = bulkRepositories(input).filter { repo in !apps.contains(where: { $0.repo == repo }) }
        guard !repos.isEmpty, repos.count <= 100 else { notice = "noImport"; return }
        apps.append(contentsOf: repos.map { repo in
            var app = TrackedApp(repo: repo, installed: "", latest: nil, channel: .stable)
            app.normalizeInstalled()
            return app
        })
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
        do { sourcePreview = try await sources.read(url) }
        catch ImportError.sourceTooLarge { notice = "source-too-large" }
        catch ImportError.sourceFormat { notice = "source-invalid-format" }
        catch { notice = "source-unavailable" }
    }

    /// Reads a catalog without changing the saved state so the sheet can show
    /// its name and app count first. Returns a localization key on failure.
    func previewCatalogURL(_ input: String) async -> String? {
        guard !importing, let url = publicURL(input.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return "source-invalid-format"
        }
        importing = true
        defer { importing = false }
        catalogPreview = nil
        do {
            let entries = try await sources.read(url)
            guard let first = entries.first else { return "source-invalid-format" }
            catalogPreview = CatalogPreview(id: first.catalogGroup ?? url.absoluteString,
                                            name: first.catalogTitle, count: entries.count, entries: entries)
            return nil
        } catch ImportError.sourceTooLarge { return "source-too-large" }
        catch ImportError.sourceFormat { return "source-invalid-format" }
        catch { return "source-unavailable" }
    }

    func previewCatalogFile(_ url: URL) async -> String? {
        guard !importing else { return "source-unavailable" }
        importing = true
        defer { importing = false }
        catalogPreview = nil
        do {
            let data = try await Task.detached {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let limit = 8 * 1024 * 1024
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                var data = Data()
                while let chunk = try file.read(upToCount: min(64 * 1024, limit + 1 - data.count)), !chunk.isEmpty {
                    data.append(chunk)
                    guard data.count <= limit else { throw ImportError.sourceTooLarge }
                }
                return data
            }.value
            let entries = try sourceApps(data, filename: url.lastPathComponent)
            guard let first = entries.first else { return "source-invalid-format" }
            catalogPreview = CatalogPreview(id: first.catalogGroup ?? "file:" + url.lastPathComponent.lowercased(),
                                            name: first.catalogTitle, count: entries.count, entries: entries)
            return nil
        } catch ImportError.sourceTooLarge { return "source-too-large" }
        catch ImportError.sourceFormat { return "source-invalid-format" }
        catch { return "source-invalid-format" }
    }

    func saveCatalogPreview() {
        guard let preview = catalogPreview else { return }
        catalogPreview = nil
        _ = mergeSource(preview.entries)
        save()
        notice = "source-saved"
        Task { await scheduleBackground() }
    }

    func dismissCatalogPreview() { catalogPreview = nil }

    /// A separate paste-many workflow: every catalog URL is validated on its
    /// own, duplicates are skipped, healthy catalogs are saved, and failures are
    /// reported per URL. Nothing is added to My Apps automatically.
    func importCatalogURLs(_ input: String) async {
        guard !sourceBatchBusy else { return }
        sourceBatchReport = nil
        let urls = bulkSourceURLs(input)
        let invalid = Set(input.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && publicURL($0) == nil }).sorted()
        guard !urls.isEmpty || !invalid.isEmpty else { notice = "source-invalid"; return }
        sourceBatchBusy = true
        defer { sourceBatchBusy = false }
        var saved = 0
        var skipped = 0
        var failures = invalid.map { SourceBatchFailure(url: $0, reason: "source-invalid") }
        for url in urls {
            let id = url.absoluteString
            if apps.contains(where: { $0.catalogID == id }) {
                skipped += 1
                continue
            }
            do {
                let entries = try await sources.read(url)
                guard !entries.isEmpty else {
                    failures.append(SourceBatchFailure(url: id, reason: "source-invalid-format"))
                    continue
                }
                if mergeSource(entries) > 0 { saved += 1 } else { skipped += 1 }
            } catch ImportError.sourceTooLarge {
                failures.append(SourceBatchFailure(url: id, reason: "source-too-large"))
            } catch ImportError.sourceFormat {
                failures.append(SourceBatchFailure(url: id, reason: "source-invalid-format"))
            } catch {
                failures.append(SourceBatchFailure(url: id, reason: "source-unavailable"))
            }
        }
        sourceBatchReport = SourceBatchReport(saved: saved, skipped: skipped, failures: failures)
        save()
        notice = saved > 0 ? "sources-saved" : "sources-none"
        Task { await scheduleBackground() }
    }

    func dismissSourceBatchReport() { sourceBatchReport = nil }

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
        Task { await scheduleBackground() }
        return id
    }

    func importFiles(_ urls: [URL], isIPA: Bool, isInventory: Bool = false) async {
        guard !importing, !urls.isEmpty else { return }
        importing = true
        defer { importing = false }
        if !isIPA {
            notice = nil
            importCount = nil
            importFailed = 0
            do {
                let url = urls[0]
                let data = try await Task.detached {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let limit = 8 * 1024 * 1024
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    var data = Data()
                    while let chunk = try file.read(upToCount: min(64 * 1024, limit + 1 - data.count)), !chunk.isEmpty {
                        data.append(chunk)
                        guard data.count <= limit else { throw ImportError.invalidSource }
                    }
                    return data
                }.value
                if isInventory {
                    inventoryPreview = try InstalledAppRecord.read(data)
                } else {
                    sourcePreview = try sourceApps(data, filename: url.lastPathComponent)
                }
            } catch {
                importCount = nil
                importFailed = 0
                notice = isInventory ? "inventory-invalid" : "source-invalid"
            }
            return
        }
        var count = 0
        var failures = 0
        var imported = Set<String>()
        for url in urls {
            do {
                let metadata = try await Task.detached { try IPAMetadata.read(url) }.value
                let id = mergeIPA(metadata)
                if let app = apps.first(where: { $0.id == id }), app.kind == .ipa || app.sourceMissing == true {
                    imported.insert(id)
                }
                count += 1
            } catch { failures += 1 }
        }
        finishImport(count, failures: failures)
        Task {
            for id in imported.sorted() { await discoverAndLinkSource(id) }
        }
    }

    #if DEBUG
    func seedSourcePickerTest(id: String) {
        let url = URL(string: "https://example.org/repo.lite.json")!
        let release = Release(tag: "2.8.5", url: url, assets: [])
        let verified = DiscoveryCandidate(kind: .source, url: url, name: "Wallpapers",
                                          developer: "Fixture Publisher", iconURL: nil, release: release,
                                          reliable: true, bundleID: "com.ispazio.Wallpapers-Central")
        let alternative = DiscoveryCandidate(kind: .github, url: URL(string: "https://github.com/fixture/wallpapers")!,
                                             name: "Wallpapers alternative", developer: nil, iconURL: nil, release: release,
                                             reliable: false, bundleID: "com.ispazio.Wallpapers-Central")
        sourceSuggestions[id] = [verified, verified, alternative]
    }
    #endif

    func findUpdateSource(_ id: String, input: String = "") async {
        guard let app = apps.first(where: { $0.id == id }), findingSources.insert(id).inserted else { return }
        defer { findingSources.remove(id) }
        let results = await discovery.find(app, items: apps, input: input, catalogs: sources,
                                           websites: websites, releases: client)
        sourceSuggestions[id] = results

    }

    nonisolated static func validSearchBundleID(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count <= 180,
              value.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil else { return nil }
        return value
    }

    func findUpdateSourceWithAI(_ id: String, bundleIDHint: String = "", confirmedRoute: PersonalAIRoute? = nil) async -> String? {
        guard var app = apps.first(where: { $0.id == id }) else { return nil }
        if app.bundleId == nil { app.bundleId = Self.validSearchBundleID(bundleIDHint) }
        guard app.bundleId != nil, findingSources.insert(id).inserted else { return nil }
        defer { findingSources.remove(id) }
        let results: [DiscoveryCandidate]
        do {
            let rejected = Set(rejectedSourceLinks[id, default: [:]].keys.compactMap {
                $0.split(separator: "|", maxSplits: 1).first.flatMap { URL(string: String($0)) }
            })
            results = try await discovery.findWithAI(app, items: apps, catalogs: sources,
                                                     websites: websites, releases: client,
                                                     rejected: rejected, confirmedRoute: confirmedRoute)
        } catch {
            if let failure = error as? OpenRouterSearch.Failure { return failure.rawValue }
            return (error as? SourceDiscovery.AIRequestError ?? .unavailable).rawValue
        }
        guard apps.contains(where: { $0.id == id }) else { return nil }
        var suggestions = sourceSuggestions[id] ?? []
        suggestions.append(contentsOf: results.filter { candidate in
            !suggestions.contains(where: { $0.url == candidate.url })
        })
        sourceSuggestions[id] = suggestions
        return results.isEmpty ? "ai-no-trusted-alternative" : nil
    }

    func validateUpdateSource(_ id: String, input: String, channel: ReleaseChannel) async -> (results: [DiscoveryCandidate], error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              var app = apps.first(where: { $0.id == id }) else { return ([], nil) }
        if TrackedApp.isCombinedNightlyIPA(publicURL(input)) ||
            app.isCombinedLiveContainer && repository(input) == "livecontainer/livecontainer" {
            do {
                return ([try await discovery.combinedNightlyCandidate(app, websites: websites, releases: client)], nil)
            } catch { return ([], ipaVerificationReason(error)) }
        }
        app.channel = channel
        return (await discovery.find(app, items: apps, input: input, catalogs: sources,
                                     websites: websites, releases: client), nil)
    }

    func manualWebsiteIdentityMismatch(_ id: String, input: String) async -> Bool {
        guard let app = apps.first(where: { $0.id == id }), let bundleID = app.bundleId,
              let url = publicURL(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.host != "github.com",
              let site = try? await websites.check(url, direct: url.pathExtension.lowercased() == "ipa"),
              let incoming = site.bundleID else { return false }
        return bundleID.lowercased() != incoming.lowercased()
    }

    private func rejectionID(_ candidate: DiscoveryCandidate) -> String {
        candidate.url.absoluteString + "|" + (candidate.entry?.id ?? candidate.name)
    }

    func sourceLinkRejection(_ candidate: DiscoveryCandidate, for id: String) -> String? {
        rejectedSourceLinks[id]?[rejectionID(candidate)]
    }

    func retrySourceDiscovery(_ id: String) async {
        guard !findingSources.contains(id) else { return }
        rejectedSourceLinks[id] = nil
        defaults.set(rejectedSourceLinks, forKey: Self.rejectedSourceLinksKey)
        await findUpdateSource(id)
    }

    func useUpdateSource(_ candidate: DiscoveryCandidate, for id: String) async -> Bool {
        guard sourceSuggestions[id]?.contains(where: { rejectionID($0) == rejectionID(candidate) }) == true else { return false }
        return await verifyAndReplaceUpdateSource(candidate, for: id)
    }

    func verifyAndReplaceUpdateSource(_ candidate: DiscoveryCandidate, for id: String, channel: ReleaseChannel? = nil,
                                      load: ((URL) async throws -> [TrackedApp])? = nil,
                                      verify: ((Release.Asset) async throws -> VerifiedPackage)? = nil) async -> Bool {
        guard let app = apps.first(where: { $0.id == id }), findingSources.insert(id).inserted else { return false }
        defer { findingSources.remove(id) }
        func reject(_ reason: String) -> Bool {
            rejectedSourceLinks[id, default: [:]][rejectionID(candidate)] = reason
            defaults.set(rejectedSourceLinks, forKey: Self.rejectedSourceLinksKey)
            return false
        }
        var selection = candidate
        if candidate.kind == .source {
            guard let original = candidate.entry, original.sourceURL == candidate.url,
                  let bundle = original.bundleId, let name = original.name,
                  let installedBundle = app.bundleId ?? candidate.bundleID,
                  installedBundle.caseInsensitiveCompare(bundle) == .orderedSame else {
                return reject("source-link-catalog-identity")
            }
            var expected = app
            expected.bundleId = installedBundle
            guard !matchingCatalogReleases([original], for: expected).isEmpty else {
                return reject("source-link-catalog-identity")
            }
            let entries: [TrackedApp]
            do {
                if let load { entries = try await load(candidate.url) }
                else { entries = try await sources.read(candidate.url, refresh: true) }
            } catch { return reject("source-unavailable") }
            var identity = app
            identity.bundleId = bundle
            identity.sourceEntryName = name
            identity.developerName = original.developerName ?? app.developerName
            let matches = matchingCatalogReleases(entries, for: identity).filter { $0.sourceURL == candidate.url }
            guard matches.count == 1, let entry = matches.first, var release = entry.latest else {
                return reject("source-link-catalog-identity")
            }
            if let asset = app.selectedPackage(release) {
                do {
                    let package: VerifiedPackage
                    if let verify { package = try await verify(asset) }
                    else { package = try await websites.verifyPackage(asset) }
                    guard package.assetURL == asset.url,
                          package.bundleID.caseInsensitiveCompare(bundle) == .orderedSame,
                          versionStatus(package.version, release.baseVersion ?? release.tag) == .current,
                          release.build.map({ $0 == package.build }) ?? true else {
                        return reject("ipa-package-mismatch")
                    }
                    release.verifiedPackage = package
                } catch { return reject(ipaVerificationReason(error)) }
            } else if candidate.url != SourceDiscovery.stremioCatalog || release.manifestURL != candidate.release?.manifestURL ||
                        release.manifestURL == nil {
                return reject(release.assets.isEmpty ? "source-link-catalog-identity" : "ipa-package-selection-needed")
            }
            selection = DiscoveryCandidate(kind: .source, url: candidate.url, name: entry.displayName,
                                           developer: entry.developerName, iconURL: entry.iconURL, release: release,
                                           entry: entry, reliable: candidate.reliable, bundleID: bundle)
        }
        guard !Task.isCancelled, let current = apps.first(where: { $0.id == id }),
              current.sourceURL == app.sourceURL, current.repo == app.repo,
              current.catalogVariant == app.catalogVariant else { return false }
        guard replaceUpdateSource(selection, for: id, channel: channel) else { return reject("source-conflict") }
        rejectedSourceLinks[id] = nil
        defaults.set(rejectedSourceLinks, forKey: Self.rejectedSourceLinksKey)
        return true
    }

    func replaceUpdateSource(_ candidate: DiscoveryCandidate, for id: String, channel: ReleaseChannel? = nil) -> Bool {
        guard let index = apps.firstIndex(where: { $0.id == id }),
              [AppProvider.github, .source, .website].contains(candidate.kind) else { return false }
        var app = apps[index]
        if let original = app.bundleId, let incoming = candidate.bundleID,
           original.lowercased() != incoming.lowercased() { return false }
        if app.bundleId == nil, let bundle = candidate.bundleID { app.bundleId = bundle; app.sourceAddedBundleID = true }
        let identity = candidate.entry?.catalogVariant ?? app.bundleId.map { sourceVariant($0, app.name ?? candidate.name) }
        let duplicate = apps.firstIndex { other in
            guard other.id != id else { return false }
            switch candidate.kind {
            case .source:
                return other.id == candidate.entry?.id ||
                    other.sourceURL == candidate.url && other.catalogVariant == identity
            case .github:
                return other.repo == candidate.repo
            case .website:
                return other.kind == .website && other.sourceURL == candidate.url
            default:
                return false
            }
        }
        if let duplicate {
            let prior = apps[duplicate]
            if prior.inMyApps { return false }
            if let variant = prior.catalogVariant, let identity, variant != identity { return false }
            let history = (app.notifiedReleases ?? []) + (prior.notifiedReleases ?? []) +
                [app.lastNotified, prior.lastNotified].compactMap { $0 }
            app.notifiedReleases = Array(Set(history)).sorted()
        }
        app.key = id
        app.provider = candidate.kind
        if candidate.kind == .github, let selected = candidate.release?.channel ?? channel { app.channel = selected }
        if TrackedApp.isCombinedNightlyIPA(candidate.release?.rolling?.assetURL) {
            app.preferredIPAName = "LiveContainer+SideStore.ipa"
        }
        app.repo = candidate.repo ?? ""
        if app.isRyukGramRepository { app.versionLayout = "split" }
        app.sourceDisplayName = candidate.name
        app.showcase = candidate.entry?.showcase
        app.sourceURL = candidate.kind == .github ? nil : candidate.url
        app.websiteDirect = candidate.direct
        app.catalogID = candidate.entry?.catalogID
        app.catalogLabel = candidate.entry?.catalogLabel
        app.sourceEntryName = candidate.entry?.name
        app.sourceMissing = nil
        app.latest = candidate.release
        app.feed = nil
        app.retry = false
        app.sourceIconURL = candidate.iconURL
        if app.iconData == nil && app.iconURL == nil { app.iconData = candidate.iconData }
        app.developerName = app.developerName ?? candidate.developer
        app.trackedExplicit = true
        app.downloadedVersion = nil
        app.downloadedRolling = nil
        app.websiteAsset = nil
        app.websiteChecked = nil
        apps[index] = app
        if let duplicate { apps.remove(at: duplicate) }
        errors[id] = nil
        save()
        Task {
            await self.check(id, refresh: true)
            await self.scheduleBackground()
        }
        return true
    }

    func unlinkUpdateSource(_ id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].key = id
        apps[index].repo = ""
        apps[index].provider = .ipa
        apps[index].trackedExplicit = true
        apps[index].sourceMissing = true
        if apps[index].sourceAddedBundleID == true { apps[index].bundleId = nil }
        apps[index].sourceAddedBundleID = nil
        apps[index].sourceDisplayName = nil
        apps[index].showcase = nil
        apps[index].sourceIconURL = nil
        apps[index].sourceURL = nil
        apps[index].sourceEntryName = nil
        apps[index].catalogID = nil
        apps[index].catalogLabel = nil
        apps[index].latest = nil
        apps[index].feed = nil
        apps[index].retry = false
        apps[index].downloadedVersion = nil
        apps[index].downloadedRolling = nil
        apps[index].websiteAsset = nil
        apps[index].websiteChecked = nil
        sourceSuggestions[id] = nil
        errors[id] = nil
        save()
        Task { await scheduleBackground() }
    }

    func editCommit(_ id: String, value: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].installedCommit = commitHash(value)
        apps[index].installedRollingFingerprint = nil
        save()
        if apps[index].selectedChannel == .nightly { Task { await check(id) } }
    }

    func editBuild(_ id: String, build: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].installedBuild = buildNumber(build)
        save()
    }

    func confirmInstallation(_ id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].installationConfirmed = true
        save()
    }

    func mergeInventory(_ entries: [InstalledAppRecord], discoverSources: Bool = false) -> Int {
        var selectedIDs: [String] = []
        for entry in entries {
            let id = entry.bundleId
            let key = "ipa:" + id.lowercased()
            let index: Int
            if let match = installationMatch(bundleID: id, name: entry.name) ?? apps.firstIndex(where: { $0.id == key }) {
                index = match
            } else if entry.originalBundleIdentifier != nil,
                      let match = installationMatch(bundleID: entry.bundleIdentifier, name: entry.name),
                      !apps[match].canCheck, apps[match].bundleId == entry.bundleIdentifier {
                index = match
                apps[index].bundleId = id
            } else {
                index = apps.count
                apps.append(TrackedApp(repo: "", installed: "", latest: nil, key: key,
                                       provider: .ipa, name: entry.name, bundleId: id, inventoryOnly: true))
            }
            apps[index].installationConfirmed = true
            let version = entry.installedVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !version.isEmpty {
                let previousBuild = apps[index].installed == version ? apps[index].installedBuild : nil
                apps[index].installed = version
                apps[index].installedBuild = buildNumber(entry.installedBuildVersion) ?? previousBuild
            }
            if let tweak = entry.installedTweakVersion, !tweak.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                apps[index].installedTweak = tweak
                apps[index].installedTweakBuild = buildNumber(entry.installedTweakBuildVersion)
            }
            apps[index].normalizeInstalled()
            if discoverSources && apps[index].monitorUpdates != false { selectedIDs.append(apps[index].id) }
        }
        save()
        if !selectedIDs.isEmpty {
            Task {
                for id in selectedIDs {
                    guard let app = apps.first(where: { $0.id == id }), app.monitorUpdates != false else { continue }
                    if app.monitorsUpdates { await check(id, refresh: true) }
                    else if app.sourceMissing != true { await discoverAndLinkSource(id) }
                }
            }
        }
        return entries.count
    }

    private func discoverAndLinkSource(_ id: String) async {
        guard !findingSources.contains(id),
              let original = apps.first(where: { $0.id == id }), !original.canCheck,
              original.sourceMissing != true, original.monitorUpdates != false else { return }
        await findUpdateSource(id)
        guard let app = apps.first(where: { $0.id == id }), !app.canCheck,
              app.sourceMissing != true, app.monitorUpdates != false,
              let match = verifiedAutomaticSource(app, candidates: sourceSuggestions[id] ?? []),
              !apps.contains(where: { other in
                  guard other.id != id, other.inMyApps else { return false }
                  if let repo = match.repo { return other.repo == repo }
                  return other.sourceURL == match.url && other.catalogVariant == app.catalogVariant
              }) else { return }
        _ = replaceUpdateSource(match, for: id)
    }

    func importSelectedInventory(_ ids: Set<String>) {
        guard let inventoryPreview else { return }
        let selected = inventoryPreview.filter { ids.contains($0.bundleId) }
        guard !selected.isEmpty else { return }
        self.inventoryPreview = nil
        finishImport(mergeInventory(selected, discoverSources: true), alerting: true)
    }

    func dismissInventoryPreview() { inventoryPreview = nil }

    #if IPA_WATCH_DIRECT_SCAN
    func setDirectInventoryPreview(_ records: [InstalledAppRecord]) {
        inventoryPreview = records
    }
    #endif

    func previewShortcutInventory() -> Bool {
        guard let input = defaults.string(forKey: InventoryShortcut.pendingKey) else { return false }
        defaults.removeObject(forKey: InventoryShortcut.pendingKey)
        do {
            inventoryPreview = try InventoryShortcut.read(input)
            notice = nil
        } catch {
            notice = "inventory-invalid"
        }
        return true
    }

    func importSelectedSource(_ ids: Set<String>) {
        guard let sourcePreview else { return }
        finishImport(mergeSource(sourcePreview.filter { ids.contains($0.id) }), alerting: true)
        self.sourcePreview = nil
    }

    func dismissSourcePreview() { sourcePreview = nil }

    func recognizeURL(_ url: URL, installed: String) async -> String? {
        if url.pathExtension.lowercased() == "ipa" { return addWebsite(url.absoluteString, installed: installed, direct: true) }
        if url.pathExtension.lowercased() == "json" {
            await importSourceURL(url.absoluteString)
            return nil
        }
        if let entries = try? await sources.read(url), !entries.isEmpty {
            sourcePreview = entries
            return nil
        }
        return addWebsite(url.absoluteString, installed: installed, direct: false)
    }

    func backup() throws -> Data { try JSONEncoder().encode(apps) }

    func restore(_ url: URL) async {
        do {
            let incoming = try await Task.detached {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 32_000_000 else {
                    throw ImportError.invalidSource
                }
                return try JSONDecoder().decode([TrackedApp].self, from: Data(contentsOf: url))
            }.value
            guard incoming.count <= 5000, incoming.allSatisfy({ !$0.id.isEmpty &&
                ($0.kind != .github || repository($0.repo) == $0.repo) &&
                ($0.sourceURL.map { publicURL($0.absoluteString) != nil } ?? true) }) else {
                throw ImportError.invalidSource
            }
            var ids = Set(apps.map(\.id))
            var count = 0
            for var app in incoming where ids.insert(app.id).inserted {
                app.normalizeInstalled()
                apps.append(app)
                count += 1
            }
            finishImport(count)
            notice = "backup-restored"
        } catch { notice = "backup-invalid" }
    }

    private func mergeSource(_ entries: [TrackedApp], refreshUntracked: Bool = false) -> Int {
        for entry in entries {
            // A catalog import may refresh its own copy, not relink a tracked
            // app or move an identically named app out of a different source.
            let sameVariant = apps.firstIndex { $0.isSameCatalogEntry(as: entry) }
            guard let index = sameVariant else {
                var incoming = entry
                // Catalog entries are available to add; do not auto-add them to My Apps.
                incoming.trackedExplicit = nil
                incoming.monitorUpdates = nil
                while apps.contains(where: { $0.id == incoming.id }) { incoming.key = incoming.id + ":catalog" }
                apps.append(incoming)
                continue
            }
            // Preserve the user's saved record/location/version; refresh source metadata only.
            apps[index].name = apps[index].name ?? entry.name
            apps[index].iconURL = entry.iconURL ?? apps[index].iconURL
            apps[index].provider = .source
            if let sourceURL = entry.sourceURL { apps[index].sourceURL = sourceURL }
            apps[index].catalogID = entry.catalogID ?? apps[index].catalogID
            apps[index].catalogLabel = entry.catalogLabel ?? apps[index].catalogLabel
            apps[index].sourceMissing = nil
            apps[index].showcase = entry.showcase
            if apps[index].latest == nil || (refreshUntracked && !apps[index].inMyApps) {
                apps[index].latest = entry.latest
            }
        }
        return entries.count
    }

    private func installationMatch(bundleID: String, name: String?) -> Int? {
        let candidates = apps.indices.filter { apps[$0].bundleId?.lowercased() == bundleID.lowercased() }
        let named = name.map { label in candidates.filter { discoveryIdentity(apps[$0].name) == discoveryIdentity(label) } } ?? candidates
        let tracked = named.filter { apps[$0].inMyApps }
        return tracked.first { apps[$0].canCheck } ?? tracked.first ??
            named.first { apps[$0].kind == .ipa } ?? (named.count == 1 ? named.first : nil)
    }

    func hasTrackedCatalogSuggestion(name: String, bundleID: String, source: URL) -> Bool {
        guard !bundleID.isEmpty else { return false }
        let label = discoveryIdentity(name)
        return apps.contains { app in
            guard app.inMyApps, discoveryIdentity(app.displayName) == label else { return false }
            if let existingID = app.bundleId { return existingID.lowercased() == bundleID.lowercased() }
            // A legacy record may not yet have a bundle ID. Only match the same saved source and name.
            return app.sourceURL == source
        }
    }

    func trackSuggestedApp(name: String, bundleID: String, source: URL, installed: String) async -> Bool {
        if hasTrackedCatalogSuggestion(name: name, bundleID: bundleID, source: source) {
            notice = "already-tracked"
            return true
        }
        let identity = sourceVariant(bundleID, name)
        if let existing = apps.first(where: { $0.inMyApps && $0.catalogVariant == identity }) {
            notice = "already-tracked"
            return true
        }
        guard let entries = try? await sources.read(source),
              let entry = entries.first(where: { $0.catalogVariant == identity && $0.latest != nil }) else {
            return false
        }
        if let existing = apps.first(where: { $0.inMyApps && $0.sameTrackedRecord(as: entry) && !$0.isDistinctVariant(from: entry) }) {
            notice = "already-tracked"
            return true
        }
        _ = mergeSource([entry])
        guard let match = apps.first(where: { $0.catalogVariant == identity }) ?? apps.first(where: { $0.sameTrackedRecord(as: entry) }) else {
            return false
        }
        if !installed.isEmpty { edit(match.id, installed: installed) }
        trackApp(match.id)
        return true
    }

    func trackApp(_ id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        let app = apps[index]
        if let dup = apps.firstIndex(where: { $0.id != id && $0.inMyApps && $0.sameTrackedRecord(as: app) }) {
            // Same identity+variant already tracked: keep existing record/location.
            if app.isDistinctVariant(from: apps[dup]) == false {
                notice = "already-tracked"
                return
            }
        }
        if let identity = app.catalogVariant,
           apps.contains(where: { $0.id != id && $0.inMyApps && $0.catalogVariant == identity }) {
            notice = "already-tracked"
            return
        }
        notice = nil
        apps[index].trackedExplicit = true
        setMonitoring(id, enabled: true)
    }

    func removeCatalog(_ key: String) {
        apps.removeAll { $0.catalogGroup == key && !$0.inMyApps }
        for index in apps.indices where apps[index].catalogGroup == key {
            if apps[index].monitorUpdates == true { apps[index].trackedExplicit = true }
            apps[index].catalogID = nil
            apps[index].sourceURL = nil
            apps[index].sourceMissing = true
        }
        save()
        Task { await scheduleBackground() }
    }

    private func mergeIPA(_ metadata: IPAMetadata) -> String {
        let matched = metadata.bundleId == "com.kdt.livecontainer"
            ? apps.firstIndex { $0.bundleId == metadata.bundleId && $0.isCombinedLiveContainer == metadata.combinedLiveContainer }
            : installationMatch(bundleID: metadata.bundleId, name: metadata.name)
        if let index = matched {
            apps[index].importedName = metadata.name
            apps[index].importedBundleId = metadata.bundleId
            apps[index].inventoryOnly = nil
            apps[index].importedVersion = metadata.version
            apps[index].importedBuild = metadata.build
            apps[index].importedCommit = metadata.commit
            apps[index].iconData = apps[index].iconData ?? metadata.icon
            apps[index].developerName = apps[index].developerName ?? metadata.developerName
            apps[index].developerURL = apps[index].developerURL ?? metadata.developerURL
            if metadata.combinedLiveContainer { apps[index].preferredIPAName = "LiveContainer+SideStore.ipa" }
            return apps[index].id
        }
        let name = metadata.combinedLiveContainer ? "LiveContainer + SideStore" : metadata.name
        let id = "ipa:" + sourceVariant(metadata.bundleId, name)
        apps.append(TrackedApp(repo: "", installed: "", latest: nil, channel: .stable,
                               key: id, provider: .ipa, name: name, bundleId: metadata.bundleId,
                               developerName: metadata.developerName, developerURL: metadata.developerURL,
                               iconData: metadata.icon, importedVersion: metadata.version, importedBuild: metadata.build,
                               importedCommit: metadata.commit))
        if metadata.combinedLiveContainer { apps[apps.count - 1].preferredIPAName = "LiveContainer+SideStore.ipa" }
        return id
    }

    private func finishImport(_ count: Int, failures: Int = 0, alerting: Bool = false) {
        notice = nil
        importCount = count
        importFailed = failures
        save()
        if alerting { syncNotifications(alerting: apps.filter(\.hasUpdate).map(\.id)) }
        Task { await scheduleBackground() }
    }

    func confirmStoreInstallation(_ id: String, confirmed: Bool) {
        guard let index = apps.firstIndex(where: { $0.id == id }), apps[index].canConfirmStoreInstallation else { return }
        apps[index].officialStoreInstallation = confirmed
        save()
        syncNotifications(alerting: [id])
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
        guard pending.isEmpty, !testingToken else { return }
        tokenQuota = nil
        tokenTestError = nil
        guard GitHubToken.save(token) else { notice = "keychain"; return }
        notice = nil
        hasToken = token != nil
        client.setToken(token, anonymousReset: anonymousReset)
        defaults.removeObject(forKey: authenticatedResetKey)
        blockedUntil = client.blockedUntil
        errors.removeAll()
        scheduleRetry()
    }

    func testToken() async {
        guard hasToken, !testingToken else { return }
        testingToken = true
        tokenQuota = nil
        tokenTestError = nil
        defer { testingToken = false }
        do { tokenQuota = try await client.testToken() }
        catch { tokenTestError = (error as? WatchError)?.rawValue ?? "failed" }
    }

    func check(_ id: String, refresh: Bool = false) async {
        _ = await check(id, refresh: refresh, catalogBatch: nil, packageBatch: nil)
    }

    private func readCatalog(_ url: URL, refresh: Bool, batch: CheckCatalogBatch?) async throws -> [TrackedApp] {
        if let batch { return try await batch.read(url) }
        return try await sources.read(url, refresh: refresh)
    }

    private func readPackage(_ asset: Release.Asset, batch: CheckPackageBatch?) async throws -> VerifiedPackage {
        if let batch { return try await batch.read(asset) }
        return try await websites.verifyPackage(asset)
    }

    private func check(_ id: String, refresh: Bool, catalogBatch: CheckCatalogBatch?,
                       packageBatch: CheckPackageBatch?) async -> Bool {
        guard let app = apps.first(where: { $0.id == id }), app.canCheck, pending.insert(id).inserted else { return false }
        errors[id] = nil
        defer {
            pending.remove(id)
            scheduleRetry()
        }
        if app.rejectsStandaloneSideStore && app.repo.lowercased() == "sidestore/sidestore" {
            errors[id] = "combined-source-required"
            return true
        }
        var verificationError: String?
        var result: ReleaseResult
        var sourceMetadata: TrackedApp?
        var websiteMetadata: WebsiteRelease?
        var verifiedIcon: (URL, Data)?
        var websiteUnavailable = false
        var catalogError: String?
        var recoveredSource: TrackedApp?
        if let url = app.sourceURL, app.kind == .website {
            do {
                var site = try await websites.check(url, direct: app.websiteDirect == true, refresh: refresh)
                if !checkingAll, app.iconData == nil, app.displayIconURL == nil, site.iconURL == nil,
                   let expected = app.bundleId ?? site.bundleID, let asset = site.asset,
                   let package = try? await websites.packagePresentation(asset),
                   let bundle = package.bundleID, expected.caseInsensitiveCompare(bundle) == .orderedSame {
                    site.iconData = package.iconData
                }
                websiteMetadata = site
            } catch { websiteUnavailable = true }
            result = ReleaseResult()
        } else if let url = app.sourceURL, app.kind == .source {
            do {
                let entries = try await readCatalog(url, refresh: refresh, batch: catalogBatch)
                guard !Task.isCancelled else { return false }
                let matches = matchingCatalogReleases(entries, for: app)
                sourceMetadata = matches.count == 1 ? matches.first : nil
                if let entry = sourceMetadata, var release = entry.latest {
                    if url == SourceDiscovery.stremioCatalog, entry.bundleId == "com.stremio.pal",
                       release.manifestURL != nil, release.assets.isEmpty,
                       release.tag.range(of: #"^\d+(\.\d+)+$"#, options: .regularExpression) != nil,
                       let build = release.build, build.range(of: #"^\d+$"#, options: .regularExpression) != nil,
                       let download = URL(string: "https://dl.strem.io/apple/\(release.tag)b\(build)/ios/stremio_iOS.ipa") {
                        let asset = Release.Asset(name: "stremio_iOS.ipa", url: download)
                        if let package = try? await readPackage(asset, batch: packageBatch),
                           package.bundleID == entry.bundleId, package.version == release.tag, package.build == build {
                            release.assets = [asset]
                            release.verifiedPackage = package
                        }
                    } else if let asset = app.selectedPackage(release) {
                        do {
                            let package = try await readPackage(asset, batch: packageBatch)
                            if let bundle = app.bundleId, package.bundleID.caseInsensitiveCompare(bundle) != .orderedSame {
                                verificationError = "ipa-package-mismatch"
                            }
                            release.verifiedPackage = package
                        }
                        catch { verificationError = ipaVerificationReason(error) }
                    }
                    result = ReleaseResult(release: release)
                } else {
                    catalogError = "catalog-app-not-found"
                    result = ReleaseResult()
                }
            } catch {
                catalogError = "source-unavailable"
                result = ReleaseResult()
            }
        } else {
            var checked = await client.check(app.repo, cached: app.latest, feed: app.feed,
                                             channel: app.selectedChannel, refresh: refresh)
            guard !Task.isCancelled else { return false }
            if var release = checked.release, release.rolling != nil {
                if app.isCombinedLiveContainer {
                    release.verifiedPackage = nil
                    do { release = try await websites.verifyCombinedNightly(release) }
                    catch { verificationError = ipaVerificationReason(error) }
                }
                checked.release = await client.verifyNightly(release, repo: app.repo, installed: app.installedCommit)
            }
            if var release = checked.release, release.rolling == nil {
                let selected = app.selectedPackage(release)
                release.verifiedPackage = nil
                if let selected {
                    do {
                        if !checkingAll, app.iconData == nil, app.displayIconURL == nil {
                            let presentation = try await websites.packagePresentation(selected)
                            guard let bundle = presentation.bundleID, let version = presentation.version,
                                  let build = presentation.build else { throw WebsiteError.packageMetadata }
                            release.verifiedPackage = VerifiedPackage(bundleID: bundle, version: version,
                                                                      build: build, assetURL: selected.url)
                            if app.bundleId.map({ $0.caseInsensitiveCompare(bundle) == .orderedSame }) ?? true,
                               let icon = presentation.iconData { verifiedIcon = (selected.url, icon) }
                        } else {
                            release.verifiedPackage = try await readPackage(selected, batch: packageBatch)
                        }
                    } catch { verificationError = ipaVerificationReason(error) }
                }
                checked.release = release
            }
            result = checked
        }
        if app.kind == .source, let url = app.sourceURL,
           catalogError != nil || verificationError != nil,
           let bundle = app.bundleId, !Task.isCancelled {
            let possible = matchingCatalogReleases(apps.filter { !$0.inMyApps && $0.kind == .source }, for: app)
            let urls = Set(possible.compactMap(\.sourceURL)).subtracting([url])
            if urls.count == 1, let alternative = urls.first,
               let entries = try? await readCatalog(alternative, refresh: refresh, batch: catalogBatch) {
                let matches = matchingCatalogReleases(entries, for: app)
                if matches.count == 1, let entry = matches.first, var release = entry.latest,
                   let asset = app.selectedPackage(release),
                   let package = try? await readPackage(asset, batch: packageBatch),
                   package.bundleID.caseInsensitiveCompare(bundle) == .orderedSame,
                   versionStatus(package.version, release.baseVersion ?? release.tag) == .current,
                   release.build.map({ $0 == package.build }) ?? true {
                    release.verifiedPackage = package
                    recoveredSource = entry
                    sourceMetadata = entry
                    verificationError = nil
                    catalogError = nil
                    result = ReleaseResult(release: release)
                }
            } else if urls.count > 1 {
                catalogError = "catalog-source-review"
                verificationError = nil
            }
        }
        guard !Task.isCancelled else { return false }
        blockedUntil = client.blockedUntil
        if hasToken {
            defaults.set(blockedUntil, forKey: authenticatedResetKey)
        } else {
            anonymousReset = blockedUntil
            defaults.set(anonymousReset, forKey: resetKey)
        }
        guard let index = apps.firstIndex(where: { $0.id == id }), apps[index].kind == app.kind,
              apps[index].sourceURL == app.sourceURL, apps[index].repo == app.repo,
              catalogBatch == nil || apps[index].monitorsUpdates else { return false }
        if let entry = recoveredSource {
            apps[index].sourceURL = entry.sourceURL
            apps[index].catalogID = entry.catalogID
            apps[index].catalogLabel = entry.catalogLabel
            apps[index].sourceEntryName = entry.name
        }
        if let sourceMetadata {
            apps[index].sourceDisplayName = sourceMetadata.name
            apps[index].showcase = sourceMetadata.showcase
            apps[index].sourceIconURL = sourceMetadata.iconURL ?? apps[index].sourceIconURL
        }
        if let site = websiteMetadata, let sourceURL = app.sourceURL {
            if let known = apps[index].bundleId, site.version != nil,
               known.lowercased() != site.bundleID?.lowercased() {
                errors[id] = "website-identity-changed"
                return true
            }
            apps[index].sourceDisplayName = site.name ?? apps[index].sourceDisplayName
            apps[index].sourceIconURL = site.iconURL ?? apps[index].sourceIconURL
            if apps[index].iconData == nil, apps[index].displayIconURL == nil {
                apps[index].iconData = site.iconData
            }
            if apps[index].bundleId == nil, let bundleID = site.bundleID {
                apps[index].bundleId = bundleID
                apps[index].sourceAddedBundleID = true
            }
            apps[index].websiteAsset = site.asset
            apps[index].websiteChecked = site.checked
            if let version = site.version {
                var release = Release(tag: version, url: sourceURL,
                                      assets: site.asset.map { [$0] } ?? [], checked: site.checked, build: site.build)
                release.verifiedPackage = site.verifiedPackage
                apps[index].latest = release
            }
        }
        if let release = result.release {
            if let (asset, icon) = verifiedIcon, asset == release.verifiedPackage?.assetURL,
               apps[index].iconData == nil, apps[index].displayIconURL == nil { apps[index].iconData = icon }
            apps[index].latest = release
            apps[index].feed = nil
        }
        if let feed = result.feed { apps[index].feed = feed }
        if let found = result.release ?? result.feed, apps[index].name == nil, app.kind == .github,
           found.url.pathComponents.count > 2 {
            apps[index].name = found.url.pathComponents[2]
                .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
        }
        if let release = result.release, release.rolling == nil,
           app.kind == .github || (app.kind == .source && !release.assets.isEmpty) {
            if let package = release.verifiedPackage {
                if let bundle = app.bundleId, bundle.caseInsensitiveCompare(package.bundleID) != .orderedSame {
                    errors[id] = "ipa-package-mismatch"
                }
            } else {
                // Keep source-type specific failures (website/range/metadata) instead of a generic GitHub-style message.
                errors[id] = verificationError ?? (app.kind == .website ? "ipa-package-unverified" :
                    (release.assets.count > 1 ? "ipa-package-selection-needed" : "ipa-package-unverified"))
            }
        }
        if let release = result.release, let variantError = app.packageVariantReview(release),
           errors[id] != "ipa-package-mismatch" {
            errors[id] = verificationError ?? variantError
        }
        let packageError = errors[id]
        let unavailable = websiteUnavailable ? (app.isAppStoreSource ? "app-store-unavailable" : "website-unavailable") :
            websiteMetadata.map { $0.version == nil } == true ? "website-unknown" : result.warning?.rawValue
        errors[id] = packageError ?? verificationError ?? catalogError ?? unavailable
        if errors[id] == nil, checkReviewReason(apps[index]) == nil,
           let checked = (result.release ?? result.feed)?.checked ?? websiteMetadata?.checked,
           lastSuccessfulCheck.map({ $0 < checked }) ?? true {
            lastSuccessfulCheck = checked
            defaults.set(checked, forKey: "ipa-watch-last-success")
        }
        apps[index].retry = result.warning == .limited
        save()
        if catalogBatch != nil { finishQueuedCheck(id) }
        if result.release != nil || result.feed != nil || websiteMetadata?.version != nil {
            let delivery = syncNotifications(alerting: [id])
            if catalogBatch == nil { await delivery.value }
        }
        return true
    }

    func retryReportedCheck(_ id: String) async {
        await check(id, refresh: true)
        guard let app = apps.first(where: { $0.id == id }), app.canCheck,
              var session = checkSession, session.isComplete,
              session.skippedIDs.contains(id) else { return }
        session.skippedIDs.removeAll { $0 == id }
        if !session.checkedIDs.contains(id) { session.checkedIDs.append(id) }
        persist(session)
    }

    @discardableResult
    func checkAll() async -> Bool {
        guard !checkingAll, manualCheck == nil else { return false }
        let unlinked = apps.filter { $0.inventoryOnly == true && !$0.canCheck &&
            $0.sourceMissing != true && $0.monitorUpdates != false }.map(\.id)
        Task {
            for id in unlinked { await discoverAndLinkSource(id) }
        }
        // A queue interrupted by backgrounding or a relaunch is continued, never
        // restarted: completed apps are not requested again.
        if var session = checkSession, !session.isComplete {
            session.userInitiated = true
            if session.catalogURLs == nil { session.catalogURLs = registeredCatalogURLs() }
            return await runCheckSession(session)
        } else {
            return await checkBatch(apps.filter(\.monitorsUpdates).map(\.id), refresh: true,
                                    skipped: apps.filter { $0.inMyApps && !$0.monitorsUpdates }.map(\.id), userInitiated: true,
                                    catalogURLs: registeredCatalogURLs())
        }
    }

    func setMonitoring(_ id: String, enabled: Bool) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if enabled || apps[index].monitorUpdates == true { apps[index].trackedExplicit = true }
        apps[index].monitorUpdates = enabled
        save()
        Task {
            if enabled { await check(id) }
            await scheduleBackground()
        }
    }

    func openUpdate(_ id: String) {
        guard apps.contains(where: { $0.id == id }) else { return }
        updateDestination = id
    }

    func clearUpdateDestination() { updateDestination = nil }
    func updateDelivered(_ name: String) { deliveredUpdateName = name }

    func setActive(_ active: Bool) {
        isActive = active
        scheduleRetry()
        if active {
            lastBadge = nil
            syncNotifications(alerting: apps.filter(\.monitorsUpdates).map(\.id))
            // Resume an interrupted queue before scheduling the periodic check so
            // returning from another app can never start a second, fresh batch.
            Task { [weak self] in
                guard let self, self.isActive else { return }
                await self.resumeInterruptedCheckIfNeeded()
                guard self.isActive else { return }
                self.schedulePeriodic(resuming: true)
            }
        } else {
            schedulePeriodic(resuming: false)
        }
        Task { await scheduleBackground() }
    }

    /// Resumes a persisted queue after a relaunch. A live batch keeps its own
    /// progress; this returns `true` without touching it so no second check starts.
    @discardableResult
    func resumeInterruptedCheckIfNeeded() async -> Bool {
        guard let session = checkSession, !session.isComplete else { return false }
        if checkingAll || manualCheck != nil { return true }
        await runCheckSession(session)
        return true
    }

    private func registeredCatalogURLs() -> [URL] {
        Array(Set(apps.compactMap { app -> URL? in
            guard app.catalogGroup != nil, let url = app.sourceURL,
                  publicURL(url.absoluteString) != nil else { return nil }
            return url
        })).sorted { $0.absoluteString < $1.absoluteString }
    }

    @discardableResult
    private func checkBatch(_ ids: [String], refresh: Bool = false, skipped: [String] = [],
                            userInitiated: Bool = false, catalogURLs: [URL]? = nil) async -> Bool {
        guard !checkingAll, manualCheck == nil else { return false }
        // Never replace a queue that still has unfinished apps. New work is
        // appended so an interrupted resume keeps its place and completed apps
        // are not requested a second time.
        if var session = checkSession, !session.isComplete {
            let known = Set(session.orderedIDs)
            session.orderedIDs.append(contentsOf: ids.filter { !known.contains($0) })
            for id in skipped where !session.skippedIDs.contains(id) {
                session.skippedIDs.append(id)
            }
            if refresh { session.refresh = true }
            if userInitiated {
                session.userInitiated = true
                session.catalogURLs = session.catalogURLs ?? catalogURLs
            }
            return await runCheckSession(session)
        }
        if ids.isEmpty && (catalogURLs ?? []).isEmpty {
            if refresh {
                checkSession = nil
                defaults.removeObject(forKey: checkSessionKey)
                checkProgress = CheckProgress(total: 0, skippedIDs: skipped, active: false)
            }
            return false
        }
        let session = CheckSession(orderedIDs: ids, skippedIDs: skipped, refresh: refresh,
                                   userInitiated: userInitiated ? true : nil, catalogURLs: catalogURLs)
        return await runCheckSession(session)
    }

    @discardableResult
    private func runCheckSession(_ initial: CheckSession) async -> Bool {
        guard !checkingAll, manualCheck == nil, !initial.isComplete else { return false }
        guard initial.userInitiated == true else { return await performCheckSession(initial) }
        let work = Task { await self.performCheckSession(initial) }
        manualCheck = work
        if #available(iOS 26.0, *), allowsContinuedCheck {
            continuedCheckID = ManualCheckContinuation.shared.begin { [weak self] in
                self?.expireManualCheck()
            }
        }
        backgroundCheckID = checkBackground.begin { [weak self] in
            guard let self else { return }
            // The modern scheduler may grant its assertion after the
            // foreground check starts. The legacy lease bridges that handoff.
            if #available(iOS 26.0, *), let id = self.continuedCheckID,
               ManualCheckContinuation.shared.isRunning(id) {
                self.endCheckBackgroundExecution()
                return
            }
            self.expireManualCheck()
        }
        let completed = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        manualCheck = nil
        if #available(iOS 26.0, *), let id = continuedCheckID {
            ManualCheckContinuation.shared.finish(id, success: completed && !work.isCancelled)
        }
        continuedCheckID = nil
        endCheckBackgroundExecution()
        if !completed, work.isCancelled, isActive, !Task.isCancelled {
            // A foreground transition can arrive while expired work is still winding down.
            await resumeInterruptedCheckIfNeeded()
        }
        return completed
    }

    private func expireManualCheck() {
        manualCheck?.cancel()
        if let checkpoint = checkSession { persist(checkpoint) }
        endCheckBackgroundExecution()
    }

    private func endCheckBackgroundExecution() {
        guard backgroundCheckID != .invalid else { return }
        let id = backgroundCheckID
        backgroundCheckID = .invalid
        checkBackground.end(id)
    }

    private enum CheckWorkItem: Sendable {
        case app(String)
        case catalog(URL)
    }

    private func runCheckWorkItem(_ item: CheckWorkItem, refresh: Bool,
                                  catalogBatch: CheckCatalogBatch, packageBatch: CheckPackageBatch) async {
        switch item {
        case .app(let id):
            await checkQueuedApp(id, refresh: refresh, catalogBatch: catalogBatch, packageBatch: packageBatch)
        case .catalog(let url):
            await refreshQueuedCatalog(url, batch: catalogBatch)
        }
    }

    private func performCheckSession(_ initial: CheckSession) async -> Bool {
        checkingAll = true
        persist(initial)
        defer {
            checkingAll = false
            if var latest = checkSession, latest.isComplete {
                latest.finishedAt = latest.finishedAt ?? Date()
                persist(latest)
                rememberCompletedCheck(latest)
            }
            scheduleRetry()
        }
        let refresh = initial.refresh
        let catalogBatch = CheckCatalogBatch { [sources, catalogLoader] url in
            if let catalogLoader { return try await catalogLoader(url, refresh) }
            return try await sources.read(url, refresh: refresh)
        }
        let packageBatch = CheckPackageBatch { [websites] asset in
            try await websites.verifyPackage(asset)
        }
        // Apps get first choice of all four slots. As soon as every app has
        // been dispatched, idle slots refresh sources while slower apps finish.
        // Catalog and app checks share the same URL snapshot.
        let items = initial.remainingIDs.map(CheckWorkItem.app) +
            initial.remainingCatalogURLs.map(CheckWorkItem.catalog)
        var queue = items.makeIterator()
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<4 {
                    guard let item = queue.next() else { break }
                    group.addTaskUnlessCancelled {
                        await self.runCheckWorkItem(item, refresh: refresh, catalogBatch: catalogBatch, packageBatch: packageBatch)
                    }
                }
                while await group.next() != nil {
                    if !Task.isCancelled, let item = queue.next() {
                        group.addTaskUnlessCancelled {
                            await self.runCheckWorkItem(item, refresh: refresh, catalogBatch: catalogBatch, packageBatch: packageBatch)
                        }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                catalogBatch.cancel()
                packageBatch.cancel()
            }
        }
        return checkSession?.isComplete == true
    }

    private func refreshQueuedCatalog(_ url: URL, batch: CheckCatalogBatch) async {
        guard !Task.isCancelled else { return }
        var failed = false
        if registeredCatalogURLs().contains(url) {
            do {
                let entries = try await batch.read(url)
                guard !Task.isCancelled else { return }
                if entries.isEmpty { failed = true }
                else if registeredCatalogURLs().contains(url) {
                    _ = mergeSource(entries, refreshUntracked: true)
                    save()
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        guard var session = checkSession, session.remainingCatalogURLs.contains(url) else { return }
        session.completedCatalogURLs = (session.completedCatalogURLs ?? []) + [url]
        if failed { session.failedCatalogURLs = (session.failedCatalogURLs ?? []) + [url] }
        persist(session)
    }

    private func finishQueuedCheck(_ id: String) {
        guard var session = checkSession, session.orderedIDs.contains(id),
              !session.completedIDs.contains(id) else { return }
        session.completedIDs.append(id)
        if apps.contains(where: { $0.id == id && $0.monitorsUpdates }) {
            session.checkedIDs.append(id)
        } else if !session.skippedIDs.contains(id) {
            session.skippedIDs.append(id)
        }
        persist(session)
    }

    private func checkQueuedApp(_ id: String, refresh: Bool, catalogBatch: CheckCatalogBatch,
                                packageBatch: CheckPackageBatch) async {
        guard !Task.isCancelled else { return }
        guard apps.contains(where: { $0.id == id && $0.monitorsUpdates }) else {
            finishQueuedCheck(id)
            return
        }
        if pending.contains(id) {
            while pending.contains(id), !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { finishQueuedCheck(id) }
        } else if await check(id, refresh: refresh, catalogBatch: catalogBatch, packageBatch: packageBatch) {
            finishQueuedCheck(id)
        } else if !Task.isCancelled, !apps.contains(where: { $0.id == id && $0.monitorsUpdates }) {
            finishQueuedCheck(id)
        }
    }

    private func persist(_ session: CheckSession) {
        checkSession = session
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: checkSessionKey)
        }
        checkProgress = session.progress
        if #available(iOS 26.0, *), continuedCheckID != nil {
            ManualCheckContinuation.shared.report(completed: session.progress.overallCompleted,
                                                  total: session.progress.overallTotal)
        }
    }

    private func rememberCompletedCheck(_ session: CheckSession) {
        lastPeriodic = session.finishedAt ?? Date()
        defaults.set(lastPeriodic, forKey: "ipa-watch-last-periodic")
    }

    func setAutomatic(_ enabled: Bool) {
        automatic = enabled
        defaults.set(enabled, forKey: "ipa-watch-periodic")
        schedulePeriodic()
        if enabled { Task { await scheduleBackground() } }
        else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID) }
    }

    func setHomeScreenBadge(_ enabled: Bool) {
        homeScreenBadge = enabled
        defaults.set(enabled, forKey: "ipa-watch-home-screen-badge")
        syncHomeScreenBadge()
    }

    func setNotifications(_ enabled: Bool) async {
        guard !notificationActionInProgress else { return }
        notifications = enabled
        defaults.set(notifications, forKey: "ipa-watch-notifications")
        if enabled {
            notificationActionInProgress = true
            defer { notificationActionInProgress = false }
            await requestNotificationAccess()
            await syncNotifications(alerting: apps.map(\.id)).value
        } else {
            queuedAlerts.removeAll()
            syncNotifications()
        }
    }

    func testNotification() async {
        guard !notificationActionInProgress else { return }
        notificationActionInProgress = true
        defer { notificationActionInProgress = false }
        testNotificationStatus = nil
        await requestNotificationAccess()
        guard notificationAccess.canDeliver else {
            testNotificationStatus = "notificationsDenied"
            return
        }
        testNotificationStatus = "notification-test-scheduled"
        do { try await notificationDelivery.postTest() }
        catch { testNotificationStatus = "notification-test-failed" }
        syncNotifications()
    }

    func confirmTestDelivery() {
        testNotificationStatus = "notification-test-delivered"
    }

    private func requestNotificationAccess() async {
        let access = await notificationDelivery.settings()
        if access.authorization == .notDetermined || access.authorization == .provisional ||
            (access.authorization == .authorized && !access.badges) {
            do { try await notificationDelivery.requestPermission() }
            catch { notice = "notification-request-failed" }
        }
        notificationAccess = await notificationDelivery.settings()
    }

    @discardableResult
    func syncNotifications(alerting ids: [String] = []) -> Task<Void, Never> {
        notificationSyncNeeded = true
        queuedAlerts.formUnion(ids)
        if let notificationTask { return notificationTask }
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.flushNotifications()
        }
        notificationTask = task
        return task
    }

    @discardableResult
    private func syncHomeScreenBadge() -> Task<Void, Never> {
        let previous = badgeTask
        let task = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            let access = await notificationDelivery.settings()
            guard access.canBadge else {
                lastBadge = nil
                return
            }
            let count = homeScreenBadge ? updateCount : 0
            guard count != lastBadge else { return }
            do {
                try await notificationDelivery.setBadgeCount(count)
                lastBadge = count
            } catch {}
        }
        badgeTask = task
        return task
    }

    private func flushNotifications() async {
        while notificationSyncNeeded {
            notificationSyncNeeded = false
            let ids = queuedAlerts.sorted()
            queuedAlerts.removeAll()
            let access = await notificationDelivery.settings()
            notificationAccess = access
            await syncHomeScreenBadge().value
            guard notifications, access.canDeliver else { continue }
            for id in ids {
                guard notifications, let app = apps.first(where: { $0.id == id }), app.hasUpdate, app.monitorsUpdates, errors[id] == nil,
                      let release = app.release else { continue }
                let parts = app.releaseVersions(release)
                let pieces: [String?]
                if let rolling = release.rolling {
                    pieces = [release.tag, rolling.commit ?? rolling.fingerprint, rolling.version, rolling.build]
                } else {
                    pieces = [release.tag, release.build ?? parts.base?.build, release.tweakVersion,
                              release.tweakBuild ?? parts.tweak?.build]
                }
                let version = pieces.compactMap { $0 }.joined(separator: "\n")
                guard !app.wasNotified(about: version) else { continue }
                do {
                    try await notificationDelivery.postUpdate(UpdateNotice(
                        id: id + "\n" + version, appID: id, name: app.displayName,
                        installed: app.installedVersionLabel, version: app.notificationVersionLabel(release),
                        iconData: app.iconData, iconURL: app.iconURL))
                    if let index = apps.firstIndex(where: { $0.id == id }) {
                        apps[index].recordNotification(for: version)
                        save(syncBadge: false)
                    }
                } catch {
                    // A repeated successful release check can retry a failed notification submission.
                }
            }
        }
        notificationTask = nil
    }

    private func schedulePeriodic(resuming: Bool = false) {
        periodicTask?.cancel()
        periodicTask = nil
        guard isActive, automatic else { return }
        periodicTask = Task { [weak self] in
            if resuming { await self?.performPeriodic(minimumInterval: 300) }
            while !Task.isCancelled {
                guard let self else { return }
                await self.performPeriodic()
                do { try await Task.sleep(for: .seconds(60)) }
                catch { return }
            }
        }
    }

    private func performPeriodic(minimumInterval: TimeInterval = 1800) async {
        // Never start a fresh full check while an interrupted queue is waiting.
        if let session = checkSession, !session.isComplete { return }
        guard automatic, !checkingAll, pending.isEmpty, apps.contains(where: \.monitorsUpdates),
              lastPeriodic.map({ Date().timeIntervalSince($0) >= minimumInterval }) ?? true else { return }
        let start = Date()
        let completed = await checkBatch(apps.filter(\.monitorsUpdates).map(\.id))
        guard completed, !Task.isCancelled else { return }
        lastPeriodic = start
        defaults.set(start, forKey: "ipa-watch-last-periodic")
    }

    func runBackgroundCheck() async {
        await scheduleBackground()
        await performPeriodic()
    }

    private func scheduleBackground() async {
        guard automatic, apps.contains(where: \.monitorsUpdates) else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
            return
        }
        guard !backgroundSubmissionPending else { return }
        backgroundSubmissionPending = true
        defer { backgroundSubmissionPending = false }
        let requests: [BGTaskRequest] = await withCheckedContinuation { continuation in
            BGTaskScheduler.shared.getPendingTaskRequests { continuation.resume(returning: $0) }
        }
        guard automatic, apps.contains(where: \.monitorsUpdates),
              !requests.contains(where: { $0.identifier == Self.refreshID }) else { return }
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
            defaults.removeObject(forKey: hasToken ? authenticatedResetKey : resetKey)
        }
        let retryIDs = apps.filter { $0.retry == true && $0.monitorsUpdates }.map(\.id)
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

#if DEBUG
private final class CheckResumeFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requestCounts: [String: Int] = [:]

    static func requestCount(for path: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return requestCounts[path, default: 0]
    }

    static func reset() {
        lock.lock()
        requestCounts.removeAll()
        lock.unlock()
    }

    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, url.host == "api.github.com" else { return false }
        return url.path.hasPrefix("/repos/ipa-watch-fixture/resume-")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        Self.requestCounts[url.path, default: 0] += 1
        Self.lock.unlock()
        // Slow enough that the UI can observe an in-flight batch and a resume.
        let delay: TimeInterval = ProcessInfo.processInfo.arguments.contains("--test-check-resume-slow") ? 3 : 0.8
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped else { return }
            let name = url.path.split(separator: "/").dropLast().last.map(String.init) ?? "resume-1"
            let hasVerifiedVersion = ProcessInfo.processInfo.arguments.contains("--test-check-unverified")
                && ["resume-1", "resume-2"].contains(name)
            let payload = hasVerifiedVersion
                ? #"[{"tag_name":"1.0.1","html_url":"https://github.com/ipa-watch-fixture/\#(name)/releases/tag/1.0.1","draft":false,"prerelease":false,"assets":[{"name":"Fixture.ipa","browser_download_url":"\#(UpdateFixtureProtocol.keyReachAsset)"}]}]"#
                : #"[{"tag_name":"2.0","html_url":"https://github.com/ipa-watch-fixture/\#(name)/releases/tag/2.0","draft":false,"prerelease":false,"assets":[]}]"#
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

    override func stopLoading() { stopped = true }
}

private final class UpdateFixtureProtocol: URLProtocol {
    private static let keyReachReleasePath = "/repos/ahalotaibi/keyreach-releases/releases"
    fileprivate static let keyReachAsset = "https://github.com/ahalotaibi/KeyReach-Releases/releases/download/v1.0.1/KeyReach-1.0.1-unsigned.ipa"
    // Minimal synthetic IPA; only the actual bundle ID, marketing version and build are represented.
    private static let keyReachIPA = Data(base64Encoded: "UEsDBBQAAAAIAMZqjF14QuHBjgAAALoAAAAfAAAAUGF5bG9hZC9LZXlSZWFjaC5hcHAvSW5mby5wbGlzdEsqyMksLjEwuMLIxMzCysbOES8g7OzmVJqXkpPqkllckJNY6ZeYmxovIAQT9UxJzSvJTMtMLYoXkIIJBmfkF5WEpRYVZ+bnBZcUZealxwvwwySh4hHeqZVBqYnJGfECgimpZXrZqZVFIK5eUmpJYqihnoGeYZCxGYeguk1kdklHHwMYMDJCaAZOBlQwEQBQSwECFAAUAAAACADGaoxdeELhwY4AAAC6AAAAHwAAAAAAAAAAAAAAgAEAAAAAUGF5bG9hZC9LZXlSZWFjaC5hcHAvSW5mby5wbGlzdFBLBQYAAAAAAQABAE0AAADLAAAAAAA=")!

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        if url.absoluteString == keyReachAsset { return true }
        return url.host == "api.github.com" &&
            ["/repos/ipa-watch-fixture/test-app/releases", keyReachReleasePath].contains(url.path)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func send(_ url: URL, status: Int, headers: [String: String], data: Data) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                             headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        if url.absoluteString == Self.keyReachAsset {
            let archive = Self.keyReachIPA
            let bounds = request.value(forHTTPHeaderField: "Range")?.dropFirst(6)
                .split(separator: "-").compactMap { Int($0) } ?? []
            guard bounds.count == 2, bounds[0] >= 0, bounds[1] >= bounds[0], bounds[1] < archive.count else {
                send(url, status: 416, headers: [:], data: Data())
                return
            }
            let part = archive.subdata(in: bounds[0]..<(bounds[1] + 1))
            send(url, status: 206, headers: ["Content-Length": String(part.count),
                 "Content-Range": "bytes \(bounds[0])-\(bounds[1])/\(archive.count)"], data: part)
            return
        }
        let payload = url.path == Self.keyReachReleasePath
            ? #"[{"tag_name":"v1.0.1","html_url":"https://github.com/ahalotaibi/KeyReach-Releases/releases/tag/v1.0.1","draft":false,"prerelease":false,"assets":[{"name":"KeyReach-1.0.1-unsigned.ipa","browser_download_url":"\#(Self.keyReachAsset)"}]}]"#
            : #"[{"tag_name":"2.0","html_url":"https://github.com/ipa-watch-fixture/test-app/releases/tag/2.0","draft":false,"prerelease":false,"assets":[]}]"#
        if ProcessInfo.processInfo.arguments.contains("--test-check-motion") {
            // Keep the reaction observable before the deterministic fixture returns.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.send(url, status: 200, headers: ["Content-Type": "application/json"], data: Data(payload.utf8))
            }
        } else {
            send(url, status: 200, headers: ["Content-Type": "application/json"], data: Data(payload.utf8))
        }
    }

    override func stopLoading() {}
}
#endif
