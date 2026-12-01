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
    @Published var notice: String?
    private let storageKey = "ipa-watch-v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            do { apps = try JSONDecoder().decode([TrackedApp].self, from: data) }
            catch { notice = "storage" }
        }
    }

    private func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(apps), forKey: storageKey) }
        catch { notice = "storage" }
    }

    func add(_ input: String, installed: String) -> String? {
        guard let repo = repository(input) else { notice = "invalid"; return nil }
        guard !apps.contains(where: { $0.id == repo }) else { notice = "duplicate"; return nil }
        notice = nil
        apps.append(TrackedApp(repo: repo, installed: installed, latest: nil))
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
    }

    func check(_ id: String) async {
        guard apps.contains(where: { $0.id == id }), pending.insert(id).inserted else { return }
        errors[id] = nil
        defer { pending.remove(id) }
        do {
            let release = try await fetchRelease(id)
            guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
            apps[index].latest = release
            save()
        } catch {
            guard apps.contains(where: { $0.id == id }) else { return }
            switch error as? WatchError {
            case .missing: errors[id] = "missing"
            case .limited: errors[id] = "limited"
            default: errors[id] = "failed"
            }
        }
    }

    func checkAll() async {
        for id in apps.map(\.id) { await check(id) }
    }
}

struct WatchView: View {
    @StateObject private var store = WatchStore()
    @State private var repo = ""
    @State private var installed = ""
    @State private var checkingAll = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("repo", text: $repo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("installed", text: $installed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("add") {
                        guard let id = store.add(repo, installed: installed) else { return }
                        repo = ""
                        installed = ""
                        Task { await store.check(id) }
                    }
                    if let notice = store.notice {
                        Text(LocalizedStringKey(notice)).foregroundStyle(.secondary)
                    }
                } header: { Text("intro") }
                Section("tracked") {
                    if store.apps.isEmpty { Text("empty").foregroundStyle(.secondary) }
                    ForEach(store.apps) { app in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(app.repo).font(.headline)
                            TextField("installed", text: Binding(
                                get: { store.apps.first { $0.id == app.id }?.installed ?? "" },
                                set: { store.edit(app.id, installed: $0) }
                            ))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            if let release = app.latest {
                                Text(LocalizedStringKey(versionStatus(app.installed, release.tag).rawValue))
                                    .fontWeight(.semibold)
                                Text("Latest release: \(release.tag)")
                                Link("open", destination: release.url).buttonStyle(.borderless)
                                if let checked = release.checked {
                                    Text(checked.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                        .accessibilityLabel(Text("Last successful check: \(checked.formatted())"))
                                }
                                ForEach(release.assets) { asset in
                                    Link(asset.name, destination: asset.url).buttonStyle(.borderless)
                                }
                            }
                            if store.pending.contains(app.id) {
                                ProgressView("checking")
                            } else if let error = store.errors[app.id] {
                                Text(LocalizedStringKey(error)).foregroundStyle(.secondary)
                            }
                            HStack {
                                Button("check") { Task { await store.check(app.id) } }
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
            .navigationTitle("IPA Watch")
            .toolbar {
                Button("refresh") {
                    checkingAll = true
                    Task {
                        await store.checkAll()
                        checkingAll = false
                    }
                }
                .disabled(store.apps.isEmpty || checkingAll)
            }
        }
    }
}
