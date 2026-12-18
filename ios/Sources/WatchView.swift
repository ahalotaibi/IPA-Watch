import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import AVFoundation
import PhotosUI
import ImageIO

// The system photo picker grants access to the selected image only. These bytes stay inside
// the app container and never go into releases, repositories, or network requests.
enum GlassPhotoDisk {
    private static func location() throws -> URL {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return folder.appendingPathComponent("glass-background.jpg")
    }

    static func resizedJPEG(_ bytes: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1920,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.91) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return jpeg
    }

    static func loadData() -> Data? {
        guard let url = try? location(),
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              bytes.count <= 12 * 1024 * 1024 else { return nil }
        return bytes
    }

    static func save(_ bytes: Data) throws {
        let url = try location()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }

    static func remove() throws {
        let url = try location()
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

// A non-generic result stops the Swift runtime decoding the entire List,
// photo background, toolbars and editor tree inside NavigationStack.init.
private struct WatchHomeNavigation: View {
    let content: AnyView

    var body: some View {
        NavigationStack { content }
    }
}

// Keep Settings' navigation generic independent of the List's internal type.
private struct WatchAddNavigation: View {
    let content: AnyView

    var body: some View {
        NavigationStack { content }
    }
}

private struct WatchSettingsNavigation: View {
    let content: AnyView

    var body: some View {
        NavigationStack { content }
    }
}

// A page reuses the root window's size and global origin. It must never resize
// the portrait to its own height (which repeats the visible top of the photo).
private struct WatchGlassViewportArtwork: View {
    let photo: UIImage?
    let viewport: CGSize
    let base: Color
    let light: Bool
    let opaque: Bool

    var body: some View {
        ZStack {
            base
            if !opaque, let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: viewport.width, height: viewport.height)
                    .clipped()
                LinearGradient(colors: light ? [.white.opacity(0.42), .white.opacity(0.60)]
                                      : [.black.opacity(0.37), .black.opacity(0.67)],
                               startPoint: .top, endPoint: .bottom)
            } else if !opaque {
                RadialGradient(colors: light ? [Color(red: 0.96, green: 0.99, blue: 0.99), .clear]
                                  : [Color(red: 0.13, green: 0.20, blue: 0.25), .clear],
                               center: UnitPoint(x: 0.82, y: 0.24), startRadius: 12, endRadius: 345)
                RadialGradient(colors: light ? [Color(red: 0.67, green: 0.80, blue: 0.83).opacity(0.66), .clear]
                                  : [Color(red: 0.07, green: 0.13, blue: 0.22), .clear],
                               center: UnitPoint(x: 0.10, y: 0.80), startRadius: 5, endRadius: 310)
            }
        }
        .frame(width: max(0, viewport.width), height: max(0, viewport.height))
        .clipped()
    }
}

private struct IPAWatchSystemSearch: ViewModifier {
    let enabled: Bool
    @Binding var text: String

    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.searchable(text: $text, prompt: Text("search-apps")) }
        else { content }
    }
}

struct WatchView: View {
    private static let tubeHausDownloadURL = URL(string: "https://github.com/biolend83/tubehaus/releases/download/app-v2.7.0/TubeHaus-2.7.0-ipad.ipa")!

    @ObservedObject private var ipaDownloads = BackgroundIPADownloads.shared
    @State private var downloadsStartedHere: Set<URL> = []

    private var tubeHausDownloadLink: some View {
        let asset = Release.Asset(name: "TubeHaus-2.7.0-ipad.ipa", url: Self.tubeHausDownloadURL)
        return VStack(alignment: .leading, spacing: 5) {
            if let transfer = ipaDownloads.transfers[asset.url] {
                switch transfer.status {
                case .downloading(let received, let total):
                    transferProgress(asset, received: received, total: total)
                        .accessibilityIdentifier("ipa-watch-tubehaus-progress")
                case .ready(let file):
                    readyIPAButton(file)
                case .failed:
                    Text("download-failed")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ipa-watch-tubehaus-download-error")
                    tubeHausStartButton(asset)
                }
            } else {
                tubeHausStartButton(asset)
            }
        }
    }

    private func tubeHausStartButton(_ asset: Release.Asset) -> some View {
        Button {
            downloadsStartedHere.insert(asset.url)
            ipaDownloads.start(asset, installer: .share)
        } label: {
            Label("Download IPA (2.7.0)", systemImage: "arrow.down.circle")
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("ipa-watch-tubehaus-download")
    }

    private enum Field: Hashable { case repository, version, token, bulk, source, website, discoveryBundle, addSearch, personalAIKey, personalAIBase, personalAIModel }
    private enum Page: Hashable { case add, apps, updates, settings }
    private enum ImportMode: String, Identifiable {
        case ipa, source, inventory, backup, pairing
        var id: Self { self }
    }
    private enum Presentation: Identifiable {
        case importFiles(ImportMode), shareIPA(URL), sourcePreview, discovery(String), manualSource(String)
        case installedVersion(InstalledVersionDraft)
        case buildVerificationDetails(String)
        case confirmInstallation(InstallConfirmation)
        case inventoryShortcutSetup
        case addSource

        var id: String {
            switch self {
            case .importFiles(let mode): return "import:" + mode.rawValue
            case .shareIPA(let url): return url.absoluteString
            case .sourcePreview: return "preview"
            case .installedVersion(let draft): return "version:" + draft.appID
            case .confirmInstallation(let item): return "confirm-install:" + item.id + ":" + item.version
            case .inventoryShortcutSetup: return "inventory-shortcut-setup"
            case .discovery(let id): return "discovery:" + id
            case .manualSource(let id): return "manual-source:" + id
            case .buildVerificationDetails(let id): return "unverified-build:" + id
            case .addSource: return "add-source"
            }
        }
    }
    private struct InstallConfirmation: Identifiable {
        let id: String
        let version: String
        var label: String? = nil
    }

    @State private var installConfirmationError: String?
    @ObservedObject var store: WatchStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @AppStorage("ipa-watch-palette") private var auroraPaletteSelection = AuroraPalette.aurora.rawValue
    private var auroraPalette: AuroraPalette {
        AuroraPalette(rawValue: auroraPaletteSelection) ?? .aurora
    }
    @AppStorage("ipa-watch-theme") private var themeSelection = ""
    @AppStorage("ipa-watch-glass-light") private var glassLightSelection = false
    @State private var glassPhotoSelection: PhotosPickerItem?
    @State private var glassCustomPhoto: UIImage?
    @State private var glassWindowFrame: CGRect?
    @State private var glassPhotoFailed = false
    @State private var glassPhotoLoading = false
    @AppStorage("ipa-watch-snow-lighting") private var snowLighting = SnowLighting.night
    @AppStorage("ipa-watch-lighthouse-accent") private var lighthouseAccentChoice = LighthouseAccent.gold
    @AppStorage(WatchLanguage.preference) private var languageChoice = ""

    private var theme: WatchTheme { Self.resolveTheme(selection: themeSelection, legacyAuroraEnabled: legacyThemePreference) }
    private var legacyThemePreference: Bool? {
        let defaults = UserDefaults.standard
        if let saved = defaults.object(forKey: "ipa-watch-aurora") as? Bool { return saved }
        // Existing installs that had not explicitly picked a theme used Aurora.
        return defaults.data(forKey: "ipa-watch-v1") == nil ? nil : true
    }

    private var usesCustomTheme: Bool { theme != .system }
    private var isGlassLight: Bool { theme == .glass && glassLightSelection }
    private var glassInk: Color {
        isGlassLight ? Color(red: 0.06, green: 0.12, blue: 0.15) : .white
    }
    @Environment(\.colorScheme) private var colorScheme
    private var isSystemDark: Bool { theme == .system && colorScheme == .dark }
    private var systemCharcoal: Color { Color(red: 0.115, green: 0.12, blue: 0.135) }
    private var isSnowDay: Bool { theme == .snow && snowLighting == .day }
    private var palette: AuroraPalette {
        switch theme {
        case .snow: .snow
        case .lighthouse: .lighthouse
        case .glass: .cyan
        case .system, .aurora: auroraPalette
        }
    }

    private enum LighthouseAccent: String {
        case gold, blue

        var color: Color {
            self == .gold ? Color(red: 1, green: 0.85, blue: 0.35)
                : Color(red: 0.53, green: 0.81, blue: 1)
        }

        var glass: Color {
            // Dark tinted glass: a small accent contribution preserves readability.
            self == .gold ? Color(red: 0.136, green: 0.148, blue: 0.134)
                : Color(red: 0.089, green: 0.144, blue: 0.199)
        }
    }

    private var themeAccent: Color {
        if theme == .glass {
            return isGlassLight ? Color(red: 0.13, green: 0.29, blue: 0.39)
                : Color(red: 0.76, green: 0.90, blue: 0.96)
        }
        if theme == .lighthouse { return lighthouseAccentChoice.color }
        if isSnowDay { return Color(red: 0.06, green: 0.28, blue: 0.47) }
        return usesCustomTheme ? palette.accent : .accentColor
    }

    private var lighthouseInk: Color { Color(red: 0.96, green: 0.95, blue: 0.92) }

    static func resolveTheme(selection: String, legacyAuroraEnabled: Bool?) -> WatchTheme {
        // Migrate retired themes only; keep Aurora/Snow/System and other valid presets.
        if selection == "midnightHalo" || selection == "neonHorizon" || selection == "cyberpunk" || selection == "neonPulse" || selection == "neonNightRoad" {
            return .aurora
        }
        if let parsed = WatchTheme(rawValue: selection) { return parsed }
        guard let legacyAuroraEnabled else { return .lighthouse }
        return legacyAuroraEnabled ? .aurora : .system
    }

    @ViewBuilder
    private var themeBackground: some View {
        switch theme {
        case .system:
            if isSystemDark { systemCharcoal.ignoresSafeArea() } else { EmptyView() }
        case .aurora: AuroraBackground(palette: palette)
        case .snow: SnowBackground(lighting: snowLighting)
        // A UIKit-backed navigation screen can cover its parent background.
        // Attach the playback surface inside the active screen.
        case .lighthouse: LighthouseBackground()
        // UIKit-backed NavigationStack can occlude the parent. Project the exact
        // same window-aligned crop into that screen, never scale relative to the page.
        case .glass: glassPageBackdrop
        }
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("ipa-watch-signer") private var signer = ""
    @State private var search = ""
    @State private var selectedInventoryApps = Set<String>()
    @State private var shortcutInventory = false
    @State private var shortcutOpenFailed = false
    #if IPA_WATCH_DIRECT_SCAN
    @State private var directInventory = false
    @State private var scanningDirectInventory = false
    @State private var directInventoryError: String?
    @State private var showingDirectPairingSetup = false
    @StateObject private var devicePairing = DevicePairing()
    @State private var showPairingConfirmation = false
    @State private var directInventoryNetwork: DirectInventoryNetwork = .unknown
    @State private var offeringMobileInventory = false
    @State private var waitingForMobileInventory = false
    @State private var automaticallyResumeMobileInventory = false
    @State private var completedMobileInventory = false
    #endif
    @AppStorage("ipa-watch-inventory-shortcut-ready") private var inventoryShortcutReady = false
    @State private var selectedSourceApps = Set<String>()
    @State private var confirmingTrackedReset = false
    @State private var backupDocument: WatchBackup?
    @State private var exportingBackup = false
    @FocusState private var field: Field?
    @State private var aiSearchMessage: String?
    @State private var discoveryBundle = ""
    @State private var openUpdateSources: Set<String> = []
    @State private var openAppDetailSections: Set<String> = []
    @State private var showUnverifiedBuilds = false
    @State private var catalogSearch: [String: String] = [:]
    @State private var openCatalogs: Set<String> = []
    @State private var localCatalogExpanded = false
    @State private var page = Page.apps
    @State private var repo = ""
    @State private var installed = ""
    @State private var channel: ReleaseChannel = .stable
    @State private var tokenInput = ""
    @State private var bulk = ""
    @State private var source = ""
    @State private var addSourceURL = ""
    @State private var addSourceError: String?
    @State private var addSourceBusy = false
    @State private var showSourceFilePicker = false
    @State private var bulkSourceInput = ""
    @State private var website = ""
    @State private var directIPA = false
    @State private var websiteMode = false
    private enum AppList: Hashable { case installed, available, updates }
    @State private var appList: AppList = .installed
    @State private var originFilter: AppOrigin?
    @State private var revealedRemovalID: String?
    @State private var focusedUpdate: String?
    @State private var savedVersionID: String?
    @State private var versionEditOrder: [String] = []
    @State private var pendingCatalogRemoval: String?
    @State private var presentation: Presentation?
    @State private var discoveryInput = ""
    @State private var manualChannel: ReleaseChannel = .stable
    @State private var manualRequest = UUID()
    @State private var manualResults: [DiscoveryCandidate]?
    @State private var validatingManualSource = false
    @State private var manualIdentityMismatch = false
    @State private var manualValidationError: String?
    @State private var selectedManualSource: URL?
    @State private var focusDiscovery: DiscoveryCandidate?
    @State private var pendingUnlink: String?
    @State private var sourceConflict = false
    @State private var downloadTasks: [URL: Task<Void, Never>] = [:]
    @State private var showcaseRoute: ShowcaseRoute?
    @State private var afterShowcaseDismiss: (() -> Void)?
    @AppStorage("ipa-watch-self-update-dismissed") private var dismissedSelfUpdate = ""
    @State private var selfUpdate: SelfUpdate?
    @State private var presentingSelfUpdate = false
    @State private var presentingWhatsNew = false
    @State private var showingAdvancedSettings = false
    @State private var showingNotificationSettings = false
    @State private var showingLibrarySettings = false
    @AppStorage(OpenRouterSearch.enabledKey) private var usePersonalAIKey = false
    @AppStorage(PersonalAIProvider.preference) private var personalAIProvider: PersonalAIProvider = .openRouter
    @AppStorage(PersonalAIProvider.groqModelPreference) private var groqModel = "openai/gpt-oss-20b"
    @AppStorage(PersonalAIProvider.customBasePreference) private var customAIBase = ""
    @AppStorage(PersonalAIProvider.customModelPreference) private var customAIModel = ""
    @State private var personalAIKeyDraft = ""
    @State private var personalAIDetailsExpanded: Bool?
    @State private var personalAICustomExpanded = false

    private var showPersonalAIDetails: Bool {
        personalAIDetailsExpanded ?? !personalAIKeySaved
    }
    @State private var personalAIKeySaved = false
    @State private var personalAIStatus: String?
    @State private var testingPersonalAI = false
    @State private var pendingAIConfirmation: PersonalAIConsentRequest?

    private var personalAIRoute: PersonalAIRoute? {
        let model = personalAIProvider == .groq ? groqModel : personalAIProvider == .custom ? customAIModel : ""
        return PersonalAIRoute(provider: personalAIProvider, model: model, base: customAIBase)
    }

    @State private var checkingSelfUpdate = false
    #if IPA_WATCH_PRIVATE_UPDATE_QA
    @AppStorage("ipa-watch-private-update-manifest") private var privateUpdateManifestURL = ""
    #endif
    @State private var selfUpdateStatus: String?
    @AppStorage("ipa-watch-self-update-snooze-until") private var selfUpdateSnoozeUntil: Double = 0
    @State private var nextSelfUpdateCheck = Date.distantPast

    var body: some View {
        presentedRoot
    }

    private var tabRoot: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .add:
                    if store.inventoryPreview != nil { installedAppsPreview }
                    else { addPage }
                case .apps, .updates: appsPage
                case .settings: settingsPage
                }
            }
            // Recreate UIKit-backed lists when their writing direction changes.
            .id(layoutDirection)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .mask {
                if usesCustomTheme && !reduceTransparency && field == nil {
                    // Blend only the last few points of scroll content into the
                    // underlying theme. Text must never draw through the tabs.
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.black)
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 12)
                    }
                } else {
                    Rectangle().fill(Color.black)
                }
            }
            if field == nil {
                HStack(spacing: 12) {
                    pageButton(.apps, title: "home-tab", icon: "house", identifier: "ipa-watch-apps-tab")
                    pageButton(.updates, title: "updates", icon: "arrow.down.circle",
                               identifier: "ipa-watch-updates-tab", count: store.updateCount)
                    pageButton(.add, title: "add-tab", icon: "plus.circle", identifier: "ipa-watch-add-tab")
                    pageButton(.settings, title: "settings", icon: "gearshape",
                               identifier: "ipa-watch-settings-tab")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background {
                    themeBarBackground.ignoresSafeArea(edges: .bottom)
                }
                .overlay(alignment: .top) {
                    if usesCustomTheme && theme != .glass {
                        Rectangle().fill(themeAccent.opacity(0.14)).frame(height: 0.5)
                    }
                }
            }
        }
        .background {
            if theme == .lighthouse {
                LighthouseBackground(stillOnly: true)
            } else if theme == .glass {
                glassBackdrop
            } else if theme == .snow && reduceTransparency {
                navigationBarBackground.ignoresSafeArea()
            } else {
                themeBackground
            }
        }
    }

    private var themedRoot: some View {
        tabRoot
        .onChange(of: page) { next in
            if next != .settings {
                showingNotificationSettings = false
                showingLibrarySettings = false
            }
            if next != .add {
                openSuggestedGroups.remove("suggested-featured")
                if selectedSuggestedGroup == "suggested-featured" { selectedSuggestedGroup = nil }
            }
        }
        .onChange(of: Set(store.apps.map(\.id))) { knownIDs in
            // Keep folder membership for any saved record, even if it is temporarily
            // missing a source or excluded from a filtered view. Only explicit app
            // deletion should remove it from a folder.
            guard !knownIDs.isEmpty else { return }
            let current = appFolders
            var folders = current
            for index in folders.indices { folders[index].appIDs.formIntersection(knownIDs) }
            if zip(current, folders).contains(where: { pair in pair.0.appIDs != pair.1.appIDs }) {
                saveAppFolders(folders)
            }
        }
        .tint(themeAccent)
        .preferredColorScheme(isSnowDay || isGlassLight ? .light : (usesCustomTheme ? .dark : nil))
    }

    private var updateRoot: some View {
        themedRoot
        .onReceive(ipaDownloads.$finishedDownload) { completed in
            guard let completed, downloadsStartedHere.remove(completed) != nil,
                  scenePhase == .active, presentation == nil,
                  case .ready(let file)? = ipaDownloads.transfers[completed]?.status else { return }
            showDownloadedIPA(file, assetURL: completed)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, Date() >= nextSelfUpdateCheck else { return }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-AppleLanguages"),
               ProcessInfo.processInfo.environment["IPA_WATCH_TEST_SELF_UPDATE_JSON"] == nil { return }
            #endif
            await checkForSelfUpdate(manual: false)
        }
        .alert("self-update-title", isPresented: $presentingSelfUpdate, presenting: selfUpdate) { update in
            if let installURL = update.installURL {
                Button("self-update-view") {
                    openURL(installURL)
                }
            } else if let assetURL = update.assetURL {
                Button("self-update-download") {
                    openURL(assetURL) { accepted in
                        if !accepted { openURL(update.page) }
                    }
                }
            }
            Button("whats-new") { presentingWhatsNew = true }
            Button("self-update-dismiss", role: .cancel) {
                dismissedSelfUpdate = update.id
                selfUpdateSnoozeUntil = Date().addingTimeInterval(24 * 3600).timeIntervalSince1970
            }
        } message: { update in
            let installed = appVersionDisplay
            let available = update.version
            Text("self-update-compare \(installed) \(available)")
        }
    }

    private func whatsNewRow(_ feature: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(themeAccent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: WatchLanguage.text("whats-new-beta-" + feature + "-title"))
                    .font(.headline)
                    .accessibilityIdentifier("ipa-watch-whats-new-" + feature)
                Text(verbatim: WatchLanguage.text("whats-new-beta-" + feature + "-detail"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8)
    }

    private var lifecycleRoot: some View {
        updateRoot
        .sheet(isPresented: $presentingWhatsNew) {
            NavigationStack {
                List {
                    Section {
                        Label {
                            Text(verbatim: WatchLanguage.text("whats-new-general-improvements"))
                                .accessibilityIdentifier("ipa-watch-whats-new-general-improvements")
                        } icon: {
                            Image(systemName: "wrench.and.screwdriver")
                                .foregroundStyle(themeAccent)
                                .accessibilityHidden(true)
                        }
                    } header: {
                        let version = appVersionDisplay
                        Text(verbatim: version.isEmpty
                             ? WatchLanguage.text("whats-new")
                             : String(format: WatchLanguage.text("whats-new-version-heading"), version))
                            .font(.headline)
                            .accessibilityIdentifier("ipa-watch-whats-new-heading")
                            .accessibilityAddTraits(.isHeader)
                            .textCase(nil)
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("whats-new")
                .navigationBarTitleDisplayMode(.inline)
                .tint(themeAccent)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("done") { presentingWhatsNew = false }
                    }
                }
            }
        }
        .onAppear {
            // Pin the resolved default on first launch; adding the first tracked
            // app afterwards must not cause the theme to change.
            if themeSelection.isEmpty { themeSelection = theme.rawValue }
        }
        .task(id: theme == .glass) {
            guard theme == .glass, glassCustomPhoto == nil else { return }
            // First render the static backdrop, before touching an optional image on disk.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            let data = await Task.detached(priority: .utility) {
                GlassPhotoDisk.loadData()
            }.value
            guard !Task.isCancelled, theme == .glass, glassCustomPhoto == nil,
                  !glassPhotoLoading, let data else { return }
            glassCustomPhoto = UIImage(data: data)
        }
        .task(id: glassPhotoSelection) {
            guard let item = glassPhotoSelection else { return }
            await loadGlassPhoto(item)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                manualFeedbackSuppressed = true
                clearManualCheckFeedback()
            }
        }
        .task(id: scenePhase) {
            store.setActive(scenePhase == .active)
            #if IPA_WATCH_DIRECT_SCAN
            resumeMobileInventoryWhenReady()
            #endif
            if scenePhase == .active, !showShortcutInventory() { presentPendingInstallIfPossible() }
        }
        #if IPA_WATCH_DIRECT_SCAN
        .onChange(of: devicePairing.message) { message in
            if message == "pairing-complete" { showPairingConfirmation = true }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if showPairingConfirmation {
                HStack {
                    Label("pairing-complete", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button { showPairingConfirmation = false } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("version-cancel"))
                }
                .font(.subheadline)
                .padding()
                .background(.regularMaterial)
            }
        }
        .task {
            for await network in DirectInventoryNetwork.changes() {
                directInventoryNetwork = network
                resumeMobileInventoryWhenReady()
            }
        }
        .alert("direct-scan-mobile-title", isPresented: $offeringMobileInventory) {
            Button("direct-scan-mobile-continue") {
                automaticallyResumeMobileInventory = directInventoryNetwork == .cellular
                directInventoryError = nil
                waitingForMobileInventory = true
            }
            Button("version-cancel", role: .cancel) {}
        } message: {
            Text("direct-scan-mobile-help")
        }
        #endif
    }

    private var observedRoot: some View {
        lifecycleRoot
        .onReceive(NotificationCenter.default.publisher(for: InventoryShortcut.received)) { _ in
            _ = showShortcutInventory()
        }
        .onChange(of: page) { _ in
            field = nil
            versionEditOrder = []
        }
        .onChange(of: appList) { _ in versionEditOrder = [] }
        .onChange(of: search) { _ in closedAppFoldersDuringSearch.removeAll() }
        .onReceive(store.$updateDestination) { id in
            guard let id, let app = store.apps.first(where: { $0.id == id }) else { return }
            focusedUpdate = id
            originFilter = nil
            appList = app.hasUpdate ? .updates : app.inMyApps ? .installed : .available
            search = ""
            page = app.hasUpdate ? .updates : .apps
            store.clearUpdateDestination()
        }
        .onReceive(NotificationCenter.default.publisher(for: SystemNotificationDelivery.testDelivered)) { _ in
            store.confirmTestDelivery()
        }
        .onReceive(NotificationCenter.default.publisher(for: SystemNotificationDelivery.updateDelivered)) { notification in
            if let name = notification.object as? String { store.updateDelivered(name) }
        }

        .onReceive(store.$sourcePreview) { entries in
            guard entries != nil else { return }
            selectedSourceApps = []
            presentation = .sourcePreview
        }
    }

    private var presentedRoot: some View {
        observedRoot
        .fileExporter(isPresented: $exportingBackup, document: backupDocument, contentType: .json,
                      defaultFilename: "IPA-Watch-Backup") { result in
            if case .failure = result { store.notice = "backup-invalid" }
        }
        .fullScreenCover(item: $showcaseRoute, onDismiss: {
            let next = afterShowcaseDismiss
            afterShowcaseDismiss = nil
            if let next { next() }
            else if scenePhase == .active { presentPendingInstallIfPossible() }
        }) { route in
            showcasePage(route)
        }
        .sheet(item: Binding(
            get: { showcaseRoute == nil ? presentation : nil },
            set: { if showcaseRoute == nil { presentation = $0 } }
        ), onDismiss: {
            store.dismissCatalogPreview()
            if store.sourcePreview != nil, presentation == nil { presentation = .sourcePreview }
            else if scenePhase == .active { presentPendingInstallIfPossible() }
        }) { item in
            presentationContent(item)
        }
        .confirmationDialog("remove-catalog", isPresented: Binding(
            get: { pendingCatalogRemoval != nil },
            set: { if !$0 { pendingCatalogRemoval = nil } }
        ), titleVisibility: .visible, presenting: pendingCatalogRemoval) { key in
            Button("remove-catalog", role: .destructive) { store.removeCatalog(key) }
        } message: { _ in
            Text("keep-tracked-apps")
        }
        .confirmationDialog("unlink-source", isPresented: Binding(
            get: { showcaseRoute == nil && pendingUnlink != nil }, set: { if !$0 { pendingUnlink = nil } }
        ), titleVisibility: .visible, presenting: pendingUnlink) { id in
            Button("unlink-source", role: .destructive) { store.unlinkUpdateSource(id) }
        } message: { _ in Text("unlink-keep-app") }

    }

    @ViewBuilder
    private func presentationContent(_ item: Presentation) -> some View {
        switch item {
        case .importFiles(let mode):
            VStack(spacing: 0) {
                Text(LocalizedStringKey(mode == .ipa ? "choose-ipa-file" : mode == .inventory ? "inventory-import" :
                                        mode == .pairing ? "direct-scan-pairing" :
                                        mode == .backup ? "backup-restore" : "source-file"))
                    .font(.headline).padding()
                Divider()
                ImportDocumentPicker(ipa: mode == .ipa) { urls in
                    presentation = nil
                    guard let urls else { return }
                    Task {
                        if mode == .pairing {
                            #if IPA_WATCH_DIRECT_SCAN
                            if let url = urls.first { await importDirectPairing(url) }
                            #endif
                            return
                        }
                        if mode == .backup {
                            if let url = urls.first { await store.restore(url) }
                            return
                        }
                        if mode == .inventory {
                            selectedInventoryApps.removeAll()
                            await store.importFiles(urls, isIPA: false, isInventory: true)
                            return
                        }
                        await store.importFiles(urls, isIPA: mode == .ipa)
                        if (store.importCount ?? 0) > 0 {
                            originFilter = nil
                            appList = .available
                            page = .apps
                        }
                    }
                }
                Button("import-close") { presentation = nil }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("ipa-watch-close-document-picker")
            }
        case .confirmInstallation(let item):
            NavigationStack {
                Form {
                    Text("confirm-installed \(item.label ?? item.version)")
                    Button {
                        installConfirmationError = store.markInstalled(item.id, version: item.version)
                        if installConfirmationError == nil { presentation = nil }
                    } label: {
                        Text("mark-installed").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("ipa-watch-install-confirm")
                    if let installConfirmationError {
                        Text(LocalizedStringKey(installConfirmationError))
                            .font(.footnote).foregroundStyle(.red)
                            .accessibilityIdentifier("ipa-watch-install-confirm-error")
                    }
                }
                .navigationTitle("mark-installed")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("cancel-source", role: .cancel) { presentation = nil }
                            .accessibilityIdentifier("ipa-watch-install-cancel")
                    }
                }
            }
            .onAppear { installConfirmationError = nil }
            .presentationDetents([.medium, .large])
        case .buildVerificationDetails(let id):
            buildVerificationDetails(id)
        case .addSource:
            addSourceSheet
        case .sourcePreview:
            NavigationStack {
                List(store.sourcePreview ?? []) { app in
                    Button {
                        if !selectedSourceApps.insert(app.id).inserted { selectedSourceApps.remove(app.id) }
                    } label: {
                        HStack {
                            AppIcon(app: app)
                            Text(app.displayName)
                            Spacer()
                            if selectedSourceApps.contains(app.id) { Image(systemName: "checkmark.circle.fill") }
                        }
                    }
                }
                .interactiveDismissDisabled()
                .navigationTitle("choose-source-apps")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("done") { presentation = nil; store.dismissSourcePreview() }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("add-all-catalog") {
                            store.importSelectedSource(Set((store.sourcePreview ?? []).map(\.id)))
                            presentation = nil
                            appList = .available
                            page = .apps
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("import-selected") {
                            store.importSelectedSource(selectedSourceApps)
                            presentation = nil
                            appList = .available
                            page = .apps
                        }.disabled(selectedSourceApps.isEmpty)
                    }
                }
            }
        case .discovery(let id):
            discoverySheet(id)
        case .manualSource(let id):
            manualSourceSheet(id)
        case .inventoryShortcutSetup:
            inventoryShortcutSetup
        case .installedVersion(let draft):
            InstalledVersionForm(initial: draft, tracksTweak: draft.tracksTweak,
                                 save: { version, build, tweak, tweakBuild in
                saveVersion(draft.appID, version: version, build: build, tweak: tweak, tweakBuild: tweakBuild)
            }, discover: {
                await store.discoverInstalledVersionChoices(draft.appID)
            }) {
                savedVersionID = draft.appID
            }
        case .shareIPA(let file):
            ActivitySheet(file: file)
                .presentationDetents([.medium, .large])
        }
    }

    private func pageButton(_ target: Page, title: LocalizedStringKey, icon: String, identifier: String,
                            count: Int = 0) -> some View {
        Button {
            page = target
        } label: {
            VStack(spacing: 4) {
                Group {
                    if theme == .system {
                        macDockIcon(target, selected: page == target)
                    } else {
                        Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                    }
                }
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count.formatted())
                                .font(.caption2.bold())
                                .padding(.horizontal, 4)
                                .foregroundStyle(.white)
                                .background(.red, in: Capsule())
                                .scaleEffect(target == .updates && updateBadgeExpanded && !reduceMotion ? 1.13 : 1)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: updateBadgeExpanded)
                                .offset(x: 12, y: -5)
                        }
                    }
                Text(title)
                    .font(.caption.weight(page == target ? .semibold : .regular))
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .contentShape(Rectangle())
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                if theme == .glass {
                    if page == target { glassSurface(shape, highlight: 0.095) }
                } else {
                    shape.fill(page == target ? themeAccent.opacity(0.14) : .clear)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(page == target ? themeAccent : Color.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(count > 0 ? count.formatted() : ""))
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(page == target ? [.isSelected] : [])
    }

    private func macDockIcon(_ target: Page, selected: Bool) -> some View {
        let style: (symbol: String, color: Color)
        switch target {
        case .apps: style = ("square.grid.2x2.fill", Color(red: 0.24, green: 0.53, blue: 0.92))
        case .updates: style = ("arrow.down.to.line", Color(red: 0.19, green: 0.60, blue: 0.48))
        case .add: style = ("plus", Color(red: 0.53, green: 0.36, blue: 0.80))
        case .settings: style = ("gearshape.fill", Color(red: 0.39, green: 0.43, blue: 0.53))
        }
        return Image(systemName: style.symbol)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 24)
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(LinearGradient(colors: [style.color, style.color.opacity(0.74)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.26), lineWidth: 0.75)
                    }
            }
            .offset(y: selected && !reduceMotion ? -3 : 0)
            .scaleEffect(selected && !reduceMotion ? 1.08 : 1)
            .animation(reduceMotion ? nil : .interpolatingSpring(stiffness: 240, damping: 11), value: selected)
            .accessibilityHidden(true)
    }

    @AppStorage("ipa-watch-app-folders") private var folderData = Data()
    @State private var folderDraftApps: Set<String> = []
    @State private var folderSearch = ""
    @State private var openFolderGroups: Set<String> = []
    @State private var closedFolderSearchGroups: Set<String> = []
    @State private var openAppFolders: Set<UUID> = []
    @State private var closedAppFoldersDuringSearch: Set<UUID> = []
    @State private var folderActionsID: UUID?
    @State private var folderRenameOnly = false
    @State private var editingAppFolder: UUID?
    @State private var appFolderName = ""
    @State private var showAppFolderEditor = false
    @State private var manualCheckStarted: Date?
    @State private var manualCheckSucceeded = false
    @State private var manualCheckCompleted = false
    @State private var manualFeedbackSuppressed = false
    @State private var updateBadgeExpanded = false
    @State private var manualFeedbackReset: Task<Void, Never>?
    @FocusState private var folderNameFocused: Bool

    private var appFolders: [MyAppFolder] {
        (try? JSONDecoder().decode([MyAppFolder].self, from: folderData)) ?? []
    }

    private func saveAppFolders(_ folders: [MyAppFolder]) {
        if let data = try? JSONEncoder().encode(folders) { folderData = data }
    }

    private func editAppFolder(_ folder: MyAppFolder? = nil, renameOnly: Bool = false) {
        editingAppFolder = folder?.id
        appFolderName = folder?.name ?? ""
        folderDraftApps = folder?.appIDs ?? []
        folderRenameOnly = renameOnly
        folderSearch = ""
        closedFolderSearchGroups = []
        let candidates = folderPickerApps(orderedCards(store.apps, list: .installed), editingID: folder?.id)
        let sections = folderPickerSections(candidates)
        var open = Set<String>()
        if let first = sections.first?.0 { open.insert(first) }
        if let folder {
            for (title, apps) in sections where apps.contains(where: { folder.appIDs.contains($0.id) }) {
                open.insert(title)
            }
        }
        openFolderGroups = open
        showAppFolderEditor = true
    }

    private func moveApp(_ id: String, to folderID: UUID?) {
        var folders = appFolders
        for index in folders.indices {
            folders[index].appIDs.remove(id)
            if folders[index].id == folderID { folders[index].appIDs.insert(id) }
        }
        saveAppFolders(folders)
    }

    private var usesFixedThemeHeader: Bool { usesCustomTheme && !reduceTransparency }

    private var manualCheckButton: some View {
        let status: LocalizedStringKey = manualCheckStarted != nil ? "checking" :
            manualCheckCompleted ? "check-complete" : ""
        return Button(action: beginManualCheck) {
            HStack(spacing: 6) {
                Group {
                    if let started = manualCheckStarted, scenePhase == .active, !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                            let elapsed = context.date.timeIntervalSince(started)
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(elapsed * 300))
                        }
                    } else {
                        Image(systemName: manualCheckSucceeded ? "checkmark" : "arrow.clockwise")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 17, height: 17)
                .accessibilityHidden(true)
                Text("refresh")
            }
        }
        .disabled(store.checkingAll || manualCheckStarted != nil)
        .accessibilityLabel(Text("refresh"))
        .accessibilityValue(Text(status))
        .accessibilityIdentifier("ipa-watch-check-all")
    }

    private func clearManualCheckFeedback() {
        manualFeedbackReset?.cancel()
        manualFeedbackReset = nil
        manualCheckSucceeded = false
        manualCheckCompleted = false
        updateBadgeExpanded = false
    }

    private func beginManualCheck() {
        guard manualCheckStarted == nil, !store.checkingAll else { return }
        clearManualCheckFeedback()
        showUnverifiedBuilds = false
        field = nil
        manualFeedbackSuppressed = false
        manualCheckStarted = Date()
        let priorUpdates = Set(store.apps.filter(\.hasUpdate).map(\.id))
        Task { @MainActor in
            let completed = await store.checkAll()
            manualCheckStarted = nil
            guard completed, !manualFeedbackSuppressed, scenePhase == .active,
                  let progress = store.checkProgress, !progress.active else { return }
            let checkedIDs = Set(progress.checkedIDs)
            let checked = store.apps.filter { checkedIDs.contains($0.id) }
            let verified = checked.filter { store.errors[$0.id] == nil && store.checkReviewReason($0) == nil }
            // The checkmark means a verified run, not merely a drained queue.
            manualCheckCompleted = !checked.isEmpty && verified.count == checkedIDs.count
            manualCheckSucceeded = manualCheckCompleted
            updateBadgeExpanded = !reduceMotion && verified.contains { $0.hasUpdate && !priorUpdates.contains($0.id) }

            if manualCheckSucceeded || updateBadgeExpanded {
                manualFeedbackReset = Task { @MainActor in
                    do {
                        try await Task.sleep(for: .milliseconds(175))
                        updateBadgeExpanded = false
                        try await Task.sleep(for: .milliseconds(1025))
                        manualCheckSucceeded = false
                    } catch {
                        // The next manual check or background transition already reset the cue.
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func fixedThemePage<Content: View>(_ title: LocalizedStringKey, showsCheck: Bool = false,
                                               @ViewBuilder content: () -> Content) -> some View {
        if usesFixedThemeHeader {
            VStack(spacing: 0) {
                HStack {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("ipa-watch-fixed-page-title")
                    Spacer(minLength: 12)
                    if showsCheck {
                        manualCheckButton
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background {
                    if theme == .glass { glassSurface(Rectangle(), highlight: 0.035) }
                }
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        } else {
            content()
        }
    }

    private var appsPage: some View {
        fixedThemePage("IPA Watch", showsCheck: true) {
            WatchHomeNavigation(content: appsNavigationContent)
        }
    }

    // Keep the NavigationStack root and its chrome shallow. An opaque some View
    // alone still carries the underlying associated type at runtime.
    private var appsRowBackdrop: AnyView { AnyView(themedListRowBackground) }
    private var appsPageBackdrop: AnyView { AnyView(themeBackground) }
    private var appsFolderEditorContent: AnyView { AnyView(appFolderEditor) }

    private var appsListContent: AnyView {
        let list = List {
            if usesFixedThemeHeader {
                if theme == .glass {
                    glassHomeSearch
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    TextField("search-apps", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("ipa-watch-search-apps")
                        .listRowBackground(appsRowBackdrop)
                }
            }
            if page == .apps {
                AnyView(glassDashboard)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if theme == .glass {
                checkActivity.listRowBackground(Color.clear)
            } else {
                checkActivity.listRowBackground(appsRowBackdrop)
            }
            trackedSection
        }
        return AnyView(list)
    }

    private var appsNavigationContent: AnyView {
        let list = appsListContent
        let screen = list
            .modifier(IPAWatchSystemSearch(enabled: !usesFixedThemeHeader, text: $search))
            .scrollContentBackground((usesCustomTheme || isSystemDark) ? .hidden : .visible)
            .background {
                appsPageBackdrop
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("IPA Watch")
            .toolbar(usesFixedThemeHeader ? .hidden : .automatic, for: .navigationBar)
            .toolbarBackground(navigationBarBackground, for: .navigationBar)
            .toolbarBackground(navigationBarVisibility, for: .navigationBar)
            .sheet(isPresented: $showAppFolderEditor) { appsFolderEditorContent }
            .toolbar {
                if !usesFixedThemeHeader {
                    ToolbarItem(placement: .primaryAction) {
                        manualCheckButton
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("done") { field = nil }
                }
            }
        return AnyView(screen)
    }

    @State private var suggestedSearch = ""
    @State private var manualAddExpanded = false
    @State private var aiAppSearchTask: Task<Void, Never>?
    @State private var aiAppResults: [DiscoveryCandidate]?
    @State private var aiAppSearchFailed = false

    private var addAIRoute: PersonalAIRoute? {
        guard usePersonalAIKey, let route = personalAIRoute,
              route.provider == .custom || PersonalAIKey.load(route) != nil else { return nil }
        return route
    }
    @State private var selectedSuggestedGroup: String?
    @State private var openSuggestedGroups: Set<String> = []
    @State private var closedSuggestedSearchGroups: Set<String> = []
    @State private var suggestedVersion = ""
    @State private var showSuggestedVersion = false
    @State private var suggestedDraft: (name: String, bundleID: String, url: URL, repo: String?)?
    @State private var suggestedPending: String?
    @State private var suggestedResult: String?
    @State private var onlineAppResults: [DiscoveryCandidate] = []
    @State private var onlineAppQuery: String?
    @State private var searchingOnlineApps = false
    @State private var onlineAppDraft: DiscoveryCandidate?
        private let suggestedApps = [
        ("WQFiles", "", "https://github.com/kolbicz/WQFiles"),
        ("WQ Toolkit", "", "https://github.com/MchinaMd57764/WQToolkit"),
        ("Regitela", "", "https://github.com/ichitaso/Regitela"),
        ("Feather", "", "https://github.com/claration/Feather"),
        ("SideInstaller", "", "https://github.com/FrizzleM/SideInstaller"),
        ("AltLoad", "com.mirazbakis.altload", "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json"),
        ("WireGuard", "", "https://apps.apple.com/kw/app/wireguard/id1441195209"),
        ("SideStore", "", "https://github.com/SideStore/SideStore"),
        ("SideTVstore", "io.github.hubzzzgr.SideStoreTV", "https://github.com/hubzzzgr/SideStore-tvOS"),
        ("StikDebug", "com.stik.stikdebug", "https://stikdebug.xyz/index.json"),
        ("StikPair", "", "https://github.com/StikDebug/StikPair"),
        ("GestaltX", "", "https://github.com/huamidev/GestaltX"),
        ("LiveContainer", "", "https://github.com/LiveContainer/LiveContainer"),
        ("ryP0", "", "https://github.com/Sami-Wali/ryP0"),
        ("LCSign", "", ""),
        ("Zeus", "app.reiko.zeus", "https://repo.getzeus.app/"),
        ("ESign Reborn", "dev.esignreborn.app", "https://esignreborn.com/source.json"),
        ("Carlizu", "", "https://apps.apple.com/us/app/carlizu/id6818243651"),
        ("CastCar", "", "https://apps.apple.com/us/app/castcar-watch-everything/id6834363699"),
        ("CarScreen", "", "https://apps.apple.com/us/app/carscreen-video-iptv/id6824029240"),
        ("APTV", "", "https://aptv.app"),
        ("Nuvio", "", "https://github.com/NuvioMedia/NuvioMobile"),
        ("Harbor", "", "https://github.com/fslalhaitham-crypto/harbor-on-ios-"),
        ("MovieBoxPro", "com.xd.mbp31", "https://www.movieboxpro.app/ipa"),
        ("CarCanvas", "com.carcanvas.wq", "https://linkpass888.github.io/Sideload/source.json"),
        ("Andarium", "", "https://raw.githubusercontent.com/imxieyi/Kernarium/main/sideload/source.json"),
        ("KeyReach", "dev.keyreach.beta", "https://github.com/ahalotaibi/KeyReach-Releases"),
        ("TubeHaus", "", "https://github.com/biolend83/tubehaus"),
        ("rootshell", "", "https://apps.apple.com/us/app/rootshell-local-terminal-ssh/id6755794662"),
        ("iCTRL", "", "https://github.com/OpenMinis/iCTRL"),
        ("Minis", "", ""),
        ("iSH", "app.ish.iSH", "https://community-apps.sidestore.io/sidecommunity.json"),
        ("iTorrent", "com.xitrix.iTorrent2", "https://github.com/XITRIX/iTorrent"),
        ("Stremio", "com.stremio.pal", "https://dl.strem.io/apple/altstore/source.json"),
        ("VidGrab", "com.t4mag0.vidgrab", "https://iamjhe08.github.io/repo/vidgrab-source.json"),
        ("Mori", "com.mori.downloader", "https://github.com/coflyn/Mori"),
        ("Husk", "com.husk.app", "https://itslevii.dev/repo.json"),
        ("ASJTok", "", "https://github.com/asjrx/ASJTok"),
        ("BHTikTok", "", "https://github.com/BandarHL/BHTikTok"),
        ("BHInstagram", "", "https://github.com/BandarHL/BHInstagram"),
        ("BHTwitter", "", "https://github.com/BandarHL/BHTwitter"),
        ("RyukGram", "com.burbn.instagram", "https://source.ryuksign.com/"),
        ("RyukGram (Duplicate)", "com.ryuk.ryukgram", "https://source.ryuksign.com/")
    ]

    private let featuredNames = ["KeyReach", "Andarium", "TubeHaus"]
    private let addFeaturedNames = ["KeyReach", "SideStore", "SideTVstore", "LiveContainer", "Feather", "Stremio", "Andarium", "TubeHaus", "AltLoad", "WireGuard"]

    private let suggestedGroups = [
        ("suggested-tools", ["WQFiles", "WQ Toolkit", "Regitela", "StikDebug", "StikPair", "GestaltX", "iCTRL", "rootshell", "Minis", "iSH", "iTorrent", "WireGuard"]),
        ("suggested-signing", ["SideStore", "Feather", "SideInstaller", "AltLoad", "LiveContainer", "ryP0", "LCSign", "Zeus", "ESign Reborn", "Husk"]),
        ("suggested-social", ["ASJTok", "BHTikTok", "BHInstagram", "BHTwitter", "RyukGram", "RyukGram (Duplicate)"]),
        ("suggested-entertainment", ["Stremio", "MovieBoxPro", "Nuvio", "Harbor", "VidGrab", "Mori"]),
        ("suggested-car", ["Carlizu", "CastCar", "CarScreen", "APTV", "CarCanvas"])
    ]

    private var suggestedAppsSection: some View {
        let query = suggestedSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = suggestedApps.indices.filter { index in
            let (name, bundle, _) = suggestedApps[index]
            return query.isEmpty || matchesAppSearch(query, fields: [name, bundle])
        }
        let featured = addFeaturedNames.compactMap { name in suggestedApps.firstIndex { $0.0 == name } }
        let filtering = selectedSuggestedGroup != nil
        let visible: [Int]
        if selectedSuggestedGroup == "suggested-featured" {
            visible = featured.filter { matches.contains($0) }
        } else if let selectedSuggestedGroup,
                  let names = suggestedGroups.first(where: { $0.0 == selectedSuggestedGroup })?.1 {
            visible = matches.filter { names.contains(suggestedApps[$0].0) }
        } else { visible = matches }
        return VStack(alignment: .leading, spacing: 7) {
            Text("suggested-apps").font(.subheadline.weight(.semibold))
                .foregroundStyle(themeAccent)
            if addAIRoute == nil { addSearchField }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    suggestedFilter("suggested-all", value: nil)
                    suggestedFilter("suggested-featured", value: "suggested-featured")
                    ForEach(suggestedGroups.indices, id: \.self) { index in
                        let title = suggestedGroups[index].0
                        suggestedFilter(title, value: title)
                    }
                }
            }
            Text("installed-version-help")
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.bottom, 4)
            if visible.isEmpty && (query.isEmpty || filtering) {
                Text("catalog-search-empty").font(.caption).foregroundStyle(.secondary)
            }
            if filtering {
                ForEach(visible, id: \.self) { index in
                    suggestedAppRow(index)
                }
            } else if query.isEmpty {
                suggestedDisclosure("suggested-featured", entries: featured, searching: false)
            }
            ForEach(suggestedGroups.indices, id: \.self) { groupIndex in
                let (title, names) = suggestedGroups[groupIndex]
                let entries = matches.filter { names.contains(suggestedApps[$0].0) }
                if !filtering && !entries.isEmpty {
                    suggestedDisclosure(title, entries: entries, searching: filtering || !query.isEmpty)
                }
            }
            if !query.isEmpty && !filtering {
                expandedAppSearch(query)
            }
            if let suggestedResult { Text(LocalizedStringKey(suggestedResult)).font(.caption) }
        }
    }

    private func expandedAppSearch(_ query: String) -> some View {
        let catalogs = matchingCatalogApps(store.apps, query: query)
        return VStack(alignment: .leading, spacing: 8) {
            if !catalogs.isEmpty {
                Text("catalog-search-saved").font(.caption.weight(.semibold))
                ForEach(catalogs) { app in
                    HStack {
                        AppIcon(app: app)
                        VStack(alignment: .leading, spacing: 3) {
                            let repositoryURL = [app.developerURL, app.sourceURL, app.latest?.assets.first?.url]
                                .compactMap { $0 }.first { $0.host?.lowercased() == "github.com" && $0.pathComponents.count >= 3 }
                            let repo = repositoryURL.map { $0.pathComponents.dropFirst().prefix(2).joined(separator: "/") }
                            let listedName = suggestedApps.first { suggestion in
                                repo.map { repository(suggestion.2) == $0.lowercased() } ?? false
                            }?.0
                            showcaseName(listedName ?? app.displayName, id: app.id) { catalogShowcase(app) }
                            if let repo, let url = URL(string: "https://github.com/" + repo) {
                                Link(repo, destination: url).font(.caption)
                            } else if let url = app.sourceURL {
                                Link(app.catalogTitle, destination: url).font(.caption)
                            } else {
                                Text(app.catalogTitle).font(.caption).foregroundStyle(.secondary)
                            }
                            if repo != nil && app.latest?.verifiedPackage == nil {
                                Text("catalog-search-identity-review").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if app.inMyApps || store.apps.contains(where: {
                            $0.inMyApps && $0.catalogVariant != nil && $0.catalogVariant == app.catalogVariant
                        }) {
                            Text("suggested-tracked").font(.caption)
                        } else {
                            Button("track-app") { store.trackApp(app.id) }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            Button("catalog-search-github") {
                field = nil
                searchingOnlineApps = true
                onlineAppQuery = query
                onlineAppResults = []
                Task {
                    onlineAppResults = await store.searchNewApps(query)
                    searchingOnlineApps = false
                }
            }.buttonStyle(.bordered).disabled(searchingOnlineApps || discoveryIdentity(query).count < 2)
            if onlineAppQuery == query {
                if searchingOnlineApps {
                    ProgressView("finding-source")
                } else if onlineAppResults.isEmpty {
                    Text("catalog-search-empty").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(onlineAppResults) { candidate in
                        let preview = TrackedApp(repo: candidate.repo ?? "", installed: "", latest: nil,
                                                 name: candidate.name, iconURL: candidate.iconURL, iconData: candidate.iconData)
                        HStack {
                            AppIcon(app: preview)
                            VStack(alignment: .leading, spacing: 3) {
                                showcaseName(candidate.name, id: candidate.name) { candidateShowcase(candidate) }
                                Link(candidate.repo ?? candidate.url.absoluteString, destination: candidate.url).font(.caption)
                                Text("review-discovery").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.apps.contains(where: { $0.inMyApps && $0.repo == candidate.repo }) {
                                Text("suggested-tracked").font(.caption)
                            } else {
                                Button("track-app") {
                                    suggestedVersion = ""
                                    suggestedDraft = nil
                                    onlineAppDraft = candidate
                                    showSuggestedVersion = true
                                }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
    }

    private var addSearchField: AddSearchFieldView {
        AddSearchFieldView(
            text: $suggestedSearch, focus: $field,
            fill: cardBackground ?? Color(uiColor: .secondarySystemGroupedBackground),
            foreground: themedFieldForeground,
            didEdit: {
                closedSuggestedSearchGroups.removeAll()
                clearAIAppSearch()
            }
        )
    }

    // Build 69 hit the main-thread stack guard while SwiftUI was expanding
    // the generic modifier chain of this field. Keep the input and its
    // decoration behind separate type boundaries.
    private struct AddSearchFieldView: View {
        @Binding var text: String
        let focus: FocusState<Field?>.Binding
        let fill: Color
        let foreground: Color
        let didEdit: () -> Void

        private var input: AnyView {
            AnyView(
                TextField("search-apps", text: $text)
                    .focused(focus, equals: .addSearch)
                    .submitLabel(.done)
                    .onSubmit { focus.wrappedValue = nil }
                    .accessibilityIdentifier("ipa-watch-add-search")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.plain)
            )
        }

        var body: some View {
            input
                .font(.subheadline)
                .padding(9)
                .background(fill, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(foreground)
                .onChange(of: text) { _ in didEdit() }
        }
    }

    private func clearAIAppSearch() {
        aiAppSearchTask?.cancel()
        aiAppSearchTask = nil
        aiAppResults = nil
        aiAppSearchFailed = false
    }

    private func startAIAppSearch(_ route: PersonalAIRoute) {
        let query = suggestedSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard addAIRoute == route, query.count >= 2 else { return }
        clearAIAppSearch()
        aiAppSearchTask = Task {
            do {
                let results = try await store.searchAppsWithAI(query, route: route)
                guard !Task.isCancelled else { return }
                aiAppResults = results
            } catch {
                guard !Task.isCancelled else { return }
                aiAppSearchFailed = true
            }
            aiAppSearchTask = nil
        }
    }

    private func aiAppSearchSection(_ route: PersonalAIRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            addSearchField
            HStack {
                Button("ai-app-search") {
                    field = nil
                    runPersonalAI(route, scope: .add) { startAIAppSearch($0) }
                }
                .buttonStyle(.bordered)
                .disabled(aiAppSearchTask != nil ||
                          suggestedSearch.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                .accessibilityIdentifier("ipa-watch-ai-app-search")
                if aiAppSearchTask != nil {
                    Button("cancel", action: clearAIAppSearch)
                }
            }
            if aiAppSearchTask != nil {
                ProgressView("finding-source")
            } else if aiAppSearchFailed {
                Text("ai-app-search-failed").font(.caption).foregroundStyle(.secondary)
            } else if let results = aiAppResults {
                if results.isEmpty {
                    Text("catalog-search-empty").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(results.indices, id: \.self) { index in
                    aiAppSearchResult(results[index])
                }
            }
        }
    }

    private func aiAppSearchResult(_ candidate: DiscoveryCandidate) -> some View {
        let preview = TrackedApp(repo: candidate.repo ?? "", installed: "", latest: nil,
                                 name: candidate.name, iconURL: candidate.iconURL, iconData: candidate.iconData)
        return addCard {
            HStack(alignment: .top) {
                AppIcon(app: preview)
                VStack(alignment: .leading, spacing: 4) {
                    showcaseName(candidate.name, id: candidate.name) { candidateShowcase(candidate) }
                    Link(candidate.repo ?? candidate.url.host ?? candidate.url.absoluteString,
                         destination: candidate.url).font(.caption)
                    if let website = candidate.release?.url, website != candidate.url, publicURL(website.absoluteString) != nil {
                        Link("ai-app-release", destination: website).font(.caption)
                    }
                    if let version = candidate.packageVersion ?? candidate.release?.versionLabel {
                        Text(version).font(.caption)
                    }
                    if let asset = candidate.packageAssetURL ?? candidate.release?.verifiedPackage?.assetURL,
                       publicURL(asset.absoluteString) != nil {
                        Link("ai-app-ipa-link", destination: asset).font(.caption)
                    }
                    if let developer = candidate.developer {
                        Text(developer).font(.caption)
                    }
                    if let bundle = candidate.bundleID {
                        Text(bundle).font(.caption)
                    } else {
                        Text("ai-app-identity-unverified").font(.caption)
                    }
                    Text(candidate.kind == .source ? "ai-app-catalog" : "review-discovery")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if let bundle = candidate.bundleID {
                let variant = sourceVariant(bundle, candidate.name)
                if store.apps.contains(where: { $0.inMyApps &&
                    ($0.catalogVariant == variant || $0.id == candidate.entry?.id) }) {
                    Text("suggested-tracked").font(.caption)
                } else if let entry = candidate.entry {
                    Button("track-app") { store.trackApp(entry.id) }.buttonStyle(.bordered)
                } else if candidate.repo != nil {
                    Button("track-app") {
                        suggestedVersion = ""
                        suggestedDraft = nil
                        onlineAppDraft = candidate
                        showSuggestedVersion = true
                    }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func suggestedFilter(_ title: String, value: String?) -> some View {
        let selected = selectedSuggestedGroup == value
        let accent = themeAccent
        return Button {
            selectedSuggestedGroup = value
            closedSuggestedSearchGroups.removeAll()
        } label: {
            Text(LocalizedStringKey(title))
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? accent : Color.secondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(accent.opacity(selected ? 0.26 : 0.08), in: Capsule())
                .overlay { Capsule().strokeBorder(accent.opacity(selected ? 0.72 : 0.22)) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func suggestedDisclosure(_ title: String, entries: [Int], searching: Bool) -> AnyView {
        let expanded = searching ? !closedSuggestedSearchGroups.contains(title) : openSuggestedGroups.contains(title)
        let accent = themeAccent
        let glow = usesCustomTheme ? palette.secondary : accent
        let symbol = ["suggested-featured": "star.fill", "suggested-tools": "wrench.and.screwdriver",
                      "suggested-signing": "signature", "suggested-social": "bubble.left.and.bubble.right",
                      "suggested-entertainment": "play.rectangle", "suggested-car": "car"][title] ?? "square.grid.2x2"
        let shape = RoundedRectangle(cornerRadius: 13)
        // Keep the SwiftUI metadata for the header and the rows separate.
        // Build 50 exhausted the main-thread stack while creating this disclosure.
        let header = AnyView(
            Button {
                if searching {
                    if expanded { closedSuggestedSearchGroups.insert(title) }
                    else { closedSuggestedSearchGroups.remove(title) }
                } else if expanded {
                    openSuggestedGroups.remove(title)
                } else {
                    openSuggestedGroups.insert(title)
                }
            } label: {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 32)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(title))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    Spacer()
                    Text(entries.count.formatted())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(expanded ? accent : .secondary)
                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 52)
                .background {
                    if theme == .glass {
                        glassSurface(shape, highlight: expanded ? 0.10 : 0.055)
                    } else {
                        shape.fill(LinearGradient(colors: [accent.opacity(expanded ? 0.23 : 0.10),
                                                           glow.opacity(expanded ? 0.14 : 0.05)],
                                                  startPoint: .leading, endPoint: .trailing))
                    }
                }
                .overlay {
                    shape.strokeBorder(theme == .glass ? .white.opacity(expanded ? 0.18 : 0.09)
                                                       : accent.opacity(expanded ? 0.62 : 0.26))
                }
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ipa-watch-suggested-group-" + title)
            .accessibilityValue(Text(LocalizedStringKey(expanded ? "source-options-expanded" : "source-options-collapsed")))
        )
        return AnyView(VStack(alignment: .leading, spacing: 8) {
            header
            if expanded {
                ForEach(entries, id: \.self) { index in
                    suggestedAppRow(index)
                        .padding(.horizontal, 10)
                }
            }
        })
    }

    private let suggestedCatalogIcons = [
        "AltLoad": "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/docs/assets/logo.png",
        "Carlizu": "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/45/a3/5e/45a35e58-0746-9f01-31d4-f1bf5c7b801d/AppIcon-0-0-1x_U007ephone-0-1-0-85-220.png/512x512bb.jpg",
        "CastCar": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/77/1a/f5/771af519-85d7-7ff0-cce0-367696f81be8/AppIcon-0-0-1x_U007ephone-0-1-85-220.png/512x512bb.jpg",
        "CarScreen": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/04/cb/a5/04cba508-c0d3-c13c-4d53-0d9ce17b43e3/AppIcon-0-0-1x_U007epad-0-1-85-220.png/512x512bb.jpg",
        "APTV": "https://cdn.wegic.ai/assets/onepage/thread/icon/95151e48-a608-418c-b3c5-298c98308aeb.png",
        "LCSign": "https://www.sign.lc/icon.png",
        "Andarium": "https://raw.githubusercontent.com/imxieyi/Kernarium/main/sideload/andarium.png",
        "TubeHaus": "https://raw.githubusercontent.com/biolend83/tubehaus/ios-app/ios/app/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
        "StikPair": "https://raw.githubusercontent.com/StikDebug/StikPair/main/App/Assets.xcassets/AppLogo.imageset/StikPair-iOS-Default-1024%401x.png",
        "ESign Reborn": "https://esignreborn.com/assets/icon.png",
        "StikDebug": "https://raw.githubusercontent.com/StikDebug/StikDebug/main/assets/StikDebug.png",
        "iSH": "https://ish.app/assets/icon-full.png",
        "iTorrent": "https://i.imgur.com/C3KwMP5.png",
        "Stremio": "https://i.imgur.com/ykZuH0r.png",
        "CarCanvas": "https://linkpass888.github.io/Sideload/assets/apps/carcanvas.png",
        "Mori": "https://raw.githubusercontent.com/coflyn/Mori/main/ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512%402x.png",
        "rootshell": "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/71/e6/9a/71e69a81-eee5-a79e-d5e3-405d9d1a8fd7/AppIcon-0-0-1x_U007epad-0-1-0-0-sRGB-85-220.png/512x512bb.jpg",
        "VidGrab": "https://iamjhe08.github.io/repo/icons/com.t4mag0.vidgrab-512.png",
        "Husk": "https://raw.githubusercontent.com/Leviidev/Husk/main/src/app/Husk/Assets.xcassets/AppIcon.appiconset/Icon-Default.png",
        "RyukGram": "https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/30/e5/f2/30e5f206-5a5b-c586-5d94-619f69c53448/Placeholder.mill/400x400bb-75.png",
        "RyukGram (Duplicate)": "https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/30/e5/f2/30e5f206-5a5b-c586-5d94-619f69c53448/Placeholder.mill/400x400bb-75.png"
    ]

    private func suggestedIcon(name: String, bundleID: String, source: String) -> some View {
        let repo = repository(source) ?? ""
        let iconApp = store.apps.first { item in
            discoveryIdentity(item.displayName) == discoveryIdentity(name) &&
                (!bundleID.isEmpty && item.bundleId?.lowercased() == bundleID.lowercased() ||
                 !repo.isEmpty && item.repo == repo)
        }
        let bundledIcons = ["Harbor": "HarborSuggestedIcon", "MovieBoxPro": "MovieBoxProSuggestedIcon", "Minis": "MinisSuggestedIcon", "KeyReach": "KeyReachSuggestedIcon"]
        let inlineIcon = iconApp?.iconData.flatMap { UIImage(data: $0) }
            ?? bundledIcons[name].flatMap { UIImage(named: $0) }
        let iconURL = suggestedCatalogIcons[name].flatMap { publicURL($0) }
            ?? iconApp?.displayIconURL ?? TrackedApp(repo: repo, installed: "", latest: nil).displayIconURL
        let accent = themeAccent
        return ZStack {
            RoundedRectangle(cornerRadius: 9).fill(accent.opacity(0.14))
            Image(systemName: "app").font(.system(size: 15, weight: .semibold)).foregroundStyle(accent)
            if let inlineIcon {
                Image(uiImage: inlineIcon).resizable().scaledToFill()
            } else if let iconURL {
                AsyncImage(url: iconURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }

    private func suggestedAppRow(_ index: Int) -> AnyView {
        let (name, bundleID, source) = suggestedApps[index]
        return AnyView(HStack(alignment: .center, spacing: 10) {
            Button { suggestedShowcase(index) } label: {
                suggestedIcon(name: name, bundleID: bundleID, source: source)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: name))
            suggestedAppControls(name: name, bundleID: bundleID, source: source, index: index)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if theme == .glass {
                glassSurface(RoundedRectangle(cornerRadius: 12, style: .continuous), highlight: 0.035)
            } else if let background = cardBackground {
                RoundedRectangle(cornerRadius: 12).fill(background)
            }
        })
    }

    private func suggestedAppControls(name: String, bundleID: String, source: String, index: Int) -> AnyView {
        if name == "LCSign" {
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                showcaseName(name, id: name) { suggestedShowcase(index) }
                lcSignAction(installed: store.apps.contains { $0.isLCSign && $0.isInstalled })
            })
        } else if let url = publicURL(source), isAppStoreURL(url) {
            return AnyView(HStack {
                showcaseName(name, id: name) { suggestedShowcase(index) }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Link("suggested-open-app-store", destination: url)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("ipa-watch-open-store-" + name)
                    if name == "CarScreen",
                       let beta = URL(string: "https://testflight.apple.com/join/qhSC25jc") {
                        Link("TestFlight", destination: beta)
                            .font(.caption)
                    }
                }
            })
        } else if let url = publicURL(source) {
            let repo = url.host == "github.com" ? repository(source) : nil
            return AnyView(HStack {
                VStack(alignment: .leading, spacing: 4) {
                    showcaseName(name, id: name) { suggestedShowcase(index) }
                    Link(url.host ?? source, destination: url).font(.caption2)
                    if repo == "biolend83/tubehaus" {
                        tubeHausDownloadLink.font(.caption)
                    }
                }
                Spacer()
                if repo == "stikdebug/stikpair" {
                    Text("suggested-archived").font(.caption2).foregroundStyle(.secondary)
                } else if suggestedPending == name {
                    ProgressView()
                } else if repo.map({ linked in store.apps.contains { $0.inMyApps && $0.repo == linked } })
                            ?? store.hasTrackedCatalogSuggestion(name: name, bundleID: bundleID, source: url) {
                    Text("suggested-tracked").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Button("track-app") {
                        suggestedVersion = ""
                        onlineAppDraft = nil
                        suggestedDraft = (name, bundleID, url, repo)
                        showSuggestedVersion = true
                    }.buttonStyle(.bordered).disabled(suggestedPending != nil)
                        .accessibilityIdentifier("ipa-watch-track-suggestion-" + bundleID)
                }
            })
        } else {
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                showcaseName(name, id: name) { suggestedShowcase(index) }
                Text("no-discovery-match").font(.caption2).foregroundStyle(.secondary)
            })
        }
    }

    private struct ShowcaseRoute: Identifiable {
        let app: TrackedApp
        var tracked = false
        var trackingAction: (() -> Void)? = nil
        var id: String { app.id }
    }

    private func presentShowcase(_ route: ShowcaseRoute) {
        field = nil
        if route.tracked {
            openAppDetailSections.removeAll()
            openUpdateSources.remove(route.app.id)
        }
        showcaseRoute = route
    }

    private func suggestedShowcase(_ index: Int) {
        let (name, bundle, address) = suggestedApps[index]
        let url = publicURL(address) ?? (name == "Minis" ? publicURL("https://openminis.app/") : nil)
        let repo = url?.host == "github.com" ? repository(address) : nil
        let iconData = name == "KeyReach" ? UIImage(named: "KeyReachSuggestedIcon")?.pngData() : nil
        let existing = store.apps.first { app in
            (repo != nil && app.repo.caseInsensitiveCompare(repo ?? "") == .orderedSame) ||
            (url != nil && app.sourceURL == url && app.catalogVariant == sourceVariant(bundle, name))
        }
        let tracked = repo != nil ? existing?.inMyApps == true :
            (url.map { store.hasTrackedCatalogSuggestion(name: name, bundleID: bundle, source: $0) } ?? false)
        let preview = TrackedApp(repo: repo ?? "", installed: existing?.installed ?? "", latest: existing?.latest,
                                 key: "showcase-suggestion:" + name, provider: repo == nil ? .website : .github,
                                 name: name, bundleId: bundle.isEmpty ? existing?.bundleId : bundle,
                                 developerName: existing?.developerName,
                                 iconURL: suggestedCatalogIcons[name].flatMap { publicURL($0) } ?? existing?.displayIconURL,
                                 iconData: iconData ?? existing?.iconData, sourceURL: url, showcase: existing?.showcase)
        var route = ShowcaseRoute(app: preview)
        if !tracked, let url, !isAppStoreURL(url), repo != "stikdebug/stikpair", repo != nil || !bundle.isEmpty {
            route.trackingAction = {
                suggestedVersion = ""
                onlineAppDraft = nil
                suggestedDraft = (name, bundle, url, repo)
                showSuggestedVersion = true
            }
        }
        presentShowcase(route)
    }

    private func candidateShowcase(_ candidate: DiscoveryCandidate) {
        let preview = candidate.entry ?? TrackedApp(repo: candidate.repo ?? "", installed: "", latest: candidate.release,
            key: "showcase-result:" + candidate.url.absoluteString + "|" + candidate.name,
            provider: candidate.kind, name: candidate.name, bundleId: candidate.bundleID,
            developerName: candidate.developer, iconURL: candidate.iconURL,
            iconData: candidate.iconData, sourceURL: candidate.url)
        var route = ShowcaseRoute(app: preview)
        let alreadyTracked = store.apps.contains { app in
            app.inMyApps && (app.id == candidate.entry?.id ||
                            (candidate.repo != nil && app.repo == candidate.repo) ||
                            (preview.catalogVariant != nil && app.catalogVariant == preview.catalogVariant))
        }
        if !alreadyTracked {
            if let entry = candidate.entry {
                route.trackingAction = { store.trackApp(entry.id) }
            } else if candidate.repo != nil && candidate.bundleID != nil {
                route.trackingAction = {
                    suggestedVersion = ""
                    suggestedDraft = nil
                    onlineAppDraft = candidate
                    showSuggestedVersion = true
                }
            }
        }
        presentShowcase(route)
    }

    private func catalogShowcase(_ app: TrackedApp) {
        var route = ShowcaseRoute(app: app)
        if !app.inMyApps && !store.apps.contains(where: {
            $0.inMyApps && $0.catalogVariant != nil && $0.catalogVariant == app.catalogVariant
        }) {
            route.trackingAction = { store.trackApp(app.id) }
        }
        presentShowcase(route)
    }

    private func showcaseName(_ name: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Image(systemName: "chevron.forward")
                    .font(.caption2.weight(.semibold)).foregroundStyle(themeAccent)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("ipa-watch-showcase-open-" + id)
    }

    private func showcasePage(_ route: ShowcaseRoute) -> AnyView {
        let app = route.tracked ? (store.apps.first { $0.id == route.app.id } ?? route.app) : route.app
        let settings = route.tracked ? AnyView(addCard { compactAppDetails(app) }) : nil
        let action: (() -> Void)?
        if route.tracked && app.canCheck { action = { Task { await store.check(app.id) } } }
        else if let track = route.trackingAction {
            action = { afterShowcaseDismiss = track; showcaseRoute = nil }
        } else { action = nil }
        return AnyView(NavigationStack {
            AppShowcasePage(app: app, tracked: route.tracked, busy: store.pending.contains(app.id),
                            settings: settings, action: action, load: { await store.showcaseMetadata(app) })
                .background { themeBackground }
                .tint(themeAccent)
                .navigationTitle("app-details")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { showcaseRoute = nil } label: {
                            Label(LocalizedStringKey(route.tracked ? "my-apps" : "add-tab"), systemImage: "chevron.backward")
                        }
                        .accessibilityIdentifier("ipa-watch-showcase-back")
                    }
                }
        }
        .preferredColorScheme(isSnowDay || isGlassLight ? .light : (usesCustomTheme ? .dark : nil))
        .sheet(item: $presentation) { item in presentationContent(item) }
        .confirmationDialog("unlink-source", isPresented: Binding(
            get: { pendingUnlink != nil },
            set: { if !$0 { pendingUnlink = nil } }
        ), titleVisibility: .visible, presenting: pendingUnlink) { id in
            Button("unlink-source", role: .destructive) { store.unlinkUpdateSource(id) }
        } message: { _ in Text("unlink-keep-app") })
    }

    private func saveSuggestedApp(installed: String) {
        if let candidate = onlineAppDraft {
            onlineAppDraft = nil
            if let id = store.trackSearchResult(candidate, installed: installed) {
                Task { await store.check(id) }
            }
            return
        }
        guard let draft = suggestedDraft else { return }
        suggestedDraft = nil
        suggestedPending = draft.name
        suggestedResult = nil
        Task {
            if let repo = draft.repo {
                if let id = store.add(repo, installed: installed, channel: .stable, name: draft.name) {
                    await store.check(id)
                }
            } else if !(await store.trackSuggestedApp(name: draft.name, bundleID: draft.bundleID,
                                                       source: draft.url, installed: installed)) {
                suggestedResult = "suggested-unavailable"
            }
            suggestedPending = nil
        }
    }

    private var addPage: some View {
        WatchAddNavigation(content: addNavigationContent)
    }

    private var addNavigationContent: AnyView {
        let screen = addScrollableContent
        .background {
            appsPageBackdrop
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("add-tab")
        .modifier(personalAIConfirmation(.add))
        .onDisappear(perform: clearAIAppSearch)
        .onChange(of: addAIRoute) { _ in clearAIAppSearch() }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarBackground(navigationBarBackground, for: .navigationBar)
        .toolbarBackground(navigationBarVisibility, for: .navigationBar)
        .alert("suggested-installed-title", isPresented: $showSuggestedVersion) {
            TextField("installed", text: $suggestedVersion)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("track-app") { saveSuggestedApp(installed: suggestedVersion) }
                .disabled(VersionParts(suggestedVersion) == nil)
            Button("suggested-track-without-version") { saveSuggestedApp(installed: "") }
            Button("cancel", role: .cancel) { suggestedDraft = nil; onlineAppDraft = nil }
        } message: {
            Text(onlineAppDraft?.url.absoluteString ?? suggestedDraft?.name ?? "")
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("done") { field = nil }
                    .accessibilityIdentifier("ipa-watch-add-keyboard-done")
            }
        }
        return AnyView(screen)
    }

    private var addScrollableContent: AnyView {
        AnyView(ScrollViewReader { proxy in
            let actions = [
                WatchLiquidChoice(id: "manual", title: Text("ai-app-manual-add"), icon: "square.and.pencil") {
                    manualAddExpanded = true
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
                            proxy.scrollTo("ipa-watch-manual-add-card", anchor: .top)
                        }
                    }
                },
                WatchLiquidChoice(id: "source", title: Text("add-update-source"), icon: "link.badge.plus",
                                  action: openAddSource)
            ]
            WatchAddLiquidHeader(content: addResultsPane, backdrop: addHeaderBackdrop, actions: actions)
        })
    }

    private var addHeaderBackdrop: AnyView {
        if theme == .glass { return AnyView(glassSurface(Rectangle(), highlight: 0.035)) }
        return AnyView(Color.clear)
    }

    private var addResultsPane: AnyView {
        AnyView(ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let route = addAIRoute { addAISectionBoundary(route) }
                addSuggestionsBoundary
                addManualBoundary.id("ipa-watch-manual-add-card")
                addImportBoundary
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        })
    }

    private func openAddSource() {
        addSourceURL = ""
        addSourceError = nil
        bulkSourceInput = ""
        store.dismissCatalogPreview()
        store.dismissSourceBatchReport()
        field = nil
        presentation = .addSource
    }

    // Keep the SwiftUI metadata and evaluation for each Add card independent.
    // In particular, avoid instantiating the imports and catalog trees together
    // just to open the tab with a saved AI configuration.
    private func addAISectionBoundary(_ route: PersonalAIRoute) -> AnyView {
        AnyView(addCard { aiAppSearchSection(route) })
    }

    private var addSuggestionsBoundary: AnyView {
        if usesCustomTheme && !reduceTransparency {
            return AnyView(suggestedAppsSection.frame(maxWidth: .infinity, alignment: .leading))
        }
        return AnyView(addCard { suggestedAppsSection })
    }

    private var addManualBoundary: AnyView {
        AnyView(addCard {
            if addAIRoute != nil {
                Button {
                    if manualAddExpanded { dismissSettingsKeyboard() }
                    manualAddExpanded.toggle()
                } label: {
                    Label("ai-app-manual-add", systemImage: manualAddExpanded ? "chevron.down" : "chevron.forward")
                }
                .accessibilityIdentifier("ipa-watch-manual-add")
                if manualAddExpanded { addSection.padding(.top, 8) }
            } else {
                addSection
            }
        })
    }

    private var addImportBoundary: AnyView {
        AnyView(addCard { importSection })
    }

    private func addCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                if theme == .glass { glassSurface(shape) }
                else { shape.fill(cardBackground ?? Color(uiColor: .secondarySystemGroupedBackground)) }
            }
    }

    private var settingsPage: some View {
        fixedThemePage("settings") {
            WatchSettingsNavigation(content: settingsNavigationContent)
        }
    }

    // Preserve actual section, row, toolbar and dialog identity while shortening
    // the Swift runtime metadata instantiated by the navigation root.
    private var settingsRowBackdrop: AnyView { AnyView(themedListRowBackground) }
    private var settingsPageBackdrop: AnyView { AnyView(themeBackground) }

    private var settingsLanguageRow: AnyView {
        let row = Picker("settings-language", selection: Binding(
            get: { WatchLanguage.resolve(languageChoice) },
            set: { languageChoice = $0.rawValue }
        )) {
            ForEach(WatchLanguage.allCases, id: \.self) { language in
                Text(verbatim: language.name).tag(language)
            }
        }.accessibilityIdentifier("ipa-watch-language-picker")
        return AnyView(row)
    }

    private var settingsThemeRow: AnyView {
        let choices: [(WatchTheme, LocalizedStringKey, String)] = [
            (.lighthouse, "theme-lighthouse", "light.beacon.max"),
            (.snow, "theme-snow", "snowflake"),
            (.aurora, "palette-aurora", "sparkles"),
            (.glass, "theme-glass", "photo"),
            (.system, "theme-system", "gearshape")
        ]
        let options: [WatchLiquidChoice] = choices.map { value, title, icon in
            WatchLiquidChoice(id: value.rawValue, title: Text(title), icon: icon, selected: theme == value) {
                themeSelection = value.rawValue
            }
        }
        let selected = options.first { $0.selected } ?? options[0]
        return AnyView(WatchLiquidThemeChooser(themes: options, selectedTheme: selected,
                                               details: settingsThemeDetails, detailGroupID: settingsThemeDetailID))
    }

    private var settingsThemeDetailID: String? {
        switch theme {
        case .lighthouse: "ipa-watch-lighthouse-accent-picker"
        case .snow: "ipa-watch-snow-lighting-picker"
        case .glass: "ipa-watch-glass-appearance"
        default: nil
        }
    }

    private var settingsThemeDetails: [WatchLiquidChoice] {
        switch theme {
        case .lighthouse:
            [
                WatchLiquidChoice(id: "gold", title: Text("lighthouse-accent-gold"), icon: "circle.fill", color: .yellow,
                                  selected: lighthouseAccentChoice == .gold) { lighthouseAccentChoice = .gold },
                WatchLiquidChoice(id: "blue", title: Text("lighthouse-accent-blue"), icon: "circle.fill", color: .blue,
                                  selected: lighthouseAccentChoice == .blue) { lighthouseAccentChoice = .blue }
            ]
        case .snow:
            [
                WatchLiquidChoice(id: "day", title: Text("snow-lighting-day"), icon: "sun.max.fill",
                                  selected: snowLighting == .day) { snowLighting = .day },
                WatchLiquidChoice(id: "night", title: Text("snow-lighting-night"), icon: "moon.stars.fill",
                                  selected: snowLighting == .night) { snowLighting = .night }
            ]
        case .glass:
            [
                WatchLiquidChoice(id: "dark", title: Text("glass-dark"), icon: "moon.fill",
                                  selected: !glassLightSelection) { glassLightSelection = false },
                WatchLiquidChoice(id: "light", title: Text("glass-light"), icon: "sun.max",
                                  selected: glassLightSelection) { glassLightSelection = true }
            ]
        default: []
        }
    }

    private var auroraColorRow: AnyView {
        AnyView(Menu {
            ForEach([AuroraPalette.aurora, .orange, .cyan, .black], id: \.rawValue) { option in
                Button {
                    auroraPaletteSelection = option.rawValue
                } label: {
                    if auroraPalette == option {
                        Label(LocalizedStringKey("palette-" + option.rawValue), systemImage: "checkmark")
                    } else {
                        Text(LocalizedStringKey("palette-" + option.rawValue))
                    }
                }
                .accessibilityIdentifier("ipa-watch-aurora-color-" + option.rawValue)
            }
        } label: {
            HStack {
                Text("theme-color").foregroundStyle(.primary)
                Spacer()
                Circle().fill(auroraPalette.accent).frame(width: 9, height: 9)
                Text(LocalizedStringKey("palette-" + auroraPalette.rawValue))
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
        }
        .accessibilityLabel(Text("theme-color"))
        .accessibilityValue(Text(LocalizedStringKey("palette-" + auroraPalette.rawValue)))
        .accessibilityIdentifier("ipa-watch-aurora-color-picker"))
    }

    private var settingsAppearanceSection: some View {
        Section {
            settingsLanguageRow.listRowBackground(settingsRowBackdrop)
            // A filled List row behind the selector would hide the scene even
            // if the capsule and expanding panel themselves are translucent.
            settingsThemeRow.listRowBackground(Color.clear)
            if theme == .aurora {
                auroraColorRow.listRowBackground(settingsRowBackdrop)
            } else if theme == .glass {
                glassAppearanceSettings.listRowBackground(settingsRowBackdrop)
            }
        } header: {
            HStack(spacing: 0) {
                if layoutDirection == .rightToLeft { Spacer(minLength: 0) }
                Text("appearance-settings")
                    .fixedSize(horizontal: true, vertical: false)
                    .environment(\.layoutDirection, layoutDirection)
                    .accessibilityIdentifier("ipa-watch-appearance-heading")
                if layoutDirection == .leftToRight { Spacer(minLength: 0) }
            }
            // List section headers can retain UIKit's horizontal alignment
            // when the app language changes inside the picker.
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func settingsDisclosureRow(_ title: LocalizedStringKey, expanded: Binding<Bool>,
                                       identifier: String) -> some View {
        Button {
            expanded.wrappedValue.toggle()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(Text(LocalizedStringKey(expanded.wrappedValue
            ? "source-options-expanded" : "source-options-collapsed")))
    }

    private var settingsListContent: AnyView {
        let list = List {
            settingsAppearanceSection
            notificationSection.listRowBackground(settingsRowBackdrop)
            #if IPA_WATCH_DIRECT_SCAN
            if #available(iOS 27.0, *) {
                Section("pairing-device") {
                    Button("pairing-device") { devicePairing.start() }
                        .disabled(devicePairing.running)
                    devicePairingStatus
                }.listRowBackground(settingsRowBackdrop)
            }
            #endif
            Section {
                settingsDisclosureRow("library-settings", expanded: $showingLibrarySettings,
                                      identifier: "ipa-watch-settings-library")
                if showingLibrarySettings {
                    Picker("preferred-signer", selection: $signer) {
                        Text("ask-each-time").tag("")
                        ForEach(SigningInstaller.allCases, id: \.self) { installer in
                            Text(LocalizedStringKey(installer.titleKey)).tag(String(describing: installer))
                        }
                    }
                    Button("backup-export") {
                        if let data = try? store.backup() {
                            backupDocument = WatchBackup(data: data)
                            exportingBackup = true
                        }
                    }
                    .accessibilityIdentifier("ipa-watch-backup-export")
                    Button("backup-restore") { presentation = .importFiles(.backup) }
                    Button("reset-my-apps", role: .destructive) { confirmingTrackedReset = true }
                        .disabled(store.checkingAll || !store.pending.isEmpty || store.importing ||
                                  !store.apps.contains(where: \.inMyApps))
                    if let notice = store.notice, notice.hasPrefix("backup-") { Text(LocalizedStringKey(notice)) }
                }
            }.listRowBackground(settingsRowBackdrop)
            personalAISection.listRowBackground(settingsRowBackdrop)
            Button {
                showingAdvancedSettings.toggle()
            } label: {
                HStack {
                    Text("advanced-settings")
                    Spacer()
                    Image(systemName: showingAdvancedSettings ? "chevron.down" : "chevron.forward")
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("ipa-watch-settings-advanced")
            .listRowBackground(settingsRowBackdrop)
            if showingAdvancedSettings {
                settingsSection.listRowBackground(settingsRowBackdrop)
            }
            aboutSection.listRowBackground(settingsRowBackdrop)
        }
        return AnyView(list)
    }

    private var settingsNavigationContent: AnyView {
        let list = settingsListContent
        let screen = list
            .scrollContentBackground((usesCustomTheme || isSystemDark) ? .hidden : .visible)
            .background {
                settingsPageBackdrop
            }
            .navigationTitle("settings")
            .toolbar(usesFixedThemeHeader ? .hidden : .automatic, for: .navigationBar)
            .toolbarBackground(navigationBarBackground, for: .navigationBar)
            .toolbarBackground(navigationBarVisibility, for: .navigationBar)
            .confirmationDialog("reset-my-apps", isPresented: $confirmingTrackedReset, titleVisibility: .visible) {
                Button("reset-my-apps", role: .destructive) {
                    store.resetTrackedApps()
                    revealedRemovalID = nil
                }
                Button("cancel-source", role: .cancel) {}
            } message: {
                Text("reset-my-apps-confirm")
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("done") { dismissSettingsKeyboard() }
                        .accessibilityIdentifier("ipa-watch-settings-keyboard-done")
                }
            }
        return AnyView(screen)
    }

    private var navigationBarVisibility: Visibility {
        if isSystemDark { return .visible }
        guard usesCustomTheme else { return .automatic }
        return reduceTransparency ? .visible : .hidden
    }

    private var navigationBarBackground: Color {
        if isSystemDark { return systemCharcoal }
        if theme == .glass { return glassBase }
        if isSnowDay { return Color(red: 0.77, green: 0.84, blue: 0.90) }
        return usesCustomTheme ? palette.base : Color(uiColor: .systemBackground)
    }

    private var glassBase: Color {
        isGlassLight ? Color(red: 0.83, green: 0.89, blue: 0.91) : Color(red: 0.035, green: 0.047, blue: 0.063)
    }

    private var glassOpaque: Color {
        isGlassLight ? Color(red: 0.87, green: 0.92, blue: 0.93) : Color(red: 0.08, green: 0.10, blue: 0.13)
    }

    private var backgroundPhotoForDisplay: UIImage? {
        #if targetEnvironment(simulator) && IPA_WATCH_RELEASE_QA
        if ProcessInfo.processInfo.environment["IPAWATCH_TEST_COLOR_BANDS"] == "1" {
            return Self.simulatedPhotoBands
        }
        #endif
        return glassCustomPhoto
    }

    #if targetEnvironment(simulator) && IPA_WATCH_RELEASE_QA
    private static let simulatedPhotoBands: UIImage = {
        let size = CGSize(width: 420, height: 930)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 162))
            UIColor.green.setFill()
            ctx.fill(CGRect(x: 0, y: 162, width: size.width, height: 380))
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 542, width: size.width, height: 388))
        }
    }()
    #endif

    private var glassBackdrop: some View {
        GeometryReader { proxy in
            let window = proxy.frame(in: .global)
            glassArtwork(in: window.size)
                .onAppear { rememberGlassWindow(window) }
                .onChange(of: window) { rememberGlassWindow($0) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func rememberGlassWindow(_ window: CGRect) {
        guard window.width > 0, window.height > 0, window != glassWindowFrame else { return }
        glassWindowFrame = window
    }

    private var glassPageBackdrop: some View {
        GeometryReader { proxy in
            let page = proxy.frame(in: .global)
            if let window = glassWindowFrame {
                glassArtwork(in: window.size)
                    .position(x: window.midX - page.minX, y: window.midY - page.minY)
            } else {
                glassBase
            }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glassArtwork(in viewport: CGSize) -> WatchGlassViewportArtwork {
        WatchGlassViewportArtwork(photo: reduceTransparency ? nil : backgroundPhotoForDisplay,
                                    viewport: viewport, base: glassBase,
                                    light: isGlassLight, opaque: reduceTransparency)
    }

    @ViewBuilder
    private var glassAppearanceSettings: some View {
        PhotosPicker(selection: $glassPhotoSelection, matching: .images) {
            Label(LocalizedStringKey(glassCustomPhoto == nil ? "glass-choose-photo" : "glass-change-photo"),
                  systemImage: "photo.on.rectangle")
        }
        .accessibilityIdentifier("ipa-watch-glass-choose-photo")
        .disabled(glassPhotoLoading)
        if glassPhotoLoading { ProgressView().controlSize(.small) }
        if glassCustomPhoto != nil {
            Button("glass-reset-photo", role: .destructive) {
                do {
                    try GlassPhotoDisk.remove()
                    glassPhotoSelection = nil
                    glassCustomPhoto = nil
                    glassPhotoFailed = false
                } catch { glassPhotoFailed = true }
            }
            .disabled(glassPhotoLoading)
            .accessibilityIdentifier("ipa-watch-glass-reset-photo")
        }
        if glassPhotoFailed {
            Text("glass-photo-error").font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor
    private func loadGlassPhoto(_ item: PhotosPickerItem) async {
        glassPhotoLoading = true
        glassPhotoFailed = false
        defer { glassPhotoLoading = false }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let resized = try await Task.detached(priority: .userInitiated) {
                try GlassPhotoDisk.resizedJPEG(original)
            }.value
            try Task.checkCancellation()
            try GlassPhotoDisk.save(resized)
            glassCustomPhoto = UIImage(data: resized)
        } catch is CancellationError {
            return
        } catch {
            glassPhotoFailed = true
        }
        glassPhotoSelection = nil
    }

    private var themedFieldForeground: Color {
        usesCustomTheme && !isSnowDay && !isGlassLight ? .white : .primary
    }

    @ViewBuilder
    private var themeBarBackground: some View {
        if !usesCustomTheme {
            isSystemDark ? systemCharcoal : Color(.systemGroupedBackground)
        } else if theme == .glass {
            glassSurface(Rectangle(), highlight: 0.035)
        } else if reduceTransparency {
            isSnowDay ? navigationBarBackground : palette.bar
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func glassSurface<S: Shape>(_ shape: S, highlight: Double = 0.07) -> some View {
        if reduceTransparency {
            shape.fill(glassOpaque)
        } else {
            shape.fill(.ultraThinMaterial)
                .opacity(isGlassLight ? 0.32 : 0.25)
                .overlay {
                    shape.fill(LinearGradient(colors: [.white.opacity(isGlassLight ? highlight * 1.35 : highlight),
                                                       .clear, .black.opacity(isGlassLight ? 0.025 : 0.065)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    shape.stroke(LinearGradient(stops: [.init(color: .white.opacity(0.47), location: 0),
                                                        .init(color: .white.opacity(0.18), location: 0.28),
                                                        .init(color: .white.opacity(0.06), location: 0.73),
                                                        .init(color: .white.opacity(0.19), location: 1)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing),
                                 lineWidth: 0.8)
                }
        }
    }

    @ViewBuilder
    private var themedListRowBackground: some View {
        if theme == .glass {
            // Leave rows in the same open backdrop instead of piling up frosted panels.
            if reduceTransparency { glassOpaque } else { Color.clear }
        } else {
            cardBackground
        }
    }

    private var cardBackground: Color? {
        if isSystemDark { return Color(red: 0.18, green: 0.19, blue: 0.21) }
        guard usesCustomTheme else { return nil }
        if isSnowDay {
            return Color(red: 0.90, green: 0.94, blue: 0.97).opacity(reduceTransparency ? 1 : 0.76)
        }
        if theme == .glass { return reduceTransparency ? glassOpaque : Color.white.opacity(0.065) }
        if reduceTransparency { return palette.card }
        if theme == .lighthouse { return lighthouseAccentChoice.glass.opacity(0.55) }
        return palette.card.opacity(0.56)
    }

    @MainActor
    private func checkForSelfUpdate(manual: Bool) async {
        guard !checkingSelfUpdate,
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return }
        checkingSelfUpdate = true
        selfUpdateStatus = nil
        defer { checkingSelfUpdate = false }
        nextSelfUpdateCheck = .now.addingTimeInterval(900)
        do {
            let result: SelfUpdate?
            #if IPA_WATCH_PRIVATE_UPDATE_QA
            let configured = privateUpdateManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !configured.isEmpty {
                guard let url = PrivateUpdateManifest.httpsURL(configured, fileType: "plist"),
                      let bundle = Bundle.main.bundleIdentifier else {
                    if manual { selfUpdateStatus = "private-update-invalid" }
                    return
                }
                result = try await PrivateUpdateManifest.check(url: url, installedVersion: version,
                                                               installedBuild: build, currentBundle: bundle)
            } else {
                result = try await SelfUpdate.check(installedVersion: version, installedBuild: build)
            }
            #elseif DEBUG
            if let fixture = ProcessInfo.processInfo.environment["IPA_WATCH_TEST_SELF_UPDATE_JSON"] {
                result = try SelfUpdate.available(in: Data(fixture.utf8), installedVersion: version, installedBuild: build)
            } else {
                result = try await SelfUpdate.check(installedVersion: version, installedBuild: build)
            }
            #else
            result = try await SelfUpdate.check(installedVersion: version, installedBuild: build)
            #endif
            try Task.checkCancellation()
            selfUpdate = result
            if let update = result {
                if manual || dismissedSelfUpdate != update.id ||
                   Date().timeIntervalSince1970 >= selfUpdateSnoozeUntil {
                    presentingSelfUpdate = true
                }
            } else if manual {
                selfUpdateStatus = "self-update-none"
            }
            nextSelfUpdateCheck = .now.addingTimeInterval(6 * 3600)
        } catch {
            if Task.isCancelled { nextSelfUpdateCheck = .distantPast }
            else if manual { selfUpdateStatus = "self-update-error" }
        }
    }

    private var appVersionDisplay: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func dismissSettingsKeyboard() {
        field = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func personalAIConfirmation(_ scope: PersonalAIConsentScope) -> PersonalAIConfirmation {
        let request = Binding<PersonalAIConsentRequest?>(
            get: { pendingAIConfirmation?.scope == scope ? pendingAIConfirmation : nil },
            set: { next in
                if let next, next.scope == scope { pendingAIConfirmation = next }
                else if pendingAIConfirmation?.scope == scope { pendingAIConfirmation = nil }
            }
        )
        return PersonalAIConfirmation(request: request) { approved in
            guard usePersonalAIKey, approved.route == personalAIRoute else { return }
            approved.action(approved.route)
        }
    }

    private func runPersonalAI(_ route: PersonalAIRoute, scope: PersonalAIConsentScope,
                               action: @escaping (PersonalAIRoute) -> Void) {
        if route.requiresConfirmation {
            pendingAIConfirmation = PersonalAIConsentRequest(scope: scope, route: route, action: action)
        } else {
            action(route)
        }
    }

    private var personalAISection: some View {
        Section("personal-ai-settings") {
            Toggle("personal-ai-toggle", isOn: $usePersonalAIKey)
                .accessibilityIdentifier("ipa-watch-personal-ai-toggle")
            if usePersonalAIKey {
                Button {
                    if showPersonalAIDetails { dismissSettingsKeyboard() }
                    personalAIDetailsExpanded = !showPersonalAIDetails
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(LocalizedStringKey(personalAIProvider.title))
                            Text(LocalizedStringKey(personalAIStatus == "personal-ai-test-ok"
                                ? "personal-ai-test-ok"
                                : personalAIKeySaved ? "personal-ai-key-untested" : "personal-ai-not-tested"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: showPersonalAIDetails ? "chevron.down" : "chevron.forward")
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ipa-watch-ai-details")
                .accessibilityValue(Text(LocalizedStringKey(showPersonalAIDetails ? "source-options-expanded" : "source-options-collapsed")))
                if showPersonalAIDetails {
                    Picker("personal-ai-provider", selection: $personalAIProvider) {
                        ForEach(PersonalAIProvider.allCases.filter { $0 != .custom || personalAIProvider == .custom }, id: \.self) { provider in
                            Text(LocalizedStringKey(provider == .custom ? "personal-ai-custom" : provider.title)).tag(provider)
                        }
                    }
                    if personalAIProvider == .groq {
                        Picker("personal-ai-model", selection: $groqModel) {
                            ForEach(PersonalAIProvider.groq.models, id: \.self) { model in
                                Text(verbatim: model).tag(model)
                            }
                        }
                    } else if let model = personalAIProvider.models.first {
                        LabeledContent("personal-ai-model", value: model)
                    }
                    Button {
                        if personalAICustomExpanded { dismissSettingsKeyboard() }
                        personalAICustomExpanded.toggle()
                    } label: {
                        Label("advanced-settings", systemImage: personalAICustomExpanded ? "chevron.down" : "chevron.forward")
                    }
                    .accessibilityIdentifier("ipa-watch-ai-custom-advanced")
                    if personalAICustomExpanded {
                        if personalAIProvider != .custom {
                            Button("personal-ai-custom") { personalAIProvider = .custom }
                        } else {
                            Text("personal-ai-custom-help").font(.caption).foregroundStyle(.secondary)
                            TextField("personal-ai-custom-base", text: $customAIBase)
                                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($field, equals: .personalAIBase)
                                .submitLabel(.done)
                                .onSubmit { dismissSettingsKeyboard() }
                                .accessibilityIdentifier("ipa-watch-ai-custom-base")
                            TextField("personal-ai-custom-model", text: $customAIModel)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($field, equals: .personalAIModel)
                                .submitLabel(.done)
                                .onSubmit { dismissSettingsKeyboard() }
                                .accessibilityIdentifier("ipa-watch-ai-custom-model")
                        }
                    }
                    Text("personal-ai-help").font(.caption).foregroundStyle(.secondary)
                    if let route = personalAIRoute {
                        LabeledContent("personal-ai-host", value: route.origin)
                        SecureField("personal-ai-key", text: $personalAIKeyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.password)
                            .focused($field, equals: .personalAIKey)
                            .submitLabel(.done)
                            .onSubmit { dismissSettingsKeyboard() }
                            .accessibilityIdentifier("ipa-watch-ai-key")
                        Button("save-source") {
                            dismissSettingsKeyboard()
                            guard let key = OpenRouterSearch.cleanKey(personalAIKeyDraft) else {
                                personalAIStatus = "personal-ai-invalid"
                                return
                            }
                            if PersonalAIKey.save(key, for: route) {
                                personalAIDetailsExpanded = true
                                personalAIKeyDraft = ""
                                personalAIKeySaved = true
                                personalAIStatus = "personal-ai-key-saved"
                            } else {
                                personalAIStatus = "personal-ai-key-storage"
                            }
                        }
                        .accessibilityIdentifier("ipa-watch-personal-ai-save")
                        .disabled(personalAIKeyDraft.isEmpty || testingPersonalAI)
                        Button("personal-ai-test") {
                            dismissSettingsKeyboard()
                            runPersonalAI(route, scope: .settings) { approved in
                                let key = PersonalAIKey.load(approved) ?? ""
                                testingPersonalAI = true
                                personalAIStatus = nil
                                Task {
                                    defer { testingPersonalAI = false }
                                    do {
                                        try await OpenRouterSearch(route: approved).testConnection(key: key, confirmedRoute: approved)
                                        personalAIStatus = "personal-ai-test-ok"
                                    } catch {
                                        personalAIStatus = (error as? OpenRouterSearch.Failure ?? .unavailable).rawValue
                                    }
                                }
                            }
                        }
                        .accessibilityIdentifier("ipa-watch-personal-ai-test")
                        .disabled((!personalAIKeySaved && route.provider != .custom) || testingPersonalAI)
                        .modifier(personalAIConfirmation(.settings))
                        if personalAIKeySaved {
                            Button("personal-ai-clear", role: .destructive) {
                                if PersonalAIKey.save(nil, for: route) {
                                    personalAIKeySaved = false
                                    personalAIKeyDraft = ""
                                    personalAIStatus = nil
                                } else {
                                    personalAIStatus = "personal-ai-key-storage"
                                }
                            }
                            .disabled(testingPersonalAI)
                        }
                    } else if personalAIProvider == .custom {
                        Text("personal-ai-invalid").font(.caption).foregroundStyle(.secondary)
                    }
                    if testingPersonalAI { ProgressView() }
                    if let status = personalAIStatus {
                        Text(LocalizedStringKey(status))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("ipa-watch-personal-ai-status")
                    }
                }
            }
        }
        .onAppear { personalAIKeySaved = personalAIRoute.flatMap { PersonalAIKey.load($0) } != nil }
        .onDisappear { personalAIDetailsExpanded = nil }
        .onChange(of: usePersonalAIKey) { enabled in
            guard !enabled else { return }
            dismissSettingsKeyboard()
            personalAIDetailsExpanded = nil
            personalAICustomExpanded = false
            personalAIKeyDraft = ""
            if pendingAIConfirmation?.scope == .settings { pendingAIConfirmation = nil }
        }
        .onChange(of: personalAIRoute) { route in
            personalAIKeyDraft = ""
            personalAIStatus = nil
            personalAIKeySaved = route.flatMap { PersonalAIKey.load($0) } != nil
        }
    }

    private var aboutSection: some View {
        Section("about-settings") {
            if !appVersionDisplay.isEmpty {
                LabeledContent("app-version") { Text(verbatim: appVersionDisplay) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("app-version"))
                    .accessibilityValue(Text(verbatim: appVersionDisplay))
                    .accessibilityIdentifier("ipa-watch-app-version")
                #if IPAWATCH_SHOW_BUILD_NUMBER
                if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                   !build.isEmpty {
                    LabeledContent("ipa-watch-build-number") { Text(verbatim: build) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("ipa-watch-build-number"))
                        .accessibilityValue(Text(verbatim: build))
                        .accessibilityIdentifier("ipa-watch-build-number")
                }
                #endif
                Button("whats-new") { presentingWhatsNew = true }
                    .accessibilityIdentifier("ipa-watch-whats-new")
            }
            Button {
                Task { await checkForSelfUpdate(manual: true) }
            } label: {
                HStack {
                    Text("self-update-check")
                    if checkingSelfUpdate {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(checkingSelfUpdate)
            .accessibilityIdentifier("ipa-watch-self-update-check")
            if let status = selfUpdateStatus {
                Text(LocalizedStringKey(status))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ipa-watch-self-update-status")
            }
            #if IPA_WATCH_PRIVATE_UPDATE_QA
            TextField("private-update-url", text: $privateUpdateManifestURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: privateUpdateManifestURL) { _ in
                    nextSelfUpdateCheck = .distantPast
                }
                .accessibilityIdentifier("ipa-watch-private-update-manifest")
            Text("private-update-note").font(.footnote).foregroundStyle(.secondary)
            #endif
            Link(destination: aboutRepositoryURL) {
                aboutActionRow("GitHub", icon: "star.fill", color: .yellow, subtitle: "about-github-star")
            }
            .accessibilityIdentifier("ipa-watch-github-star")

            ShareLink(item: aboutRepositoryURL) {
                aboutActionRow("about-share-app", icon: "square.and.arrow.up")
            }
            .accessibilityIdentifier("ipa-watch-about-share")

            HStack(spacing: 16) {
                developerSocialLink("X (Twitter)", icon: "about-x",
                                    url: URL(string: "https://x.com/3ameral3otaibi")!, id: "ipa-watch-developer-x")
                developerSocialLink("Reddit", icon: "about-reddit",
                                    url: URL(string: "https://www.reddit.com/user/3ameral3otaibi/")!, id: "ipa-watch-developer-reddit")
                developerSocialLink("GitHub", icon: "about-github",
                                    url: URL(string: "https://github.com/ahalotaibi")!, id: "ipa-watch-developer-profile")
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ipa-watch-developer-social-links")

            Text(verbatim: "created by 3amer al3otaibi")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .accessibilityIdentifier("ipa-watch-creator-credit")
        }
    }

    private func developerSocialLink(_ label: String, icon: String, url: URL, id: String) -> some View {
        Link(destination: url) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 23, height: 23)
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier(id)
    }

    private var aboutRepositoryURL: URL {
        URL(string: "https://github.com/ahalotaibi/IPA-Watch")!
    }

    private func aboutActionRow(_ title: LocalizedStringKey, icon: String, color: Color? = nil, subtitle: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(color ?? Color.primary)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private var addSection: some View {
        Group {
            Text("intro").font(.subheadline).foregroundStyle(.secondary)
            Picker("add-type", selection: $websiteMode) {
                Text("github-type").tag(false)
                Text("website-type").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: websiteMode) { _ in field = nil }
            if websiteMode {
                TextField("website", text: $website)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .foregroundStyle(themedFieldForeground)
                    .focused($field, equals: .website)
                    .submitLabel(.next)
                    .onSubmit { field = .version }
            } else {
                TextField("smart-link", text: $repo)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .foregroundStyle(themedFieldForeground)
                    .focused($field, equals: .repository)
                    .accessibilityIdentifier("ipa-watch-add-link")
                    .submitLabel(.next)
                    .onSubmit { field = .version }
            }
            TextField("installed", text: $installed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(themedFieldForeground)
                .focused($field, equals: .version)
                .submitLabel(.done)
                .onSubmit { if websiteMode { addWebsite() } else { addApp() } }
            if websiteMode {
                Toggle("website-direct", isOn: $directIPA)
                Button("website-add", action: addWebsite)
            } else {
                Picker("channel", selection: $channel) { channelOptions }
                Button("add", action: addApp)
            }
            if let notice = store.notice {
                Text(LocalizedStringKey(notice)).foregroundStyle(.secondary)
            }
        }
    }

    private var importSection: some View {
        Group {
            DisclosureGroup("imports") {
                Text("bulk").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $bulk)
                    .frame(minHeight: 78)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($field, equals: .bulk)
                    .accessibilityLabel(Text("bulk"))
                Button("bulk-add") {
                    field = nil
                    let input = bulk
                    if !bulkRepositories(input).isEmpty { bulk = "" }
                    appList = .available
                    Task { await store.importRepositories(input) }
                }
                TextField("source-url", text: $source)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .foregroundStyle(themedFieldForeground)
                    .focused($field, equals: .source)
                    .submitLabel(.go)
                    .onSubmit(importURL)
                Button("source-add", action: importURL)
            }
            .disabled(store.importing)
            importButton("source-file", icon: "doc.text", id: "ipa-watch-import-source") { selectFile(isIPA: false) }
            importButton("scan-installed", icon: "checklist", id: "ipa-watch-scan-installed-apps") {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--test-scan-preview") {
                    let rows = (0..<25).map { "Scan Fixture \($0)|org.ipawatch.scan-fixture\($0)|1.0" }
                    UserDefaults.standard.set(rows.joined(separator: "\n"), forKey: InventoryShortcut.pendingKey)
                    if showShortcutInventory() { return }
                }
                #endif
                #if IPA_WATCH_DIRECT_SCAN
                if DirectInventory.hasPairing { requestDirectInventory() }
                else { showingDirectPairingSetup = true }
                #else
                if inventoryShortcutReady { runInventoryShortcut() }
                else { presentation = .inventoryShortcutSetup }
                #endif
            }
            #if IPA_WATCH_DIRECT_SCAN
            .alert("direct-scan-setup-title", isPresented: $showingDirectPairingSetup) {
                if #available(iOS 27.0, *) {
                    Button("pairing-device") { page = .settings; devicePairing.start() }
                } else {
                    Button("direct-scan-pairing") { presentation = .importFiles(.pairing) }
                }
                Button("version-cancel", role: .cancel) {}
            } message: {
                if #available(iOS 27.0, *) {
                    Text("pairing-device-first")
                } else {
                    Text("direct-scan-setup-message")
                }
            }
            #endif
            Text("direct-scan-vpn").font(.caption).foregroundStyle(.secondary)
            #if IPA_WATCH_DIRECT_SCAN
            Text("direct-scan-cellular-hint").font(.caption).foregroundStyle(.secondary)
            if !DirectInventory.hasPairing {
                if #available(iOS 27.0, *) {
                    Text("pairing-device-first").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("direct-scan-pairing-help").font(.caption).foregroundStyle(.secondary)
                }
            }
            if scanningDirectInventory { ProgressView("direct-scan-loading") }
            mobileInventoryInstructions
            if let directInventoryError {
                Text(LocalizedStringKey(directInventoryError)).font(.caption).foregroundStyle(.secondary)
                if #available(iOS 27.0, *) {
                    if directInventoryError == DirectInventoryError.pairing.rawValue {
                        Button("pairing-device") { page = .settings; devicePairing.start() }
                            .buttonStyle(.borderless)
                    }
                } else {
                    Button("direct-scan-pairing") { presentation = .importFiles(.pairing) }
                        .buttonStyle(.borderless)
                }
            }
            #endif
            if inventoryShortcutReady {
                Button("scan-shortcut-setup") { presentation = .inventoryShortcutSetup }
                    .font(.caption).buttonStyle(.borderless)
            }
            if shortcutOpenFailed {
                Text("scan-shortcut-open-failed").font(.caption).foregroundStyle(.secondary)
            }
            importButton("import-inventory-file", icon: "doc.text", id: "ipa-watch-import-inventory") {
                field = nil
                shortcutInventory = false
                #if IPA_WATCH_DIRECT_SCAN
                directInventory = false
                #endif
                presentation = .importFiles(.inventory)
            }
            importButton("ipa-import", icon: "doc.zipper", id: "ipa-watch-import-ipa") { selectFile(isIPA: true) }
            if store.importing {
                ProgressView("importing")
            } else if let count = store.importCount {
                Text("Imported \(count) apps").foregroundStyle(.secondary)
                if store.importFailed > 0 {
                    Text("\(store.importFailed) files could not be read").foregroundStyle(.secondary)
                }
            } else if ["source-invalid", "source-unavailable", "source-too-large", "source-invalid-format",
                        "inventory-invalid"].contains(store.notice ?? "") {
                Text(LocalizedStringKey(store.notice ?? "")).foregroundStyle(.secondary)
            }
        }
    }

    private func importButton(_ title: LocalizedStringKey, icon: String, id: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityIdentifier(id)
        .disabled(store.importing)
    }

    private var settingsSection: some View {
        Section("github-settings") {
            DisclosureGroup {
                Text("token-help").font(.caption).foregroundStyle(.secondary)
                SecureField("token", text: $tokenInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($field, equals: .token)
                    .submitLabel(.done)
                    .onSubmit { dismissSettingsKeyboard() }
                Button("token-save") {
                    let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !token.isEmpty, token.count <= 256, !token.contains(where: { $0.isWhitespace }) else { return }
                    tokenInput = ""
                    dismissSettingsKeyboard()
                    store.setToken(token)
                }
                if store.hasToken {
                    Button("token-remove", role: .destructive) {
                        tokenInput = ""
                        store.setToken(nil)
                    }
                }
            } label: {
                Text("token").accessibilityIdentifier("ipa-watch-github-token")
            }
            .disabled(store.checkingAll || !store.pending.isEmpty)
            Text(LocalizedStringKey(store.hasToken ? "token-set" : "token-unset")).foregroundStyle(.secondary)
            if store.hasToken {
                Button("test-token") { Task { await store.testToken() } }.disabled(store.testingToken)
                if store.testingToken { ProgressView("checking") }
                if let quota = store.tokenQuota {
                    Text("GitHub authenticated · \(quota.remaining) of \(quota.limit) requests remaining")
                    LabeledContent("token-reset", value: Date(timeIntervalSince1970: quota.reset)
                        .formatted(date: .abbreviated, time: .shortened))
                }
                if let error = store.tokenTestError { Text(LocalizedStringKey(error)).foregroundStyle(.secondary) }
            }
            if let reset = store.blockedUntil, reset > .now {
                Text("GitHub API requests paused until \(reset.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var notificationSection: some View {
        Section {
            settingsDisclosureRow("notification-settings", expanded: $showingNotificationSettings,
                                  identifier: "ipa-watch-settings-notifications")
            if showingNotificationSettings {
                Toggle("notifications", isOn: Binding(get: { store.notifications }, set: { enabled in
                    Task { await store.setNotifications(enabled) }
                }))
                .disabled(store.notificationActionInProgress)
                .accessibilityIdentifier("ipa-watch-enable-notifications")
                Text(LocalizedStringKey(store.notificationAccess.summaryKey))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("ipa-watch-notification-permission")
                Toggle("home-screen-badge", isOn: Binding(
                    get: { store.homeScreenBadge }, set: { store.setHomeScreenBadge($0) }
                ))
                .accessibilityIdentifier("ipa-watch-enable-home-screen-badge")
                Text(LocalizedStringKey(store.homeScreenBadge && store.notificationAccess.canBadge ? "badges-on" : "badges-off"))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityValue(Text(store.lastBadge.map { String($0) } ?? ""))
                    .accessibilityIdentifier("ipa-watch-system-badge")
                Button("test-notification") { Task { await store.testNotification() } }
                    .accessibilityIdentifier("ipa-watch-test-notification")
                    .disabled(store.notificationActionInProgress)
                if let status = store.testNotificationStatus {
                    Text(LocalizedStringKey(status)).font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityIdentifier("ipa-watch-test-status")
                }
                if let name = store.deliveredUpdateName {
                    Text("Update alert sent for \(name)").font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("ipa-watch-delivered-update")
                }
                if store.notificationAccess.authorization != .notDetermined,
                   !store.notificationAccess.alerts || !store.notificationAccess.canBadge {
                    Button("open-notification-settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
                Toggle("automatic", isOn: Binding(get: { store.automatic }, set: store.setAutomatic))
                Text("background-check-help").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func buildVerificationDetails(_ id: String) -> AnyView {
        AnyView(NavigationStack {
            Form {
                if let app = store.apps.first(where: { $0.id == id }) {
                    compactAppDetails(app)
                }
            }
            .navigationTitle(store.apps.first(where: { $0.id == id })?.displayName ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("done") { presentation = nil }
                }
            }
        })
    }

    private func unverifiedBuildDisclosure(_ apps: [TrackedApp]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showUnverifiedBuilds.toggle()
            } label: {
                HStack {
                    Text(verbatim: String(format: WatchLanguage.text("check-matching-version-build-unverified"), apps.count))
                    Spacer(minLength: 8)
                    Image(systemName: showUnverifiedBuilds ? "chevron.down" : "chevron.forward")
                        .font(.caption)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ipa-watch-check-build-unverified")
            if showUnverifiedBuilds {
                ForEach(apps) { app in
                    Button {
                        openAppDetailSections.removeAll()
                        openUpdateSources.remove(app.id)
                        presentation = .buildVerificationDetails(app.id)
                    } label: {
                        HStack {
                            AppIcon(app: app)
                            Text(verbatim: app.displayName)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.forward")
                                .font(.caption)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: app.displayName))
                    .accessibilityIdentifier("ipa-watch-unverified-build-app-" + app.id)
                }
            }
        }
    }

    @ViewBuilder
    private var checkActivity: some View {
        if let progress = store.checkProgress {
            if progress.active {
                let position = progress.completed
                let checkingSources = progress.catalogTotal > 0 && position == progress.total
                let done = checkingSources ? progress.catalogsCompleted : position
                let total = checkingSources ? progress.catalogTotal : progress.total
                let label = checkingSources
                    ? String(format: WatchLanguage.text("check-sources-progress"), done, total)
                    : nil
                ProgressView(value: Double(progress.overallCompleted), total: Double(max(progress.overallTotal, 1))) {
                    if let label { Text(verbatim: label) }
                    else { Text("Checking \(position) of \(progress.total) apps") }
                }
                .accessibilityLabel(label.map { Text(verbatim: $0) } ?? Text("Checking \(position) of \(progress.total) apps"))
                .accessibilityIdentifier("ipa-watch-check-progress")
                if progress.catalogTotal > 0 && !checkingSources {
                    Text(verbatim: String(format: WatchLanguage.text("check-sources-progress"),
                                          progress.catalogsCompleted, progress.catalogTotal))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if position == progress.total - 1, store.pending.count == 1,
                   let id = store.pending.first, let last = store.apps.first(where: { $0.id == id }) {
                    Text(verbatim: last.displayName).font(.caption).foregroundStyle(.secondary)
                }
            } else if progress.total == 0 && progress.skippedIDs.isEmpty {
                Text("check-no-apps").foregroundStyle(.secondary)
            } else {
                let checked = progress.checkedIDs.compactMap { id in store.apps.first { $0.id == id } }
                let failed = checked.filter { store.checkReviewReason($0) != nil }
                let successful = checked.filter {
                    app in store.errors[app.id] == nil && store.checkReviewReason(app) == nil && app.release != nil
                }
                let verifiedUpdates = successful.filter(\.hasUpdate).count
                Text("Checked \(progress.completed) apps · \(verifiedUpdates) updates")
                    .accessibilityIdentifier("ipa-watch-check-summary")
                    #if DEBUG
                    .accessibilityValue(store.checkFixtureCompletion)
                    #endif
                let skipped = progress.skippedIDs.compactMap { id in
                    store.apps.first { $0.id == id && !progress.checkedIDs.contains(id) }
                }
                Text("Successful checks: \(successful.count)")
                let upToDate = successful.filter(isUpToDate).count
                let buildUnverified = successful.filter { app in
                    app.isInstalled && app.release.map { app.comparison(with: $0) == .buildUnverified } == true
                }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                Text("Up to date: \(upToDate)")
                    .accessibilityIdentifier("ipa-watch-check-up-to-date")
                if !buildUnverified.isEmpty {
                    unverifiedBuildDisclosure(buildUnverified)
                }
                Button("Available updates: \(verifiedUpdates)") { page = .updates }
                    .buttonStyle(.borderless)
                if !failed.isEmpty {
                    DisclosureGroup("\(failed.count) checks could not be verified") {
                        ForEach(failed) { app in checkFailureRow(app, reason: store.checkReviewReason(app)) }
                    }
                    .accessibilityIdentifier("ipa-watch-check-errors")
                }
                if !skipped.isEmpty {
                    DisclosureGroup("\(skipped.count) checks skipped") {
                        ForEach(skipped) { app in
                            checkFailureRow(app, reason: app.monitorUpdates == false ? "monitor-paused" :
                                !app.canCheck ? "no-check-source" : progress.skippedIDs.contains(app.id) ? "source-ready-to-check" : "comparison-unavailable")
                        }
                    }.accessibilityIdentifier("ipa-watch-check-skipped")
                }
            }
        }
        if let progress = store.checkProgress, !progress.active, progress.catalogTotal > 0 {
            Text(verbatim: String(format: WatchLanguage.text("check-sources-finished"),
                                  progress.catalogsCompleted - progress.catalogsFailed, progress.catalogTotal))
                .font(.caption).foregroundStyle(.secondary)
        }
        if let checked = store.lastSuccessfulCheck {
            LabeledContent("check-last-success", value: checked.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func checkFailureRow(_ app: TrackedApp, reason: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                AppIcon(app: app)
                Text(app.displayName).font(.headline)
            }
            if let error = reason ?? store.errors[app.id] { Text(LocalizedStringKey(error)) }
            if let error = store.errors[app.id] {
                if error == "ipa-package-selection-needed" || error == "combined-package-unverified" {
                    ipaVariantPicker(app)
                }
                if app.ipaReviewKey(error) != nil {
                    Button("ignore-ipa-review") { store.ignoreIPAReview(app.id) }
                        .buttonStyle(.borderless)
                }
            }
            if let source = app.sourceURL?.absoluteString ?? (app.kind == .github ? "https://github.com/" + app.repo : nil) {
                Text(source).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if app.kind == .github {
                Picker("channel", selection: Binding(
                    get: { app.selectedChannel },
                    set: { value in Task { await store.changeChannel(app.id, to: value) } }
                )) { channelOptions }
                    .disabled(store.pending.contains(app.id))
            } else {
                LabeledContent("channel") { Text("source-channel") }
            }
            VStack(alignment: .leading, spacing: 6) {
                if reason == "installed-unknown" || reason == "buildUnverified" || reason == "nightlyUnverified" ||
                    reason == "comparison-unavailable" {
                    InstalledVersionEditor(app: app, saved: savedVersionID == app.id) {
                        field = nil
                        savedVersionID = nil
                        presentation = .installedVersion(InstalledVersionDraft(appID: app.id, tracksTweak: app.tracksTweak,
                            version: app.installed, build: app.installedBuild ?? "",
                            tweak: app.installedTweak ?? "", tweakBuild: app.installedTweakBuild ?? ""))
                    }
                }
                Button("retry-check") { Task { await store.retryReportedCheck(app.id) } }
                    .disabled(store.pending.contains(app.id) || !app.canCheck)
                Button(LocalizedStringKey(!app.canCheck && store.sourceSuggestions[app.id]?.isEmpty == false ? "review-update-sources" : "find-source")) { openDiscovery(app.id) }
                if app.canCheck { Button("edit-check-source") { openManualSource(app.id, prefill: true) } }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
    }

    private var installedAppCount: Int { store.apps.filter(\.isInstalled).count }

    private func isUpToDate(_ app: TrackedApp) -> Bool {
        app.isInstalled && store.errors[app.id] == nil && store.checkReviewReason(app) == nil
            && app.release.map { app.comparison(with: $0).countsAsUpToDate } == true
    }

    private var upToDateAppCount: Int { store.apps.filter(isUpToDate).count }

    private var homeGlassLight: Bool {
        isGlassLight || isSnowDay || (theme == .system && !isSystemDark)
    }

    private var homeGlassInk: Color { homeGlassLight ? Color(red: 0.06, green: 0.12, blue: 0.15) : .white }

    private func homeGlassSurface<S: InsettableShape>(_ shape: S, highlight: Double = 0.07) -> some View {
        if theme == .glass { return AnyView(glassSurface(shape, highlight: highlight)) }
        if reduceTransparency {
            let base = homeGlassLight ? Color(uiColor: .secondarySystemGroupedBackground) : systemCharcoal
            return AnyView(shape.fill(base).overlay { shape.strokeBorder(homeGlassInk.opacity(0.23), lineWidth: 0.75) })
        }
        return AnyView(shape.fill(.ultraThinMaterial).opacity(homeGlassLight ? 0.66 : 0.38)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(highlight + 0.24),
                                                            homeGlassInk.opacity(0.12), .clear],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
            })
    }

    private var glassDashboard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 12) { glassMetrics }
            } else {
                HStack(spacing: 8) { glassMetrics }
                    .multilineTextAlignment(.center)
            }
        }
        .padding(6)
        .background { homeGlassSurface(shape, highlight: 0.095) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipa-watch-glass-summary")
    }

    @ViewBuilder
    private var glassMetrics: some View {
        let installedTint = homeGlassLight ? Color(red: 0.13, green: 0.31, blue: 0.49)
            : Color(red: 0.79, green: 0.87, blue: 0.97)
        let updatesTint = homeGlassLight ? Color(red: 0.45, green: 0.28, blue: 0.12)
            : Color(red: 0.96, green: 0.88, blue: 0.75)
        let currentTint = homeGlassLight ? Color(red: 0.08, green: 0.34, blue: 0.30)
            : Color(red: 0.77, green: 0.91, blue: 0.87)
        glassMetric(installedAppCount, title: "installed-apps", tint: installedTint,
                    identifier: "ipa-watch-glass-installed")
        Button { page = .updates } label: {
            glassMetric(store.updateCount, title: "updates", tint: updatesTint,
                        identifier: "ipa-watch-glass-updates-content")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("updates"))
        .accessibilityValue(Text(store.updateCount.formatted()))
        .accessibilityIdentifier("ipa-watch-glass-updates")
        glassMetric(upToDateAppCount, title: "current", tint: currentTint,
                    identifier: "ipa-watch-glass-current")
    }

    private func glassMetric(_ value: Int, title: LocalizedStringKey, tint: Color, identifier: String) -> some View {
        let tile = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return VStack(spacing: 3) {
            animatedGlassNumber(value)
                .font(.title.bold())
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(title)
                .font(.caption)
                .foregroundStyle(homeGlassInk.opacity(0.84))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .minimumScaleFactor(0.83)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 86)
        .background {
            if reduceTransparency {
                tile.fill(theme == .glass ? glassOpaque : (homeGlassLight
                    ? Color(uiColor: .secondarySystemGroupedBackground) : systemCharcoal))
                    .overlay { tile.fill(tint.opacity(0.08)) }
            } else {
                tile.fill(LinearGradient(colors: [tint.opacity(homeGlassLight ? 0.09 : 0.11), tint.opacity(0.018)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        tile.strokeBorder(LinearGradient(colors: [tint.opacity(0.31), .clear,
                                                                 .white.opacity(0.12)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing),
                                          lineWidth: 0.7)
                    }
            }
        }
        .contentShape(tile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value.formatted()))
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func animatedGlassNumber(_ value: Int) -> some View {
        if reduceMotion {
            Text(value.formatted())
        } else if #available(iOS 17.0, *) {
            Text(value.formatted())
                .contentTransition(.numericText(value: Double(value)))
                .animation(.easeInOut(duration: 0.22), value: value)
        } else {
            Text(value.formatted())
                .contentTransition(.numericText(countsDown: false))
                .animation(.easeInOut(duration: 0.22), value: value)
        }
    }

    private var glassHomeSearch: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(glassInk.opacity(0.73))
                .accessibilityHidden(true)
            TextField("search-apps", text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("ipa-watch-search-apps")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background { glassSurface(shape, highlight: 0.054) }
    }

    private var glassSourceTabs: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return HStack(spacing: 5) {
            glassSourceTab(.installed, title: "my-apps", identifier: "ipa-watch-glass-my-apps")
            glassSourceTab(.available, title: "sources-tab", identifier: "ipa-watch-glass-sources")
        }
        .padding(4)
        .background { homeGlassSurface(shape, highlight: 0.042) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipa-watch-app-list")
    }

    private func glassSourceTab(_ value: AppList, title: LocalizedStringKey, identifier: String) -> some View {
        let selected = appList == value
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) { appList = value }
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(homeGlassInk.opacity(selected ? 1 : 0.78))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(shape)
                .background {
                    if selected {
                        if reduceTransparency {
                            shape.fill(themeAccent.opacity(0.25))
                        } else {
                            homeGlassSurface(shape, highlight: 0.12)
                        }
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var trackedSection: some View {
        let count = store.updateCount
        let list: AppList = page == .updates ? .updates : appList == .updates ? .installed : appList
        let matching = store.apps.filter { search.isEmpty || $0.displayName.localizedCaseInsensitiveContains(search) }
        let folders = list == .installed ? appFolders : []
        let groupedIDs = Set(folders.flatMap(\.appIDs))
        let ordered = orderedCards(matching, list: list)
        let ungrouped = ordered.filter { !groupedIDs.contains($0.id) }
        let needsSetup = list == .installed ? matching.filter { !groupedIDs.contains($0.id) && !$0.canCheck && ($0.inMyApps || $0.kind == .ipa) } : []
        let needsSetupIDs = Set(needsSetup.map(\.id))
        return Section {
            if page == .apps {
                AnyView(glassSourceTabs)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if list == .available {
                catalogFolders(matching).listRowBackground(themedListRowBackground)
            } else if ordered.isEmpty && needsSetup.isEmpty && (folders.isEmpty || !search.isEmpty) {
                Text(LocalizedStringKey(list == .updates ? "no-updates" : "empty")).foregroundStyle(.secondary)
            } else {
                ForEach(folders) { folder in
                    let memberIDs = folder.appIDs
                    // Resolve by saved record ID so a folder can still show an app whose
                    // source is temporarily unavailable. Never invent missing records.
                    let members = store.apps.filter { app in
                        memberIDs.contains(app.id) && (search.isEmpty || app.displayName.localizedCaseInsensitiveContains(search))
                    }
                    let hasSavedMembers = store.apps.contains(where: { memberIDs.contains($0.id) })
                    if search.isEmpty || !members.isEmpty {
                        appFolderRow(folder, members: members, missingCount: search.isEmpty ? 0 : max(0, memberIDs.count - members.count))
                    } else if hasSavedMembers && search.isEmpty {
                        appFolderRow(folder, members: members, missingCount: 0)
                    }
                }
                if !needsSetup.isEmpty {
                    DisclosureGroup {
                        ForEach(needsSetup) { app in removableAppRow(app) }
                    } label: {
                        Text("apps-needing-source \(needsSetup.count)")
                    }
                    .listRowBackground(themedListRowBackground)
                }
                ForEach(ungrouped.filter { !needsSetupIDs.contains($0.id) }) { app in
                    Group {
                        if list == .installed { removableAppRow(app) }
                        else { appRow(app) }
                    }
                    .listRowBackground(usesCustomTheme ? Color.clear : nil)
                    .listRowSeparator(usesCustomTheme ? .hidden : .automatic)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                }
            }
        } header: {
            HStack {
                Text(LocalizedStringKey(list == .updates ? "updates" : list == .installed ? "my-apps" : "sources-tab"))
                if list == .installed {
                    Spacer()
                    Button { editAppFolder() } label: {
                        Label("folder-new", systemImage: "folder.badge.plus")
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("ipa-watch-folder-menu")
                }
                if list == .available {
                    Spacer()
                    Button(action: openAddSource) {
                        Label("add-update-source", systemImage: "plus.circle")
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("ipa-watch-add-source")
                }
                if list == .updates, count > 0 {
                    Text(count.formatted()).font(.caption.bold()).padding(.horizontal, 6)
                        .foregroundStyle(.white).background(.red, in: Capsule())
                        .accessibilityIdentifier("ipa-watch-updates-badge")
                }
            }
        }
    }

    @ViewBuilder
    private var addSourceSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("source-catalog-url", text: $addSourceURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(themedFieldForeground)
                        .accessibilityIdentifier("ipa-watch-add-source-url")
                    Button {
                        addSourceError = nil
                        addSourceBusy = true
                        Task {
                            addSourceError = await store.previewCatalogURL(addSourceURL)
                            addSourceBusy = false
                        }
                    } label: {
                        if addSourceBusy { ProgressView() } else { Text("preview-source") }
                    }
                    .disabled(addSourceBusy || addSourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("ipa-watch-source-preview")
                    Button("add-source-file") { showSourceFilePicker = true }
                        .disabled(addSourceBusy)
                        .accessibilityIdentifier("ipa-watch-source-file")
                }
                Section("paste-sources") {
                    Text("paste-sources-help")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $bulkSourceInput)
                        .frame(minHeight: 88)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel(Text("paste-sources-help"))
                        .accessibilityIdentifier("ipa-watch-bulk-sources")
                    Button {
                        Task {
                            await store.importCatalogURLs(bulkSourceInput)
                            if (store.sourceBatchReport?.saved ?? 0) > 0 { bulkSourceInput = "" }
                        }
                    } label: {
                        if store.sourceBatchBusy { ProgressView() } else { Text("import-sources") }
                    }
                    .disabled(store.sourceBatchBusy || bulkSourceInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("ipa-watch-bulk-sources-import")
                    if let report = store.sourceBatchReport {
                        Text(String(format: NSLocalizedString("sources-saved-count", comment: ""), report.saved))
                        if report.skipped > 0 {
                            Text(String(format: NSLocalizedString("sources-skipped-count", comment: ""), report.skipped))
                                .foregroundStyle(.secondary)
                        }
                        if !report.failures.isEmpty {
                            Text(String(format: NSLocalizedString("sources-failed-count", comment: ""), report.failures.count))
                                .foregroundStyle(.red)
                            ForEach(report.failures) { failure in
                                Text(verbatim: failure.url + " — " + NSLocalizedString(failure.reason, comment: ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let error = addSourceError {
                    Section {
                        Text(LocalizedStringKey(error))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("ipa-watch-source-error")
                    }
                }
                if let preview = store.catalogPreview {
                    Section("source-preview") {
                        LabeledContent("source-name") { Text(preview.name) }
                        LabeledContent("source-program-count") { Text(preview.count.formatted()) }
                    }
                    Section {
                        Button("add-source-save") {
                            store.saveCatalogPreview()
                            presentation = nil
                        }
                        .accessibilityIdentifier("ipa-watch-source-save")
                        Button("cancel", role: .cancel) {
                            store.dismissCatalogPreview()
                            presentation = nil
                        }
                    }
                }
            }
            .scrollContentBackground((usesCustomTheme || isSystemDark) ? .hidden : .visible)
            .background { themeBackground }
            .navigationTitle("add-update-source")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel") {
                        store.dismissCatalogPreview()
                        store.dismissSourceBatchReport()
                        presentation = nil
                    }
                }
            }
            .fileImporter(isPresented: $showSourceFilePicker, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    addSourceError = nil
                    addSourceBusy = true
                    Task {
                        addSourceError = await store.previewCatalogFile(url)
                        addSourceBusy = false
                    }
                case .failure:
                    addSourceError = "source-invalid-format"
                }
            }
        }
    }

    private func saveVersion(_ id: String, version: String, build: String, tweak: String, tweakBuild: String) -> String? {
        let list: AppList = page == .updates ? .updates : .installed
        let matching = store.apps.filter { search.isEmpty || $0.displayName.localizedCaseInsensitiveContains(search) }
        let order = orderedCards(matching, list: list).map(\.id)
        let error = store.saveInstalledVersion(id, version: version, build: build, tweak: tweak, tweakBuild: tweakBuild)
        if error == nil { versionEditOrder = order }
        return error
    }

    private func orderedCards(_ apps: [TrackedApp], list: AppList) -> [TrackedApp] {
        let retained = Set(versionEditOrder)
        let cards = apps.filter { list == .updates ? $0.hasUpdate || retained.contains($0.id) : $0.inMyApps }
        let preferred = cards.filter { $0.id == focusedUpdate } +
            cards.filter { $0.id != focusedUpdate && $0.hasUpdate } +
            cards.filter { $0.id != focusedUpdate && !$0.hasUpdate }
        let byID = Dictionary(preferred.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return versionEditOrder.compactMap { byID[$0] } + preferred.filter { !retained.contains($0.id) }
    }

    private func folderDisclosureLabel(
        _ title: Text, icon: String, count: Int, expanded: Bool, systemSource: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            if systemSource {
                Image(systemName: icon)
                    .foregroundStyle(Color(red: 0.27, green: 0.64, blue: 0.93).gradient)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: icon)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            title.lineLimit(1)
            Spacer(minLength: 8)
            Text(count.formatted())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            // SF Symbols mirrors the forward glyph in RTL. Swap the glyph
            // in Reduce Motion instead of rotating it.
            Image(systemName: expanded && reduceMotion ? "chevron.down" : "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(expanded && !reduceMotion ? (layoutDirection == .rightToLeft ? -90 : 90) : 0))
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var folderDisclosureAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.20)
    }

    @ViewBuilder
    private func catalogFolders(_ matching: [TrackedApp]) -> some View {
        let entries = matching.filter { $0.catalogGroup != nil }
        let groups = Dictionary(grouping: entries, by: { $0.catalogGroup ?? "" })
        let local = matching.filter { $0.kind == .ipa && !$0.inMyApps }
        let counts = store.apps.reduce(into: [String: Int]()) { counts, app in
            if let group = app.catalogGroup { counts[group, default: 0] += 1 }
        }
        ForEach(groups.keys.sorted(), id: \.self) { key in
            let apps = groups[key] ?? []
            let name = apps.first?.catalogTitle ?? ""
            let expanded = openCatalogs.contains(key)
            Button {
                withAnimation(folderDisclosureAnimation) {
                    if expanded { openCatalogs.remove(key) } else { openCatalogs.insert(key) }
                }
            } label: {
                folderDisclosureLabel(Text(name), icon: theme == .system ? "folder.fill" : "folder",
                                      count: counts[key] ?? apps.count, expanded: expanded, systemSource: theme == .system)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("ipa-watch-source-folder-toggle-" + key)
            .accessibilityValue(Text(LocalizedStringKey(expanded ? "source-options-expanded" : "source-options-collapsed")))
            if expanded {
                catalogFolderContents(apps, key: key)
            }
        }
        if !local.isEmpty {
            Button {
                withAnimation(folderDisclosureAnimation) { localCatalogExpanded.toggle() }
            } label: {
                folderDisclosureLabel(Text("local-catalog"), icon: "tray.and.arrow.down",
                                      count: store.apps.filter { $0.kind == .ipa && !$0.inMyApps }.count,
                                      expanded: localCatalogExpanded)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("ipa-watch-local-source-folder-toggle")
            .accessibilityValue(Text(LocalizedStringKey(localCatalogExpanded ? "source-options-expanded" : "source-options-collapsed")))
            if localCatalogExpanded { catalogSearchResults(local, key: "local-ipa") }
        }
        if groups.isEmpty && local.isEmpty {
            Text("empty-sources").foregroundStyle(.secondary)
        }
        if store.notice == "already-tracked" { Text("already-tracked").foregroundStyle(.secondary) }
        if store.notice == "source-saved" { Text("source-saved").foregroundStyle(.secondary) }
    }

    @ViewBuilder
    private func catalogFolderContents(_ apps: [TrackedApp], key: String) -> some View {
        catalogSearchResults(apps, key: key)
        Button("remove-catalog", role: .destructive) { pendingCatalogRemoval = key }
            .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func catalogSearchResults(_ apps: [TrackedApp], key: String) -> some View {
        let query = (catalogSearch[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let results = apps.filter { query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query) }
        TextField("search-apps", text: Binding(
            get: { catalogSearch[key] ?? "" },
            set: { catalogSearch[key] = $0.isEmpty ? nil : $0 }
        ))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        if results.isEmpty {
            Text("catalog-search-empty").foregroundStyle(.secondary)
        } else {
            ForEach(results) { app in catalogRow(app) }
        }
    }

    private func catalogRow(_ app: TrackedApp) -> some View {
        HStack {
            AppIcon(app: app)
            VStack(alignment: .leading) {
                showcaseName(app.displayName, id: app.id) { catalogShowcase(app) }
                if let imported = app.importedVersion {
                    Text("IPA version: \(imported)").font(.caption).foregroundStyle(.secondary)
                } else if let release = app.release {
                    Text(release.versionLabel).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if app.kind == .ipa || app.sourceMissing == true {
                VStack(alignment: .leading) {
                    Button(LocalizedStringKey(!app.canCheck && store.sourceSuggestions[app.id]?.isEmpty == false ? "review-update-sources" : "find-source")) { openDiscovery(app.id) }
                    Button("enter-source-manually") { openManualSource(app.id) }
                }.buttonStyle(.borderless)
            }
            if app.inMyApps {
                Text("tracked-app").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("track-app") { store.trackApp(app.id) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("ipa-watch-catalog-track-" + app.id)
            }
        }.padding(.vertical, 6)
    }

    private var appFolderEditor: some View {
        let tracked = orderedCards(store.apps, list: .installed)
        let candidates = folderPickerApps(tracked, editingID: editingAppFolder)
        let query = folderSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = query.isEmpty ? candidates : candidates.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
        let sections = folderPickerSections(matching)
        return NavigationStack {
            List {
                TextField("folder-name", text: $appFolderName)
                    .focused($folderNameFocused)
                    .submitLabel(.done)
                    .onSubmit { folderNameFocused = false }
                    .accessibilityIdentifier("ipa-watch-folder-name")
                    .listRowBackground(themedListRowBackground)
                if !folderRenameOnly {
                    TextField("search-apps", text: $folderSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("ipa-watch-folder-search")
                        .onChange(of: folderSearch) { _ in closedFolderSearchGroups.removeAll() }
                        .listRowBackground(themedListRowBackground)
                    if sections.isEmpty {
                        Text(LocalizedStringKey(query.isEmpty ? "folder-empty" : "catalog-search-empty"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .listRowBackground(themedListRowBackground)
                    }
                    ForEach(sections.indices, id: \.self) { index in
                        let (title, apps) = sections[index]
                        folderPickerSection(title, apps: apps, searching: !query.isEmpty)
                            .listRowBackground(themedListRowBackground)
                    }
                }
            }
            .scrollContentBackground((usesCustomTheme || isSystemDark) ? .hidden : .visible)
            .background { themeBackground }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(LocalizedStringKey(editingAppFolder == nil ? "folder-new" : folderRenameOnly ? "folder-rename" : "folder-edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel-source") { showAppFolderEditor = false }
                        .accessibilityIdentifier("ipa-watch-folder-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("save-source") { commitAppFolder() }
                        .disabled(appFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("ipa-watch-folder-save")
                }
            }
        }
    }

    // The folder editor follows the Add page: each section is a card that can be
    // collapsed, and selections live in folderDraftApps so collapsing or searching
    // never loses them. Apps saved in another folder are hidden unless the folder
    // being edited already contains them.
    private func folderPickerApps(_ apps: [TrackedApp], editingID: UUID?) -> [TrackedApp] {
        let keep = Set(editingID.flatMap { id in appFolders.first { $0.id == id } }?.appIDs ?? [])
        let assignedElsewhere = Set(appFolders.filter { $0.id != editingID }.flatMap(\.appIDs))
        return apps.filter { keep.contains($0.id) || !assignedElsewhere.contains($0.id) }
    }

    private func folderOtherNames(_ appID: String) -> [String] {
        appFolders.filter { $0.id != editingAppFolder && $0.appIDs.contains(appID) }.map(\.name)
    }

    private func folderAlsoInText(_ names: [String]) -> String {
        NSLocalizedString("folder-also-in", comment: "")
            .replacingOccurrences(of: "{names}", with: ListFormatter.localizedString(byJoining: names))
    }

    private func folderPickerSection(_ title: String, apps: [TrackedApp], searching: Bool) -> some View {
        let expanded = searching ? !closedFolderSearchGroups.contains(title) : openFolderGroups.contains(title)
        let accent = themeAccent
        let glow = usesCustomTheme ? palette.secondary : accent
        let symbol = ["suggested-featured": "star.fill", "suggested-tools": "wrench.and.screwdriver",
                      "suggested-signing": "signature", "suggested-social": "bubble.left.and.bubble.right",
                      "suggested-entertainment": "play.rectangle", "suggested-car": "car", "my-apps": "square.grid.2x2"][title] ?? "folder"
        let shape = RoundedRectangle(cornerRadius: 13)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if searching {
                    if expanded { closedFolderSearchGroups.insert(title) }
                    else { closedFolderSearchGroups.remove(title) }
                } else if expanded {
                    openFolderGroups.remove(title)
                } else {
                    openFolderGroups.insert(title)
                }
            } label: {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 32)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(title))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    Spacer()
                    Text(apps.count.formatted())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(expanded ? accent : .secondary)
                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 52)
                .background {
                    if theme == .glass {
                        glassSurface(shape, highlight: expanded ? 0.10 : 0.055)
                    } else {
                        shape.fill(LinearGradient(colors: [accent.opacity(expanded ? 0.23 : 0.10),
                                                           glow.opacity(expanded ? 0.14 : 0.05)],
                                                  startPoint: .leading, endPoint: .trailing))
                    }
                }
                .overlay {
                    shape.strokeBorder(theme == .glass ? .white.opacity(expanded ? 0.18 : 0.09)
                                                       : accent.opacity(expanded ? 0.62 : 0.26))
                }
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ipa-watch-folder-section-" + title)
            .accessibilityLabel(Text(LocalizedStringKey(title)))
            .accessibilityValue(Text(apps.count.formatted()))
            if expanded {
                ForEach(apps) { app in
                    folderPickerRow(app)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func folderPickerRow(_ app: TrackedApp) -> some View {
        let selected = folderDraftApps.contains(app.id)
        let others = folderOtherNames(app.id)
        return Button {
            if !folderDraftApps.insert(app.id).inserted { folderDraftApps.remove(app.id) }
        } label: {
            HStack(spacing: 10) {
                AppIcon(app: app)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.displayName).foregroundStyle(.primary)
                    if !others.isEmpty {
                        Text(verbatim: folderAlsoInText(others))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ipa-watch-folder-pick-" + app.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(Text(verbatim: others.isEmpty ? "" : folderAlsoInText(others)))
    }

    private func folderPickerSections(_ apps: [TrackedApp]) -> [(String, [TrackedApp])] {
        var remaining = apps
        var sections: [(String, [TrackedApp])] = []
        for (title, names) in [("suggested-featured", featuredNames)] + suggestedGroups {
            let matching = remaining.filter { app in
                names.contains { $0.caseInsensitiveCompare(app.displayName) == .orderedSame }
            }
            let ids = Set(matching.map(\.id))
            remaining.removeAll { ids.contains($0.id) }
            if !matching.isEmpty { sections.append((title, matching)) }
        }
        if !remaining.isEmpty { sections.append(("my-apps", remaining)) }
        return sections
    }

    private func commitAppFolder() {
        let name = appFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let id = editingAppFolder ?? UUID()
        let available = Set(store.apps.filter(\.inMyApps).map(\.id))
        let selected = folderDraftApps.intersection(available)
        var folders = appFolders
        if editingAppFolder != nil && !folders.contains(where: { $0.id == id }) { return }
        // Only apps the user just added move out of other folders. Members that
        // were already here are left alone so Build 42 duplicates are not resolved
        // silently; the editor shows "Also in" until the user unchecks them.
        let previous = Set(folders.first { $0.id == id }?.appIDs ?? [])
        let moved = selected.subtracting(previous)
        for index in folders.indices {
            if folders[index].id == id {
                folders[index].name = String(name.prefix(60))
                if !folderRenameOnly { folders[index].appIDs = selected }
            } else if !folderRenameOnly {
                folders[index].appIDs.subtract(moved)
            }
        }
        if editingAppFolder == nil { folders.append(MyAppFolder(id: id, name: String(name.prefix(60)), appIDs: selected)) }
        saveAppFolders(folders)
        showAppFolderEditor = false
    }

    private func appFolderRow(_ folder: MyAppFolder, members: [TrackedApp], missingCount: Int = 0) -> some View {
        let searching = !search.isEmpty
        let expanded = searching ? !closedAppFoldersDuringSearch.contains(folder.id) : openAppFolders.contains(folder.id)
        let count = store.apps.lazy.filter { $0.inMyApps && folder.appIDs.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(folderDisclosureAnimation) {
                        if searching {
                            if expanded { closedAppFoldersDuringSearch.insert(folder.id) }
                            else { closedAppFoldersDuringSearch.remove(folder.id) }
                        } else {
                            if expanded { openAppFolders.remove(folder.id) }
                            else { openAppFolders.insert(folder.id) }
                        }
                    }
                } label: {
                    folderDisclosureLabel(Text(folder.name), icon: "folder.fill", count: count, expanded: expanded)
                }
                .accessibilityIdentifier("ipa-watch-folder-toggle-" + folder.name)
                .accessibilityValue(Text(LocalizedStringKey(expanded ? "source-options-expanded" : "source-options-collapsed")))
                Button {
                    folderActionsID = folder.id
                } label: {
                    Label("folder-options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .frame(minWidth: 40, minHeight: 40)
                .contentShape(Rectangle())
                .accessibilityIdentifier("ipa-watch-folder-options-" + folder.name)
                .confirmationDialog(
                    Text("folder-options"),
                    isPresented: Binding(
                        get: { folderActionsID == folder.id },
                        set: { if !$0 && folderActionsID == folder.id { folderActionsID = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    Button("folder-rename") {
                        folderActionsID = nil
                        editAppFolder(folder, renameOnly: true)
                    }
                    Button("folder-edit") {
                        folderActionsID = nil
                        editAppFolder(folder)
                    }
                    Button("folder-delete", role: .destructive) {
                        folderActionsID = nil
                        openAppFolders.remove(folder.id)
                        saveAppFolders(appFolders.filter { $0.id != folder.id })
                    }
                    Button("cancel-source", role: .cancel) { folderActionsID = nil }
                }
            }
            .buttonStyle(.borderless)
            if expanded {
                if members.isEmpty {
                    Text(search.isEmpty ? "folder-empty" : "catalog-search-empty").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(members) { app in
                        removableAppRow(app)
                    }
                }
            }
        }
        .listRowBackground(themedListRowBackground)
    }

    private func removableAppRow(_ app: TrackedApp) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if revealedRemovalID == app.id && layoutDirection == .rightToLeft { removalButton(app) }
            appRow(app)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20, coordinateSpace: .global)
                        .onEnded { gesture in
                            let x = gesture.translation.width
                            let y = gesture.translation.height
                            guard abs(x) >= 44, abs(x) > abs(y) * 1.5 else { return }
                            revealedRemovalID = x < 0 ? app.id : nil
                        }
                )
                .accessibilityAction(named: Text("remove")) { revealedRemovalID = app.id }
            if app.inMyApps && !appFolders.isEmpty {
                folderMoveMenu(app)
            }
            if revealedRemovalID == app.id && layoutDirection == .leftToRight { removalButton(app) }
        }
    }

    private func folderMoveMenu(_ app: TrackedApp) -> AnyView {
        let identifier = "ipa-watch-folder-move-" + app.id
        let folders = appFolders
        if folders.count <= 2 {
            let main = WatchLiquidChoice(id: "main", title: Text("folder-main-list"), icon: "list.bullet") {
                moveApp(app.id, to: nil)
            }
            let choices = folders.map { folder in
                WatchLiquidChoice(id: folder.id.uuidString, title: Text(verbatim: folder.name), icon: "folder") {
                    moveApp(app.id, to: folder.id)
                }
            }
            // Keep short menus local; preserve the native scrolled menu for larger folder sets.
            return AnyView(WatchLiquidActionMenu(title: "folder-move", icon: "folder", identifier: identifier,
                                                 actions: [main] + choices))
        }
        return AnyView(Menu {
            Button("folder-main-list") { moveApp(app.id, to: nil) }
            ForEach(folders) { folder in
                Button(folder.name) { moveApp(app.id, to: folder.id) }
            }
        } label: {
            Label("folder-move", systemImage: "folder").labelStyle(.iconOnly)
        }.buttonStyle(.borderless).accessibilityIdentifier(identifier))
    }

    private func removeFromMyApps(_ app: TrackedApp) {
        guard !store.pending.contains(app.id) else { return }
        store.remove(app.id)
        if !appFolders.isEmpty { moveApp(app.id, to: nil) }
        if showcaseRoute?.app.id == app.id { showcaseRoute = nil }
        if revealedRemovalID == app.id { revealedRemovalID = nil }
        openUpdateSources.remove(app.id)
    }

    private func removalButton(_ app: TrackedApp) -> some View {
        Button(role: .destructive) {
            removeFromMyApps(app)
        } label: {
            Label("remove", systemImage: "trash")
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .disabled(store.pending.contains(app.id))
        .accessibilityIdentifier("ipa-watch-swipe-remove")
        .fixedSize()
    }

    private func cardStatus(_ app: TrackedApp) -> Text {
        if app.isLCSign { return Text(LocalizedStringKey(app.isInstalled ? "lcsign-in-app" : "lcsign-manual")) }
        if let error = store.errors[app.id] { return Text(LocalizedStringKey(error)) }
        if store.pending.contains(app.id) { return Text("checking") }
        guard app.canCheck else {
            return Text(LocalizedStringKey(app.sourceMissing == true ? "update-source-missing" : "no-check-source"))
        }
        guard !app.installedVersionLabel.isEmpty else { return Text("card-needs-installed-version") }
        let installed = Text("card-installed") + Text(" \u{2066}" + app.installedVersionLabel + "\u{2069} · ")
        if let release = app.release {
            if app.kind == .github, release.verifiedPackage == nil, release.rolling == nil {
                return Text("ipa-package-unverified")
            }
            if app.hasUpdate {
                let versions = app.releaseVersions(release)
                let latest = [versions.base?.version, versions.tweak?.version].compactMap { $0 }.joined(separator: " / ")
                let current = app.installedVersionLabel
                let next = release.verifiedPackage?.label ?? (latest.isEmpty ? release.tag : latest)
                let pair = "\u{2066}" + current + " → " + next + "\u{2069}"
                return Text("update") + Text(" ") + Text(pair)
            }
            let status = app.isAppStoreSource && !app.comparesOfficialVersion ? "app-store-reference" : app.comparison(with: release).rawValue
            return installed + Text(LocalizedStringKey(status))
        }
        return installed + Text("unchecked-card")
    }

    private func cardFeatureKey(_ app: TrackedApp, _ release: Release) -> String? {
        switch (app.repo.lowercased(), release.tag) {
        case ("bandarhl/bhtiktok", "0.0.1"): return "features-bhtiktok-001"
        case ("bandarhl/bhtwitter", "4.4"): return "features-bhtwitter-44"
        case ("asjrx/asjtok", "v1.4.1"): return "features-asjtok-141"
        default: return nil
        }
    }

    @ViewBuilder
    private func cardActionChrome<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
    }

    @ViewBuilder
    private func cardAction(_ app: TrackedApp) -> some View {
        if app.isLCSign {
            lcSignAction(installed: app.isInstalled)
        } else if store.errors[app.id] == "ipa-package-selection-needed" ||
                    (app.isASJTok && app.preferredIPAName == nil && app.release?.assets.isEmpty == false) {
            ipaVariantPicker(app)
        } else if !app.canCheck {
            cardActionChrome {
                Button("find-source") { openDiscovery(app.id) }.buttonStyle(.borderless)
            }
        } else if store.errors[app.id] == nil, let release = app.release,
                  !app.isInstalled || app.hasUpdate {
            let assets = app.feed?.tag == app.latest?.tag ? app.latest?.assets ?? [] : release.assets
            let selection = app.selectedPackage(release)?.name ?? app.preferredIPAName
            if let asset = assets.first(where: {
                (selection == nil || selection == $0.name) &&
                isAppIPA($0.name) && publicURL($0.url.absoluteString) != nil &&
                (app.repo != "livecontainer/livecontainer" || app.isCombinedLiveContainer || $0.name.lowercased() == "livecontainer.ipa") &&
                (app.repo != "mengangs/ipadn" || !$0.name.lowercased().contains("-lite-"))
            }) {
                cardActionChrome {
                    downloadButton(asset, appID: app.id, version: release.tag, simple: true,
                                   action: app.hasUpdate ? "update" : "install-card")
                }
            }
        }
    }

    @ViewBuilder
    private func ipaVariantPicker(_ app: TrackedApp) -> some View {
        if let assets = app.release?.assets, assets.count > 1 || (app.isASJTok && !assets.isEmpty) {
            Menu("choose-ipa-variant") {
                ForEach(assets) { asset in
                    Button(asset.name) { Task { await store.selectIPA(asset.name, for: app.id) } }
                }
            }
            .disabled(store.pending.contains(app.id))
        }
    }

    @ViewBuilder
    private func lcSignAction(installed: Bool) -> some View {
        Link(destination: TrackedApp.lcSignSite) {
            Text(LocalizedStringKey(installed ? "lcsign-in-app" : "lcsign-official-download"))
        }
    }

    private func markInstalledButton(appID: String, version: String) -> some View {
        Button {
            presentation = .confirmInstallation(InstallConfirmation(id: appID, version: version))
        } label: {
            Label("mark-installed", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(Color(red: 164.0 / 255.0, green: 59.0 / 255.0, blue: 10.0 / 255.0),
                            in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("ipa-watch-confirm-installation")
    }

    private func appRow(_ app: TrackedApp) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                AppIcon(app: app)
                VStack(alignment: .leading, spacing: 4) {
                    Button { presentShowcase(ShowcaseRoute(app: app, tracked: true)) } label: {
                        Text(app.displayName).font(.headline).foregroundStyle(theme == .lighthouse ? themeAccent : .primary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("ipa-watch-showcase-tracked-" + app.id)
                    if let release = app.release, !app.isInstalled,
                       let label = release.verifiedPackage?.label ?? (app.kind == .github ? nil : release.versionLabel) {
                        Text(label).font(.caption.monospacedDigit())
                    }
                    cardStatus(app)
                        .accessibilityIdentifier("ipa-watch-app-card-status")
                        .font(.caption)
                        .foregroundStyle(app.installedVersionLabel.isEmpty && app.canCheck && store.errors[app.id] == nil
                                         && !store.pending.contains(app.id) ? Color.orange : Color.secondary)
                        .lineLimit(2)
                    if let release = app.release, let key = cardFeatureKey(app, release) {
                        Text(LocalizedStringKey(key)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            cardAction(app)
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
            ForEach(app.release?.assets ?? app.websiteAsset.map { [$0] } ?? []) { asset in
                ipaTransferStatus(asset, appID: app.id)
            }
            if let version = app.markableVersion {
                markInstalledButton(appID: app.id, version: version)
            }
            Button {
                presentShowcase(ShowcaseRoute(app: app, tracked: true))
            } label: {
                HStack {
                    Text("app-details")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("ipa-watch-app-details")
        }
        .padding(.horizontal, usesCustomTheme ? 12 : 0)
        .padding(.vertical, usesCustomTheme ? 12 : 5)
        .background {
            if theme == .glass {
                if reduceTransparency { shape.fill(glassOpaque) }
            } else if let background = cardBackground {
                shape.fill(background)
            }
        }
        .overlay {
            if usesCustomTheme && theme != .glass {
                shape.strokeBorder(
                    LinearGradient(colors: [themeAccent.opacity(theme == .lighthouse ? 0.19 : 0.48), palette.secondary.opacity(theme == .lighthouse ? 0.12 : 0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
        }
    }

    private func detailSection<Content: View>(
        _ title: LocalizedStringKey,
        key: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let expanded = openAppDetailSections.contains(key)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded { openAppDetailSections.remove(key) }
                else { openAppDetailSections.insert(key) }
            } label: {
                HStack {
                    Text(title)
                    Spacer(minLength: 12)
                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ipa-watch-details-" + key)
            if expanded {
                VStack(alignment: .leading, spacing: 10, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            }
        }
    }

    private func compactAppDetails(_ app: TrackedApp) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            detailSection("app-detail-version", key: "version") {
                if app.kind == .github {
                    InstalledCommitEditor(value: app.installedCommit ?? "") { store.editCommit(app.id, value: $0) }
                    Picker("channel", selection: Binding(
                        get: { store.apps.first { $0.id == app.id }?.selectedChannel ?? .stable },
                        set: { value in
                            field = nil
                            Task { await store.changeChannel(app.id, to: value) }
                        }
                    )) { channelOptions }
                    .pickerStyle(.menu)
                    .disabled(store.pending.contains(app.id))
                }
                InstalledVersionEditor(app: app, saved: savedVersionID == app.id) {
                    field = nil
                    savedVersionID = nil
                    presentation = .installedVersion(InstalledVersionDraft(appID: app.id, tracksTweak: app.tracksTweak,
                        version: app.installed, build: app.installedBuild ?? "",
                        tweak: app.installedTweak ?? "", tweakBuild: app.installedTweakBuild ?? ""))
                }
                if let bundleID = app.bundleId, !bundleID.isEmpty {
                    Text(verbatim: bundleID)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityLabel(Text("ai-bundle-id") + Text(": ") + Text(verbatim: bundleID))
                        .accessibilityIdentifier("ipa-watch-app-bundle-id")
                }
                if let release = app.release, app.comparison(with: release) == .buildUnverified {
                    Label("buildUnverified", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ipa-watch-version-build-info")
                }
                if !app.isInstalled {
                    Button("confirm-unknown") {
                        field = nil
                        store.confirmInstallation(app.id)
                        appList = .installed
                    }.buttonStyle(.borderless)
                }
                if app.isAppStoreSource && app.canConfirmStoreInstallation {
                    Toggle("app-store-installation", isOn: Binding(
                        get: { app.officialStoreInstallation == true },
                        set: { store.confirmStoreInstallation(app.id, confirmed: $0) }
                    ))
                }
                if let version = app.importedVersion {
                    Text("IPA version: \(version)").font(.caption).foregroundStyle(.secondary)
                    if app.canUseImportedVersion {
                        Button("use-installed") {
                            field = nil
                            store.useImportedVersion(app.id)
                            appList = .installed
                        }.buttonStyle(.borderless)
                    }
                }
            }
            DisclosureGroup(isExpanded: Binding(
                get: { openUpdateSources.contains(app.id) },
                set: { expanded in
                    if expanded { openUpdateSources.insert(app.id) }
                    else { openUpdateSources.remove(app.id) }
                }
            )) {
                VStack(alignment: .leading, spacing: 10) {
                    if app.canCheck {
                        let sourceName = app.repo.isEmpty ? (app.sourceURL?.host ?? app.catalogTitle) : app.repo
                        if !sourceName.isEmpty {
                            Text(verbatim: sourceName)
                                .foregroundStyle(.secondary)
                        }
                    }
                    sourceOptions(app)
                }
                .padding(.vertical, 6)
            } label: {
                Text("update-source-heading").frame(minHeight: 36, alignment: .leading)
            }
            .accessibilityIdentifier("ipa-watch-source-options")
            detailSection("app-detail-technical", key: "technical") {
                if app.kind == .github && app.repo == "biolend83/tubehaus" {
                    tubeHausDownloadLink
                }
                if app.kind == .source && app.sourceURL == nil {
                    Text("source-snapshot").font(.caption).foregroundStyle(.secondary)
                }
                if let release = app.release {
                    if app.kind == .github && release.assets.count > 1 {
                        ipaVariantPicker(app)
                    }
                    releaseDetails(app, release)
                } else if app.kind == .website, app.websiteChecked != nil {
                    if store.errors[app.id] == nil { Text("website-unknown").foregroundStyle(.secondary) }
                    if let asset = app.websiteAsset {
                        downloadButton(asset, appID: app.id, version: nil)
                    }
                }
                if app.kind == .website, let url = app.sourceURL {
                    if app.release == nil { Link("website-open", destination: url).buttonStyle(.borderless) }
                    if app.websiteChecked != nil, app.websiteAsset == nil {
                        Text("website-no-download").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            detailSection("app-detail-manage", key: "manage") {
                if app.canCheck {
                    Toggle("monitor-app", isOn: Binding(
                        get: { store.apps.first { $0.id == app.id }?.monitorsUpdates ?? false },
                        set: { store.setMonitoring(app.id, enabled: $0) }
                    ))
                    .accessibilityIdentifier("ipa-watch-monitor-app")
                }
                if store.pending.contains(app.id) {
                    ProgressView("checking")
                }
                HStack(spacing: 16) {
                    if app.canCheck {
                        Button {
                            field = nil
                            Task { await store.check(app.id) }
                        } label: {
                            Text("check")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        // Automatic List buttons can share the containing row's tap.
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("ipa-watch-details-check")
                        .disabled(store.pending.contains(app.id))
                    }
                    Spacer(minLength: 8)
                    Button(role: .destructive) {
                        removeFromMyApps(app)
                    } label: {
                        Text("remove-from-my-apps")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(store.pending.contains(app.id))
                    .accessibilityIdentifier("ipa-watch-details-remove")
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(.top, 4)
    }

    private var installedAppsPreview: some View {
        let scannedIDs = Set((store.inventoryPreview ?? []).map(\.bundleId))
        let allSelected = scannedIDs.isSubset(of: selectedInventoryApps)
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("scan-installed")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("ipa-watch-inventory-preview-title")
                    .layoutPriority(1)
                Spacer(minLength: 0)
                #if IPA_WATCH_DIRECT_SCAN
                if directInventory {
                    Button("refresh-sideloaded-apps", action: requestDirectInventory)
                        .disabled(scanningDirectInventory)
                }
                #endif
                if shortcutInventory {
                    Button("refresh-sideloaded-apps", action: runInventoryShortcut)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(red: 0.025, green: 0.085, blue: 0.065))
            List {
                Group {
                    Text("inventory-auto-source-help").font(.caption).foregroundStyle(.secondary)
                    #if IPA_WATCH_DIRECT_SCAN
                    if scanningDirectInventory { ProgressView("direct-scan-loading") }
                    mobileInventoryInstructions
                    if let directInventoryError { Text(LocalizedStringKey(directInventoryError)).foregroundStyle(.secondary) }
                    if directInventory && store.inventoryPreview?.isEmpty == true { Text("direct-scan-empty") }
                    #endif
                    if shortcutOpenFailed { Text("scan-shortcut-open-failed").foregroundStyle(.secondary) }
                    if !scannedIDs.isEmpty {
                        Button(allSelected ? "inventory-deselect-all" : "inventory-select-all") {
                            selectedInventoryApps = allSelected ? [] : scannedIDs
                        }.buttonStyle(.borderless)
                    }
                    ForEach(store.inventoryPreview ?? [], id: \.bundleId) { entry in
                        Button {
                            if !selectedInventoryApps.insert(entry.bundleId).inserted { selectedInventoryApps.remove(entry.bundleId) }
                        } label: {
                            HStack(spacing: 12) {
                                AppIcon(app: inventoryIconApp(for: entry)).accessibilityHidden(true)
                                VStack(alignment: .leading) {
                                    Text(entry.name ?? entry.bundleId)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.white)
                                    Text(entry.bundleId).font(.caption).foregroundStyle(Color(red: 0.74, green: 0.89, blue: 0.79))
                                    if let version = entry.installedVersion {
                                        Text(entry.installedBuildVersion.map { version + " (" + $0 + ")" } ?? version)
                                            .font(.caption).foregroundStyle(Color(red: 0.74, green: 0.89, blue: 0.79))
                                    } else {
                                        Text("installed-unknown").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .shadow(color: .black, radius: 3)
                                Spacer()
                                Image(systemName: selectedInventoryApps.contains(entry.bundleId) ? "checkmark.circle.fill" : "circle")
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("ipa-watch-inventory-entry-\(entry.bundleId)")
                        .accessibilityAddTraits(selectedInventoryApps.contains(entry.bundleId) ? .isSelected : [])
                    }
                }
                .listRowBackground(Color(red: 0.018, green: 0.052, blue: 0.039).opacity(reduceTransparency ? 1 : 0.42))
                .listRowSeparatorTint(Color.white.opacity(0.14))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier("ipa-watch-inventory-results")
            HStack {
                Button("cancel-source") { store.dismissInventoryPreview() }
                    .accessibilityIdentifier("ipa-watch-inventory-cancel")
                Spacer()
                Button("track-selected-inventory") {
                    store.importSelectedInventory(selectedInventoryApps)
                    appList = .installed
                    page = .apps
                }
                .disabled(selectedInventoryApps.isEmpty)
                .accessibilityIdentifier("ipa-watch-inventory-confirm")
            }
            .padding()
            .background(Color(red: 0.025, green: 0.085, blue: 0.065))
        }
        .background { InventoryMatrixBackdrop() }
        .environment(\.colorScheme, .dark)
        .tint(Color(red: 0.54, green: 0.94, blue: 0.72))
    }

    private func inventoryIconApp(for entry: InstalledAppRecord) -> TrackedApp {
        let name = discoveryIdentity(entry.name)
        return store.apps.first {
            $0.bundleId?.lowercased() == entry.bundleId.lowercased() &&
                (name.isEmpty || discoveryIdentity($0.displayName) == name) &&
                ($0.iconData != nil || $0.iconURL != nil)
        } ?? TrackedApp(repo: "", installed: "", latest: nil, provider: .ipa, name: entry.name ?? entry.bundleId)
    }

    private func openDiscovery(_ id: String) {
        field = nil
        discoveryInput = ""
        discoveryBundle = ""
        aiSearchMessage = nil
        focusDiscovery = nil
        sourceConflict = false
        presentation = .discovery(id)
        if store.sourceSuggestions[id] == nil { Task { await store.findUpdateSource(id) } }
    }

    private func discoverySheet(_ id: String) -> some View {
        NavigationStack {
            List {
                let rejected = store.rejectedSourceLinks[id]?.isEmpty == false
                if sourceConflict && !rejected { Text("source-conflict").foregroundStyle(.secondary) }
                if store.findingSources.contains(id) {
                    ProgressView("finding-source")
                } else if rejected || store.sourceSuggestions[id]?.isEmpty == true {
                    if !rejected { Text("no-discovery-match") }
                    Button("retry-source") { Task { await store.retrySourceDiscovery(id) } }
                }
                Section {
                    let missingBundleID = store.apps.first(where: { $0.id == id })?.bundleId == nil
                    if missingBundleID {
                        TextField("ai-bundle-id", text: $discoveryBundle)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(themedFieldForeground)
                            .environment(\.layoutDirection, .leftToRight)
                            .focused($field, equals: .discoveryBundle)
                        Text("ai-bundle-id-help").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("search-with-ai") {
                        field = nil
                        let hint = discoveryBundle
                        if usePersonalAIKey, let route = personalAIRoute {
                            runPersonalAI(route, scope: .discovery) { approved in
                                Task { aiSearchMessage = await store.findUpdateSourceWithAI(id, bundleIDHint: hint,
                                                                                            confirmedRoute: approved) }
                            }
                        } else if !usePersonalAIKey {
                            Task { aiSearchMessage = await store.findUpdateSourceWithAI(id, bundleIDHint: hint) }
                        }
                    }
                    .disabled(store.findingSources.contains(id) ||
                              (usePersonalAIKey && personalAIRoute == nil) ||
                              (missingBundleID && WatchStore.validSearchBundleID(discoveryBundle) == nil))
                    Text("ai-search-scope").font(.caption).foregroundStyle(.secondary)
                    if let aiSearchMessage {
                        Text(LocalizedStringKey(aiSearchMessage)).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("ai-search-fallback")
                }
                ForEach(sourcePickerRows(store.sourceSuggestions[id] ?? []), id: \.sourcePickerKey) { candidate in
                    let isCurrent = store.apps.first(where: { $0.id == id }).map { candidate.isCurrentSource(for: $0) } ?? false
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            if let data = candidate.iconData, let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFit()
                                    .frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 10))
                            } else if let icon = candidate.iconURL ?? store.apps.first(where: { $0.id == id })?.iconURL {
                                AsyncImage(url: icon) { image in image.resizable().scaledToFit() } placeholder: {
                                    Image(systemName: "app")
                                }.frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 10))
                            } else if let app = store.apps.first(where: { $0.id == id }) {
                                AppIcon(app: app)
                            }
                            VStack(alignment: .leading) {
                                Text(candidate.name).font(.headline)
                                if let developer = candidate.developer { Text(developer).font(.caption) }
                            }
                        }
                        LabeledContent("latest-version", value: candidate.release?.versionLabel ?? WatchLanguage.text("unknown-version"))
                        Link(candidate.entry?.catalogLabel ?? candidate.repo ?? candidate.url.host ?? candidate.url.absoluteString, destination: candidate.url).font(.caption)
                        if isCurrent {
                            Label(WatchLanguage.text("current-update-source"), systemImage: "checkmark.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("ipa-watch-current-update-source")
                        } else if let rejection = store.sourceLinkRejection(candidate, for: id) {
                            Text(LocalizedStringKey(rejection)).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(LocalizedStringKey(candidate.reliable ? "discovery-identity-match" : "review-discovery"))
                                .font(.caption).foregroundStyle(.secondary)
                            Button("add-update-source") {
                                if candidate.reliable { linkDiscoveredSource(candidate, id: id) }
                                else { focusDiscovery = candidate }
                            }
                            .buttonStyle(.borderless)
                            .disabled(store.findingSources.contains(id))
                        }
                    }
                }
                Section {
                    DisclosureGroup("advanced-settings") {
                        Button("enter-source-manually") { openManualSource(id) }
                    }
                }
            }
            .navigationTitle(LocalizedStringKey(store.apps.first(where: { $0.id == id })?.canCheck == true ?
                "change-update-source" : "find-source"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("done") { presentation = nil } } }
            .confirmationDialog("confirm-discovery", isPresented: Binding(
                get: { focusDiscovery != nil }, set: { if !$0 { focusDiscovery = nil } }
            ), titleVisibility: .visible, presenting: focusDiscovery) { candidate in
                Button("use-discovery") {
                    linkDiscoveredSource(candidate, id: id)
                }
            } message: { candidate in
                Text(candidate.url.absoluteString)
            }
        }
        .modifier(personalAIConfirmation(.discovery))
    }

    private func linkDiscoveredSource(_ candidate: DiscoveryCandidate, id: String) {
        Task {
            if await store.useUpdateSource(candidate, for: id) {
                openUpdateSources.remove(id)
                appList = .installed
                page = .apps
                presentation = nil
            } else {
                sourceConflict = true
            }
        }
    }

    @ViewBuilder
    private func sourceOptions(_ app: TrackedApp) -> some View {
        if app.canCheck {
            Button("edit-source") { openManualSource(app.id, prefill: true) }.buttonStyle(.borderless)
        }
        Button(LocalizedStringKey(!app.canCheck && store.sourceSuggestions[app.id]?.isEmpty == false ?
                                  "review-update-sources" : "find-source")) { openDiscovery(app.id) }.buttonStyle(.borderless)
        Button("enter-source-manually") { openManualSource(app.id) }.buttonStyle(.borderless)
        if app.canCheck {
            Button("unlink-source", role: .destructive) { pendingUnlink = app.id }.buttonStyle(.borderless)
        }
    }

    private func openManualSource(_ id: String, prefill: Bool = false) {
        field = nil
        let app = store.apps.first { $0.id == id }
        manualChannel = app?.selectedChannel ?? .stable
        discoveryInput = prefill ? (app?.sourceURL?.absoluteString ?? app?.repo ?? "") : ""
        resetManualValidation()
        presentation = .manualSource(id)
    }

    private func resetManualValidation() {
        manualRequest = UUID()
        manualResults = nil
        manualIdentityMismatch = false
        manualValidationError = nil
        selectedManualSource = nil
        validatingManualSource = false
        sourceConflict = false
    }

    private func validateManualSource(_ id: String) {
        resetManualValidation()
        validatingManualSource = true
        let request = manualRequest
        let input = discoveryInput
        let channel = manualChannel
        Task {
            let validation = await store.validateUpdateSource(id, input: input, channel: channel)
            let results = validation.results
            guard manualRequest == request, presentation?.id == "manual-source:" + id else { return }
            manualValidationError = validation.error
            if results.isEmpty && validation.error == nil {
                let mismatch = await store.manualWebsiteIdentityMismatch(id, input: input)
                guard manualRequest == request, presentation?.id == "manual-source:" + id else { return }
                manualIdentityMismatch = mismatch
            }
            manualResults = results
            selectedManualSource = results.count == 1 ? results.first?.url : nil
            validatingManualSource = false
        }
    }

    private func manualSourceSheet(_ id: String) -> some View {
        NavigationStack {
            Form {
                TextField("manual-source-url", text: $discoveryInput)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .foregroundStyle(themedFieldForeground)
                    .onChange(of: discoveryInput) { _ in resetManualValidation() }
                Picker("github-release-channel", selection: $manualChannel) { channelOptions }
                    .onChange(of: manualChannel) { _ in resetManualValidation() }
                Button("validate-source") { validateManualSource(id) }
                    .disabled(validatingManualSource || discoveryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if validatingManualSource { ProgressView("validating-source") }
                if sourceConflict { Text("source-conflict") }
                if let manualResults {
                    if manualResults.isEmpty {
                        Text(LocalizedStringKey(manualValidationError ?? (manualIdentityMismatch ? "manual-source-mismatch" : "manual-source-failed")))
                    }
                    ForEach(manualResults) { candidate in
                        Button { selectedManualSource = candidate.url } label: {
                            VStack(alignment: .leading) {
                                Label(candidate.name, systemImage: selectedManualSource == candidate.url ? "checkmark.circle.fill" : "circle")
                                Text(candidate.url.absoluteString).font(.caption)
                                if let release = candidate.release { Text(release.versionLabel).font(.caption) }
                                if !candidate.reliable { Text("review-discovery").font(.caption) }
                            }
                        }.buttonStyle(.borderless)
                    }
                }
                Section {
                    HStack {
                        Button("cancel-source") {
                            resetManualValidation()
                            presentation = nil
                        }
                        Spacer()
                        Button("save-source") {
                            guard let candidate = manualResults?.first(where: { $0.url == selectedManualSource }) else { return }
                            let channel = manualChannel
                            validatingManualSource = true
                            Task {
                                defer { validatingManualSource = false }
                                if await store.verifyAndReplaceUpdateSource(candidate, for: id, channel: channel) {
                                    openUpdateSources.remove(id)
                                    appList = .installed
                                    page = .apps
                                    presentation = nil
                                } else {
                                    manualValidationError = store.sourceLinkRejection(candidate, for: id)
                                    sourceConflict = manualValidationError == nil
                                }
                            }
                        }.disabled(selectedManualSource == nil || validatingManualSource)
                    }.buttonStyle(.borderless)
                }
            }
            .navigationTitle("enter-source-manually")
        }
    }

    @ViewBuilder
    private func releaseDetails(_ app: TrackedApp, _ release: Release) -> some View {
        if store.errors[app.id] == "catalog-app-not-found" {
            LabeledContent("ipa-previous-release", value: release.versionLabel)
        } else if app.isAppStoreSource {
            LabeledContent("app-store-version", value: release.tag)
        } else if let rolling = release.rolling {
            Text("Latest release: \(release.versionLabel)")
            if let commit = rolling.commit {
                Text(String(commit.prefix(9))).font(.caption).foregroundStyle(.secondary)
            }
        } else if app.tracksTweak {
            let parts = app.releaseVersions(release)
            let base = parts.base?.version
            let tweak = parts.tweak?.version
            LabeledContent("base-latest", value: base ?? WatchLanguage.text("unknown-version"))
            LabeledContent("tweak-latest", value: tweak ?? WatchLanguage.text("unknown-version"))
        } else {
            Text("Latest release: \(release.versionLabel)")
        }
        if publicURL(release.url.absoluteString) != nil {
            Link(LocalizedStringKey(app.isAppStoreSource ? "app-store-open" : app.kind == .website ? "website-open" : "open"),
                 destination: release.url).buttonStyle(.borderless)
        }
        if app.kind == .github && !(app.feed?.tag == app.latest?.tag ? app.latest?.assets ?? [] : release.assets)
            .contains(where: { isAppIPA($0.name) && publicURL($0.url.absoluteString) != nil }) {
            Text("no-release-assets").font(.caption).foregroundStyle(.secondary)
        }
        if let checked = release.checked {
            Text(checked.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(Text("Last successful check: \(checked.formatted())"))
        }
        if let feed = app.feed {
            Text(LocalizedStringKey(feed.source == "redirect" ? "redirect" : "feed"))
                .font(.caption).foregroundStyle(.secondary)
        }
        let assets = app.feed?.tag == app.latest?.tag ? app.latest?.assets ?? [] : release.assets
        let canInstall = store.errors[app.id] != "catalog-app-not-found"
            && (release.verifiedPackage != nil || (app.kind == .website && store.errors[app.id] == nil))
        ForEach(assets.filter { isAppIPA($0.name) && publicURL($0.url.absoluteString) != nil }) { asset in
            if canInstall {
                downloadButton(asset, appID: app.id, version: release.tag)
            } else {
                Label(asset.name, systemImage: "questionmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func downloadButton(_ asset: Release.Asset, appID: String, version: String?, simple: Bool = false, action: LocalizedStringKey = "update") -> some View {
        if case .ready(let file)? = ipaDownloads.transfers[asset.url]?.status {
            readyIPAButton(file)
        } else if simple, let preferred = SigningInstaller.allCases.first(where: { String(describing: $0) == signer }) {
            Button(action) { startDownload(asset, appID: appID, using: preferred) }
                .buttonStyle(.borderless).disabled(isDownloadingIPA(asset.url))
        } else {
        Menu {
            ForEach(SigningInstaller.allCases, id: \.self) { installer in
                Button(LocalizedStringKey(installer.titleKey)) {
                    field = nil
                    startDownload(asset, appID: appID, using: installer)
                }
            }
        } label: {
            if isDownloadingIPA(asset.url) { ProgressView() }
            else if simple { Text(action).fontWeight(.semibold) }
            else { Label("Install \(asset.name)", systemImage: "square.and.arrow.down") }
        }
        .disabled(isDownloadingIPA(asset.url))
        .accessibilityHint(Text("choose-installer"))
        }
    }

    private var channelOptions: some View {
        ForEach(ReleaseChannel.allCases, id: \.self) { value in
            Text(LocalizedStringKey(value.rawValue)).tag(value)
        }
    }

    private func addApp() {
        if let url = publicURL(repo.trimmingCharacters(in: .whitespacesAndNewlines)),
           let host = url.host?.lowercased(), !["github.com", "www.github.com"].contains(host) {
            field = nil
            let version = installed
            Task {
                if let id = await store.recognizeURL(url, installed: version) {
                    repo = ""
                    installed = ""
                    appList = .installed
                    page = .apps
                    await store.check(id)
                }
            }
            return
        }
        guard let id = store.add(repo, installed: installed, channel: channel) else { return }
        field = nil
        repo = ""
        appList = .installed
        installed = ""
        channel = .stable
        originFilter = nil
        page = .apps
        Task { await store.check(id) }
    }

    private func selectFile(isIPA: Bool) {
        field = nil
        presentation = .importFiles(isIPA ? .ipa : .source)
    }

    private func importURL() {
        field = nil
        appList = .available
        Task { await store.importSourceURL(source) }
    }

    private func addWebsite() {
        guard let id = store.addWebsite(website, installed: installed, direct: directIPA) else { return }
        field = nil
        repo = ""
        website = ""
        appList = .installed
        installed = ""
        directIPA = false
        originFilter = nil
        page = .apps
        Task { await store.check(id) }
    }


    private func presentPendingInstallIfPossible() {
        guard presentation == nil, let pending = store.takePendingInstall() else { return }
        presentation = .confirmInstallation(InstallConfirmation(id: pending.appID, version: pending.version, label: pending.label))
    }

    @discardableResult
    private func showShortcutInventory() -> Bool {
        guard store.previewShortcutInventory() else { return false }
        field = nil
        if store.inventoryPreview != nil {
            inventoryShortcutReady = true
            if case .inventoryShortcutSetup? = presentation { presentation = nil }
        }
        if shortcutInventory {
            selectedInventoryApps.formIntersection(store.inventoryPreview?.map(\.bundleId) ?? [])
        } else {
            selectedInventoryApps = []
        }
        shortcutInventory = true
        page = .add
        return true
    }

    private var inventoryShortcutSetup: some View {
        NavigationStack {
            List {
                Section {
                    Text("scan-shortcut-setup-intro")
                    Text("scan-shortcut-step-one")
                    Text(verbatim: InventoryShortcut.name).textSelection(.enabled)
                    Text("scan-shortcut-step-two")
                    Text("scan-shortcut-step-three")
                    Text(verbatim: "Name | Bundle ID | Version").font(.callout.monospaced())
                    Text("scan-shortcut-step-four")
                }
                Button("scan-shortcut-open-app") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
                Button("scan-shortcut-try", action: runInventoryShortcut)
                if shortcutOpenFailed { Text("scan-shortcut-open-failed").foregroundStyle(.secondary) }
            }
            .navigationTitle("scan-shortcut-setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("done") { presentation = nil }
                }
            }
        }
    }

    private func runInventoryShortcut() {
        guard let url = InventoryShortcut.runURL else { return }
        field = nil
        openURL(url) { accepted in shortcutOpenFailed = !accepted }
    }

    #if IPA_WATCH_DIRECT_SCAN
    @ViewBuilder
    private var devicePairingStatus: some View {
        if let code = devicePairing.code {
            Text(code).font(.title.monospacedDigit())
                .environment(\.layoutDirection, .leftToRight)
                .privacySensitive()
        } else if devicePairing.running {
            ProgressView()
        }
        if let message = devicePairing.message {
            Text(LocalizedStringKey(message)).font(.footnote).foregroundStyle(.secondary)
        } else if DirectInventory.hasPairing {
            Text("pairing-complete").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func requestDirectInventory() {
        guard !scanningDirectInventory, !waitingForMobileInventory else { return }
        directInventoryError = nil
        if directInventoryNetwork == .cellular {
            offeringMobileInventory = true
        } else {
            Task { await scanDeviceInventory() }
        }
    }

    private func resumeMobileInventoryWhenReady() {
        guard waitingForMobileInventory, automaticallyResumeMobileInventory, scenePhase == .active,
              directInventoryNetwork == .other || directInventoryNetwork == .wiFi else { return }
        waitingForMobileInventory = false
        Task { await scanDeviceInventory(mobileMode: true) }
    }

    @ViewBuilder
    private var mobileInventoryInstructions: some View {
        if waitingForMobileInventory {
            Text("direct-scan-mobile-wait").font(.caption).foregroundStyle(.secondary)
            Button("direct-scan-mobile-retry") {
                waitingForMobileInventory = false
                Task { await scanDeviceInventory(mobileMode: true) }
            }.buttonStyle(.borderless)
            Button("version-cancel", role: .cancel) { waitingForMobileInventory = false }
                .buttonStyle(.borderless)
        } else if directInventoryError == DirectInventoryError.connection.rawValue && directInventoryNetwork != .wiFi {
            Button("direct-scan-mobile-title") { offeringMobileInventory = true }
                .buttonStyle(.borderless)
        } else if completedMobileInventory && directInventoryNetwork == .other {
            Text("direct-scan-mobile-online").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func importDirectPairing(_ url: URL) async {
        do {
            try await Task.detached(priority: .userInitiated) { try DirectInventory.importPairing(url) }.value
            requestDirectInventory()
        } catch {
            directInventoryError = "direct-scan-invalid-pairing"
        }
    }

    private func scanDeviceInventory(mobileMode: Bool = false) async {
        guard !scanningDirectInventory else { return }
        scanningDirectInventory = true
        directInventoryError = nil
        defer { scanningDirectInventory = false }
        do {
            let records = try await Task.detached(priority: .userInitiated) { try DirectInventory.scan() }.value
            if directInventory && store.inventoryPreview != nil {
                selectedInventoryApps.formIntersection(records.map(\.bundleId))
            } else {
                selectedInventoryApps = []
            }
            shortcutInventory = false
            directInventory = true
            completedMobileInventory = mobileMode
            store.setDirectInventoryPreview(records)
            page = .add
        } catch {
            directInventoryError = (error as? DirectInventoryError)?.rawValue ?? "direct-scan-connection"
        }
    }
    #endif

    private func storeSourceHandoff(_ asset: Release.Asset, appID: String, installer: SigningInstaller) async -> URL? {
        guard let app = store.apps.first(where: { $0.id == appID }),
              app.kind == .source, app.sourceMissing != true, let catalog = app.sourceURL,
              let bundleID = app.bundleId,
              installer.needsLocalIPA(for: asset, bundleID: bundleID) else { return nil }
        let cached = app.release?.verifiedPackage
        let package: VerifiedPackage?
        if cached?.assetURL == asset.url {
            package = cached
        } else {
            package = await store.verifyInstallPackage(asset, for: appID)
        }
        guard let package, bundleID.caseInsensitiveCompare(package.bundleID) == .orderedSame else { return nil }
        return installer.sourceLink(for: catalog)
    }

    private func isDownloadingIPA(_ url: URL) -> Bool {
        downloadTasks[url] != nil || ipaDownloads.transfers[url]?.status.isDownloading == true
    }

    private func startDownload(_ asset: Release.Asset, appID: String, using installer: SigningInstaller) {
        guard !isDownloadingIPA(asset.url) else { return }
        downloadTasks[asset.url] = Task {
            defer { downloadTasks[asset.url] = nil }
            if (installer == .sideStore || installer == .altStore), isAppIPA(asset.name) {
                let sourceLink = await storeSourceHandoff(asset, appID: appID, installer: installer)
                guard !Task.isCancelled else { return }
                if let link = sourceLink ?? installer.link(for: asset.url),
                   await UIApplication.shared.open(link) { return }
            }
            if installer == .feather, let package = await store.verifyInstallPackage(asset, for: appID),
               !Task.isCancelled, let link = installer.handoff(for: asset, verified: package),
               await UIApplication.shared.open(link) {
                store.recordVerifiedInstallation(package, for: appID)
                return
            }
            guard !Task.isCancelled else { return }
            let app = store.apps.first { $0.id == appID }
            downloadsStartedHere.insert(asset.url)
            ipaDownloads.start(asset, installer: installer,
                               expectedBundleID: app?.bundleId ?? app?.release?.verifiedPackage?.bundleID)
        }
    }

    private func transferProgress(_ asset: Release.Asset, received: Int64, total: Int64) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if total > 0 {
                ProgressView(value: min(Double(received) / Double(total), 1)) { Text("downloading-ipa") }
            } else {
                ProgressView { Text("downloading-ipa") }
            }
            if received > 0 {
                Text(ByteCountFormatter.string(fromByteCount: received, countStyle: .file))
                    .font(.caption.monospacedDigit())
            }
            Button("version-cancel") {
                downloadsStartedHere.remove(asset.url)
                downloadTasks[asset.url]?.cancel()
                ipaDownloads.cancel(asset.url)
            }.buttonStyle(.borderless)
        }
    }

    private func readyIPAButton(_ file: URL) -> some View {
        Button("installer-share") { showDownloadedIPA(file) }
            .buttonStyle(.borderless)
    }

    private func showDownloadedIPA(_ file: URL, assetURL: URL? = nil) {
        presentation = .shareIPA(file)
        let transfer = assetURL.flatMap { ipaDownloads.transfers[$0] }
            ?? ipaDownloads.transfers.values.first { candidate in
                if case .ready(let ready) = candidate.status { return ready == file }
                return false
            }
        if let request = transfer?.request,
           let app = store.apps.first(where: { app in
               app.release?.assets.contains(where: { $0.url == request.asset.url }) == true
                   || app.websiteAsset?.url == request.asset.url
           }), app.iconData == nil, app.iconURL == nil, app.sourceIconURL == nil {
            Task { _ = await store.verifyDownloadedPackage(file, asset: request.asset, for: app.id) }
        }
    }

    @ViewBuilder
    private func ipaTransferStatus(_ asset: Release.Asset, appID: String) -> some View {
        if let transfer = ipaDownloads.transfers[asset.url] {
            switch transfer.status {
            case .downloading(let received, let total):
                transferProgress(asset, received: received, total: total)
            case .ready:
                EmptyView() // The existing card action becomes “Share or save IPA”.
            case .failed(let error):
                let message = error is ImportError ? WatchLanguage.text("download-invalid-file") : error.localizedDescription
                Text(message).font(.caption).foregroundStyle(.secondary)
                if let installer = SigningInstaller(rawValue: transfer.request.installer) {
                    Button("retry-source") { startDownload(asset, appID: appID, using: installer) }
                        .buttonStyle(.borderless)
                }
            }
        } else if downloadTasks[asset.url] != nil {
            transferProgress(asset, received: 0, total: 0)
        }
    }

}

private struct MyAppFolder: Codable, Identifiable {
    var id = UUID()
    var name: String
    var appIDs: Set<String> = []
}

private enum SnowLighting: String {
    case day, night
}

private struct SnowBackground: View {
    let lighting: SnowLighting

    private var sky: [Color] {
        if lighting == .day {
            return [Color(red: 0.60, green: 0.71, blue: 0.81),
                    Color(red: 0.77, green: 0.85, blue: 0.91),
                    Color(red: 0.83, green: 0.89, blue: 0.94)]
        }
        return [Color(red: 0.016, green: 0.063, blue: 0.122),
                Color(red: 0.035, green: 0.145, blue: 0.271),
                Color(red: 0.051, green: 0.192, blue: 0.341)]
    }

    private var terrain: Color {
        lighting == .day ? Color(red: 0.73, green: 0.85, blue: 0.94)
                         : Color(red: 0.012, green: 0.059, blue: 0.118)
    }

    private var flakes: Color {
        lighting == .day ? Color(red: 0.97, green: 0.99, blue: 1).opacity(0.82) : .white.opacity(0.55)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion || scenePhase != .active)) { timeline in
            let phase = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 24) / 24
            ZStack {
                LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
                Canvas { context, size in
                    do {
                        let cloudColor = lighting == .day
                            ? Color(red: 0.89, green: 0.93, blue: 0.96)
                            : Color(red: 0.20, green: 0.29, blue: 0.41)
                        let drift = sin(phase * 2 * Double.pi) * size.width * 0.025
                        for index in 0..<3 {
                            let cloudWidth = size.width * (index == 1 ? 0.56 : 0.48)
                            let cloudHeight = min(size.height * 0.065, size.width * 0.14)
                            let x = size.width * (-0.15 + Double(index) * 0.38) + (index == 1 ? -drift : drift)
                            let y = size.height * (index == 1 ? 0.065 : 0.105)
                            var cloud = Path()
                            cloud.addEllipse(in: CGRect(x: x, y: y + cloudHeight * 0.32,
                                                        width: cloudWidth, height: cloudHeight * 0.68))
                            cloud.addEllipse(in: CGRect(x: x + cloudWidth * 0.17, y: y + cloudHeight * 0.15,
                                                        width: cloudWidth * 0.39, height: cloudHeight * 0.74))
                            cloud.addEllipse(in: CGRect(x: x + cloudWidth * 0.39, y: y,
                                                        width: cloudWidth * 0.42, height: cloudHeight * 0.88))
                            context.fill(cloud, with: .color(cloudColor.opacity(lighting == .day ? 0.66 : 0.38)))
                        }
                    }
                    drawLondon(context, size: size)
                    for index in 0..<34 {
                        let seed = Double(index)
                        let yFraction = (phase * Double(1 + index % 2) + seed * 0.137)
                            .truncatingRemainder(dividingBy: 1)
                        let spread = (seed * 0.6180339887).truncatingRemainder(dividingBy: 1)
                        let drift = sin(2 * Double.pi * (yFraction + seed * 0.13)) * 0.024
                        let x = size.width * (0.10 + spread * 0.87 + drift)
                        let y = size.height * yFraction
                        let radius = 0.85 + (seed * 0.37).truncatingRemainder(dividingBy: 1.15)
                        let dot = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: dot), with: .color(flakes))
                    }
                }
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawLondon(_ ctx: GraphicsContext, size: CGSize) {
        let day = lighting == .day
        let w = size.width
        let h = size.height
        let ground = h * 0.86
        let tower = w * 0.71
        let unit = min(w, h * 0.52) * 0.10
        let roof = h * 0.38
        let clock = h * 0.53
        let stone = day ? Color(red: 0.48, green: 0.53, blue: 0.58) : Color(red: 0.15, green: 0.21, blue: 0.29)
        let shadow = day ? Color(red: 0.30, green: 0.35, blue: 0.42) : Color(red: 0.07, green: 0.12, blue: 0.19)
        let frost = day ? Color(red: 0.80, green: 0.85, blue: 0.88) : Color(red: 0.37, green: 0.46, blue: 0.55)
        let gold = day ? Color(red: 0.89, green: 0.86, blue: 0.75) : Color(red: 0.94, green: 0.76, blue: 0.43)
        func box(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ c: Color) {
            ctx.fill(Path(CGRect(x: x, y: y, width: dx, height: dy)), with: .color(c))
        }
        func peak(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ c: Color) {
            var path = Path()
            path.move(to: CGPoint(x: x - dx, y: y))
            path.addLine(to: CGPoint(x: x - dx * 0.54, y: y - dy * 0.33))
            path.addLine(to: CGPoint(x: x, y: y - dy))
            path.addLine(to: CGPoint(x: x + dx * 0.54, y: y - dy * 0.33))
            path.addLine(to: CGPoint(x: x + dx, y: y))
            path.closeSubpath()
            ctx.fill(path, with: .color(c))
        }
        let palace = h * 0.763
        box(0, palace, w, ground - palace, stone.opacity(0.68))
        for i in 0..<17 {
            let x = w * (CGFloat(i) + 0.5) / 17
            peak(x, palace, w * 0.016, h * (i.isMultiple(of: 4) ? 0.051 : 0.024), shadow.opacity(0.68))
            box(x - w * 0.005, palace + h * 0.018, w * 0.010, h * 0.030,
                (day || i.isMultiple(of: 3) ? shadow : gold).opacity(0.38))
        }
        box(0, palace, w, max(1, h * 0.002), frost.opacity(0.55))
        peak(tower, roof, unit * 1.04, unit * 1.69, shadow)
        box(tower - unit * 0.026, roof - unit * 1.89, unit * 0.052, unit * 0.28, frost)
        box(tower - unit, roof, unit * 2, ground - roof, stone)
        box(tower + unit * 0.67, roof, unit * 0.33, ground - roof, shadow.opacity(0.75))
        for x in [tower - unit * 0.92, tower - unit * 0.68, tower + unit * 0.68, tower + unit * 0.92] {
            peak(x, roof, unit * 0.09, unit * 0.60, frost.opacity(0.83))
            box(x - unit * 0.028, roof, unit * 0.056, ground - roof, frost.opacity(0.42))
        }
        for y in [roof, clock - unit * 0.81, clock + unit * 0.81, ground - unit * 0.24] {
            box(tower - unit * 1.07, y, unit * 2.14, unit * 0.095, shadow)
            box(tower - unit * 1.07, y, unit * 2.14, unit * 0.031, frost.opacity(0.69))
        }
        for x in [tower - unit * 0.38, tower, tower + unit * 0.38] {
            box(x - unit * 0.076, clock + unit, unit * 0.152, (ground - clock) * 0.58, shadow.opacity(0.72))
        }
        func disc(_ radius: CGFloat, _ color: Color) {
            let bounds = CGRect(x: tower - radius, y: clock - radius, width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: bounds), with: .color(color))
        }
        if !day { disc(unit * 0.79, gold.opacity(0.15)) }
        disc(unit * 0.66, shadow)
        disc(unit * 0.55, gold)
        var ticks = Path()
        for i in 0..<12 {
            let a = Double(i) * Double.pi / 6
            let dx = CGFloat(cos(a)) * unit
            let dy = CGFloat(sin(a)) * unit
            ticks.move(to: CGPoint(x: tower + dx * 0.42, y: clock + dy * 0.42))
            ticks.addLine(to: CGPoint(x: tower + dx * 0.49, y: clock + dy * 0.49))
        }
        ctx.stroke(ticks, with: .color(shadow), lineWidth: max(1, unit * 0.034))
        var hands = Path()
        hands.move(to: CGPoint(x: tower - unit * 0.23, y: clock - unit * 0.16))
        hands.addLine(to: CGPoint(x: tower, y: clock))
        hands.addLine(to: CGPoint(x: tower + unit * 0.27, y: clock - unit * 0.28))
        ctx.stroke(hands, with: .color(shadow), style: StrokeStyle(lineWidth: max(1, unit * 0.061), lineCap: .round))
        box(0, ground, w, h - ground, terrain)
        box(0, ground, w, h * 0.003, frost.opacity(0.45))
        for i in 0..<7 {
            let x = w * (0.045 + CGFloat(i) * 0.144)
            let y = ground + h * (0.029 + CGFloat(i % 3) * 0.022)
            box(x, y, w * 0.16, max(1, h * 0.001), frost.opacity(day ? 0.32 : 0.17))
        }
    }
}

// LighthouseBackground lives in LighthouseBackground.swift as a shared root background.

extension AuroraPalette {
    var accent: Color {
        switch self {
        case .aurora: return Color(red: 0.36, green: 0.78, blue: 1)
        case .cyan: return Color(red: 0.34, green: 0.88, blue: 0.89)
        case .snow: return Color(red: 0.66, green: 0.84, blue: 1)
        case .orange: return Color(red: 1, green: 0.61, blue: 0.32)
        case .black: return Color(white: 0.85)
        case .lighthouse: return Color(red: 1.0, green: 0.85, blue: 0.35)
        }
    }

    var secondary: Color {
        switch self {
        case .aurora: return Color(red: 0.66, green: 0.36, blue: 1)
        case .snow: return Color(red: 0.85, green: 0.94, blue: 1)
        case .orange: return Color(red: 0.90, green: 0.31, blue: 0.13)
        case .cyan: return Color(red: 0.10, green: 0.66, blue: 0.70)
        case .black: return Color(white: 0.36)
        case .lighthouse: return Color(red: 0.45, green: 0.65, blue: 0.85)
        }
    }

    var topGlow: Color {
        switch self {
        case .aurora: return Color(red: 0.12, green: 0.35, blue: 0.52).opacity(0.65)
        case .orange: return Color(red: 0.66, green: 0.24, blue: 0.055).opacity(0.67)
        case .cyan: return Color(red: 0.055, green: 0.50, blue: 0.53).opacity(0.61)
        case .snow: return Color(red: 0.32, green: 0.55, blue: 0.85).opacity(0.40)
        case .lighthouse: return Color(red: 0.25, green: 0.45, blue: 0.65).opacity(0.55)
        default: return accent.opacity(0.23)
        }
    }
    var bottomGlow: Color {
        switch self {
        case .aurora: return Color(red: 0.39, green: 0.16, blue: 0.61).opacity(0.48)
        case .orange: return Color(red: 0.53, green: 0.16, blue: 0.06).opacity(0.60)
        case .cyan: return Color(red: 0.055, green: 0.33, blue: 0.40).opacity(0.54)
        case .snow: return Color(red: 0.08, green: 0.32, blue: 0.52).opacity(0.42)
        case .lighthouse: return Color(red: 0.15, green: 0.25, blue: 0.40).opacity(0.50)
        default: return secondary.opacity(0.32)
        }
    }
    var highlight: Color {
        switch self {
        case .aurora: return Color(red: 0.24, green: 0.90, blue: 0.55)
        case .snow: return Color(red: 0.92, green: 0.97, blue: 1)
        case .lighthouse: return Color(red: 1.0, green: 0.95, blue: 0.60)
        default: return accent
        }
    }
    var base: Color {
        switch self {
        case .snow: return Color(red: 0.031, green: 0.090, blue: 0.180)
        case .orange: return Color(red: 0.12, green: 0.051, blue: 0.029)
        case .cyan: return Color(red: 0.025, green: 0.085, blue: 0.096)
        case .black: return Color(white: 0.025)
        case .lighthouse: return Color(red: 0.02, green: 0.035, blue: 0.06)
        default: return Color(red: 0.025, green: 0.042, blue: 0.09)
        }
    }
    var card: Color {
        switch self {
        case .snow: return Color(red: 0.059, green: 0.145, blue: 0.259)
        case .orange: return Color(red: 0.23, green: 0.105, blue: 0.067)
        case .cyan: return Color(red: 0.08, green: 0.19, blue: 0.20)
        case .black: return Color(white: 0.11)
        case .lighthouse: return Color(red: 0.04, green: 0.07, blue: 0.11)
        default: return Color(red: 0.09, green: 0.12, blue: 0.21)
        }
    }
    var bar: Color {
        switch self {
        case .snow: return Color(red: 0.043, green: 0.114, blue: 0.212)
        case .orange: return Color(red: 0.18, green: 0.076, blue: 0.042)
        case .cyan: return Color(red: 0.046, green: 0.14, blue: 0.15)
        case .black: return Color(white: 0.08)
        case .lighthouse: return Color(red: 0.03, green: 0.055, blue: 0.09)
        default: return Color(red: 0.06, green: 0.08, blue: 0.15)
        }
    }
}

private struct AuroraBackground: View {
    let palette: AuroraPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        // Always paint the color wash independently of the animated ribbons.
        // It stays visible if iOS pauses the timeline or motion is reduced.
        ZStack {
            LinearGradient(colors: [palette.base, palette.bar, palette.base],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [palette.topGlow, .clear], center: .topTrailing,
                           startRadius: 30, endRadius: 580)
            RadialGradient(colors: [palette.bottomGlow, .clear], center: .bottomLeading,
                           startRadius: 30, endRadius: 580)
            ribbons.id(palette.rawValue)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var ribbons: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || scenePhase != .active)) { timeline in
            let phase = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 24) * 2 * Double.pi / 24
            ZStack {
                RadialGradient(colors: [palette.highlight.opacity(0.20 + 0.14 * sin(phase)), .clear],
                               center: UnitPoint(x: 0.48 + 0.22 * sin(phase), y: 0.34 + 0.18 * cos(phase)),
                               startRadius: 8, endRadius: 390)
                Canvas { context, size in
                    let w = size.width, h = size.height
                    let primary = palette.secondary
                    for index in 0..<2 {
                        let wave = phase + Double(index) * 1.55
                        let base = 0.71 + Double(index) * 0.08
                        var ribbon = Path()
                        ribbon.move(to: CGPoint(x: -30, y: h * (base + 0.06 * sin(wave))))
                        ribbon.addCurve(to: CGPoint(x: w + 35, y: h * (base - 0.34 + 0.13 * cos(wave))),
                                        control1: CGPoint(x: w * 0.32, y: h * (base + 0.23 * cos(wave))),
                                        control2: CGPoint(x: w * 0.60, y: h * (base - 0.38 + 0.20 * sin(wave))))
                        let green = palette.highlight
                        let colors = [primary.opacity(0.24), palette.accent.opacity(0.75),
                                      green.opacity(0.35 + 0.16 * sin(wave))]
                        let shading = GraphicsContext.Shading.linearGradient(Gradient(colors: colors),
                                                                              startPoint: .zero, endPoint: CGPoint(x: w, y: h))
                        context.drawLayer { layer in
                            layer.addFilter(.blur(radius: 17))
                            layer.stroke(ribbon, with: shading, lineWidth: 19)
                        }
                        context.stroke(ribbon, with: shading, lineWidth: 1)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ImportDocumentPicker: UIViewControllerRepresentable {
    let ipa: Bool
    let onSelect: ([URL]?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: ipa ? [.item] : [.json, .plainText, .data], asCopy: true)
        picker.allowsMultipleSelection = ipa
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onSelect: ([URL]?) -> Void

        init(onSelect: @escaping ([URL]?) -> Void) { self.onSelect = onSelect }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onSelect(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onSelect(nil)
        }
    }
}
struct AppIcon: View {
    let app: TrackedApp
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.accentColor)
            Text(String(app.displayName.prefix(2)).uppercased())
                .font(.caption.bold()).foregroundStyle(.white)
            // Publisher catalog entry com.xitrix.iTorrent2 (XITRIX/iTorrent).
            if app.bundleId?.lowercased() == "com.xitrix.itorrent2" ||
                (app.bundleId == nil && app.repo.lowercased() == "xitrix/itorrent") {
                Image("ITorrentIcon").resizable().scaledToFill()
            }
            if let data = app.iconData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if app.hasKeyReachShowcase, let image = UIImage(named: "KeyReachSuggestedIcon") {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = app.displayIconURL, publicURL(url.absoluteString) != nil {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
        .accessibilityHidden(true)
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct WatchBackup: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ImportError.invalidSource }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct InstalledVersionDraft {
    let appID: String
    let tracksTweak: Bool
    var version: String
    var build: String
    var tweak: String
    var tweakBuild: String
}

private struct InstalledVersionEditor: View {
    let app: TrackedApp
    let saved: Bool
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: edit, label: {
                let version = app.installedVersionLabel
                VStack(alignment: .leading, spacing: 4) {
                    Text("edit")
                    if !version.isEmpty {
                        Text(verbatim: version)
                            .foregroundStyle(.primary)
                    } else {
                        Text(LocalizedStringKey(app.isInstalled ? "installed-unknown" : "installed-version-help"))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }).buttonStyle(.borderless)
                .accessibilityIdentifier("ipa-watch-edit-version")
            if saved {
                Text("version-saved").font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("ipa-watch-version-saved")
            }
        }

    }
}

private struct InstalledVersionForm: View {
    let tracksTweak: Bool
    let save: (String, String, String, String) -> String?
    let discover: () async -> [InstalledVersionChoice]
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: InstalledVersionDraft
    @State private var error: String?
    @State private var searching = false
    @State private var choices: [InstalledVersionChoice]?
    @State private var discoveryTask: Task<Void, Never>?
    @FocusState private var focused: String?

    init(initial: InstalledVersionDraft, tracksTweak: Bool,
         save: @escaping (String, String, String, String) -> String?,
         discover: @escaping () async -> [InstalledVersionChoice], onSaved: @escaping () -> Void) {
        _draft = State(initialValue: initial)
        self.tracksTweak = tracksTweak
        self.save = save
        self.discover = discover
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    editorField(tracksTweak ? "base-installed" : "installed", text: $draft.version)
                    editorField("installed-build", text: $draft.build)
                    if tracksTweak {
                        editorField("tweak-installed", text: $draft.tweak)
                        editorField("tweak-build", text: $draft.tweakBuild)
                    }
                    Text("installed-build-optional-help")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("version-discover-packages") {
                        focused = nil
                        searching = true
                        choices = nil
                        discoveryTask = Task { @MainActor in
                            let result = await discover()
                            guard !Task.isCancelled else { return }
                            choices = result
                            searching = false
                        }
                    }
                    .disabled(searching)
                    .accessibilityIdentifier("ipa-watch-discover-builds")
                    if searching { ProgressView("checking") }
                    if let results = choices {
                        if results.isEmpty {
                            Text("version-discover-packages-empty").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("version-discover-packages-hint").font(.footnote).foregroundStyle(.secondary)
                            ForEach(results) { choice in
                                Button {
                                    draft.version = choice.version
                                    draft.build = choice.build
                                    error = nil
                                    choices = nil
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(verbatim: "\(choice.version) (\(choice.build))").font(.body.monospacedDigit())
                                        Text(verbatim: choice.assetName).font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    if let error {
                        Text(LocalizedStringKey(error)).font(.footnote).foregroundStyle(.red)
                            .accessibilityIdentifier("ipa-watch-version-error")
                    }
                }.padding()
            }
            .navigationTitle(Text("edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("version-cancel", role: .cancel) {
                        focused = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("version-save") { commit() }
                }
            }
        }
        .interactiveDismissDisabled()
        .onDisappear { discoveryTask?.cancel() }
    }

    private func editorField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(label)).font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField(LocalizedStringKey(label), text: text)
                    .accessibilityIdentifier("ipa-watch-version-field-" + label)
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(.primary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                    .focused($focused, equals: label)
                    .submitLabel(.done)
                    .onSubmit(commit)
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .opacity(text.wrappedValue.isEmpty ? 0 : 1)
                .disabled(text.wrappedValue.isEmpty)
                .accessibilityHidden(text.wrappedValue.isEmpty)
                .accessibilityLabel(Text("version-clear-field"))
                .accessibilityIdentifier("ipa-watch-version-clear-" + label)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func commit() {
        if let reason = save(draft.version, draft.build, draft.tweak, draft.tweakBuild) {
            error = reason
            return
        }
        focused = nil
        onSaved()
        dismiss()
    }
}

private struct InstalledCommitEditor: View {
    let value: String
    let save: (String) -> Void
    @State private var input = ""
    @FocusState private var editing: Bool

    var body: some View {
        TextField("installed-commit", text: $input)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($editing)
            .onAppear { input = value }
            .onChange(of: value) { if !editing { input = $0 } }
            .onChange(of: editing) { if !$0, input != value { save(input) } }
            .onSubmit { editing = false }
    }
}


private enum PersonalAIConsentScope {
    case add, settings, discovery
}

private struct PersonalAIConsentRequest: Identifiable {
    let id = UUID()
    let scope: PersonalAIConsentScope
    let route: PersonalAIRoute
    let action: (PersonalAIRoute) -> Void
}

private struct PersonalAIConfirmation: ViewModifier {
    @Binding var request: PersonalAIConsentRequest?
    let confirm: (PersonalAIConsentRequest) -> Void

    func body(content: Content) -> some View {
        // Snapshot the route and handler together, and present on their owner
        // (the settings view, Add, or the source sheet), never on all three.
        content.alert(item: $request) { item in
            let route = item.route
            let custom = route.provider == .custom
            let message = custom ? Text("personal-ai-confirm-custom-message \(route.origin)")
                                 : Text("personal-ai-confirm-free-message \(route.origin)")
            return Alert(title: Text("personal-ai-confirm-title"), message: message,
                         primaryButton: .default(Text(LocalizedStringKey(
                            custom ? "personal-ai-confirm-custom" : "personal-ai-confirm-free"
                         ))) { confirm(item) },
                         secondaryButton: .cancel(Text("personal-ai-cancel")))
        }
    }
}
