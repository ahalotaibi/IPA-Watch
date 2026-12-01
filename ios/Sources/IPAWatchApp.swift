import SwiftUI

@main
struct IPAWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchView() }
    }
}

@MainActor
final class WatchStore: ObservableObject {
    @Published private(set) var apps: [TrackedApp] = []
    @Published private(set) var pending: Set<String> = []
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var hasToken = false
    @Published private(set) var blockedUntil: Date?
    @Published private(set) var checkingAll = false
    @Published var notice: String?
    private let storageKey = "ipa-watch-v1"
    private let resetKey = "ipa-watch-anonymous-reset"
    private let authenticatedResetKey = "ipa-watch-authenticated-reset"
    private let client = ReleaseClient()
    private var anonymousReset: Date?
    private var retryTask: Task<Void, Never>?
    private var isActive = false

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
        guard !apps.contains(where: { $0.id == repo }) else { notice = "duplicate"; return nil }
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
        guard let app = apps.first(where: { $0.id == id }), pending.insert(id).inserted else { return }
        errors[id] = nil
        defer {
            pending.remove(id)
            scheduleRetry()
        }
        let result = await client.check(id, cached: app.latest, feed: app.feed, channel: app.selectedChannel)
        blockedUntil = client.blockedUntil
        if hasToken {
            UserDefaults.standard.set(blockedUntil, forKey: authenticatedResetKey)
        } else {
            anonymousReset = blockedUntil
            UserDefaults.standard.set(anonymousReset, forKey: resetKey)
        }
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        if let release = result.release {
            apps[index].latest = release
            apps[index].feed = nil
        }
        if let feed = result.feed { apps[index].feed = feed }
        errors[id] = result.warning?.rawValue
        apps[index].retry = result.warning == .limited
        save()
    }

    func checkAll() async {
        await checkBatch(apps.map(\.id))
    }

    func setActive(_ active: Bool) {
        isActive = active
        scheduleRetry()
    }

    private func checkBatch(_ ids: [String]) async {
        guard !checkingAll else { return }
        checkingAll = true
        for id in ids { await check(id) }
        checkingAll = false
        scheduleRetry()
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

struct WatchView: View {
    private enum Field: Hashable { case repository, version, token, installed(String) }

    @StateObject private var store = WatchStore()
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var field: Field?
    @State private var repo = ""
    @State private var installed = ""
    @State private var channel: ReleaseChannel = .stable
    @State private var tokenInput = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("repo", text: $repo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($field, equals: .repository)
                        .submitLabel(.next)
                        .onSubmit { field = .version }
                    TextField("installed", text: $installed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($field, equals: .version)
                        .submitLabel(.done)
                        .onSubmit(addApp)
                    Picker("channel", selection: $channel) {
                        channelOptions
                    }
                    Button("add", action: addApp)
                    if let notice = store.notice {
                        Text(LocalizedStringKey(notice)).foregroundStyle(.secondary)
                    }
                } header: { Text("intro") }
                Section("settings") {
                    DisclosureGroup("token") {
                        Text("token-help").font(.caption).foregroundStyle(.secondary)
                        SecureField("token", text: $tokenInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($field, equals: .token)
                        Button("token-save") {
                            let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !token.isEmpty, token.count <= 256,
                                  !token.contains(where: { $0.isWhitespace }) else { return }
                            tokenInput = ""
                            field = nil
                            store.setToken(token)
                        }
                        if store.hasToken {
                            Button("token-remove", role: .destructive) {
                                tokenInput = ""
                                store.setToken(nil)
                            }
                        }
                    }
                    .disabled(store.checkingAll || !store.pending.isEmpty)
                    Text(LocalizedStringKey(store.hasToken ? "token-set" : "token-unset")).foregroundStyle(.secondary)
                    if let reset = store.blockedUntil, reset > .now {
                        Text("GitHub API requests paused until \(reset.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("tracked") {
                    if store.apps.isEmpty { Text("empty").foregroundStyle(.secondary) }
                    ForEach(store.apps) { app in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(app.repo).font(.headline)
                            Picker("channel", selection: Binding(
                                get: { store.apps.first { $0.id == app.id }?.selectedChannel ?? .stable },
                                set: { value in
                                    field = nil
                                    Task { await store.changeChannel(app.id, to: value) }
                                }
                            )) {
                                channelOptions
                            }
                            .pickerStyle(.menu)
                            .disabled(store.pending.contains(app.id))
                            Text("edit").font(.caption).foregroundStyle(.secondary)
                            TextField("installed", text: Binding(
                                get: { store.apps.first { $0.id == app.id }?.installed ?? "" },
                                set: { store.edit(app.id, installed: $0) }
                            ))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel(Text("edit"))
                            .focused($field, equals: .installed(app.id))
                            .submitLabel(.done)
                            .onSubmit { field = nil }
                            if let release = app.feed ?? app.latest {
                                Text(LocalizedStringKey(versionStatus(app.installed, release.tag).rawValue))
                                    .fontWeight(.semibold)
                                Text("Latest release: \(release.tag)")
                                Link("open", destination: release.url).buttonStyle(.borderless)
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
                                ForEach(assets) { asset in
                                    Link(asset.name, destination: asset.url).buttonStyle(.borderless)
                                }
                            }
                            if store.pending.contains(app.id) {
                                ProgressView("checking")
                            } else if let error = store.errors[app.id] {
                                Text(LocalizedStringKey(error)).foregroundStyle(.secondary)
                            }
                            HStack {
                                Button("check") {
                                    field = nil
                                    Task { await store.check(app.id) }
                                }
                                    .disabled(store.pending.contains(app.id))
                                Spacer()
                                Button("remove", role: .destructive) { store.remove(app.id) }
                                    .disabled(store.pending.contains(app.id))
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: scenePhase) { store.setActive(scenePhase == .active) }
            .navigationTitle("IPA Watch")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("refresh") {
                        field = nil
                        Task { await store.checkAll() }
                    }
                    .disabled(store.apps.isEmpty || store.checkingAll)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("done") { field = nil }
                }
            }
        }
    }

    private var channelOptions: some View {
        ForEach(ReleaseChannel.allCases, id: \.self) { value in
            Text(LocalizedStringKey(value.rawValue)).tag(value)
        }
    }

    private func addApp() {
        guard let id = store.add(repo, installed: installed, channel: channel) else { return }
        field = nil
        repo = ""
        installed = ""
        channel = .stable
        Task { await store.check(id) }
    }
}
