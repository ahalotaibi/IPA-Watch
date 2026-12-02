import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WatchView: View {
    private enum Field: Hashable { case repository, version, token, bulk, source, website, installed(String), attach(String) }
    private struct SharedIPA: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @ObservedObject var store: WatchStore
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var field: Field?
    @State private var repo = ""
    @State private var installed = ""
    @State private var channel: ReleaseChannel = .stable
    @State private var tokenInput = ""
    @State private var bulk = ""
    @State private var source = ""
    @State private var website = ""
    @State private var directIPA = false
    @State private var websiteMode = false
    @State private var updatesOnly = false
    @State private var filePicker = false
    @State private var pickingIPA = false
    @State private var attachID: String?
    @State private var attachedRepo = ""
    @State private var downloading = Set<URL>()
    @State private var sharedIPA: SharedIPA?

    var body: some View {
        NavigationStack {
            List {
                addSection
                importSection
                settingsSection
                trackedSection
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
                    .disabled(!store.apps.contains(where: \.canCheck) || store.checkingAll)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("done") { field = nil }
                }
            }
            .fileImporter(isPresented: $filePicker,
                          allowedContentTypes: pickingIPA ? [UTType(filenameExtension: "ipa") ?? .data] : [.json],
                          allowsMultipleSelection: pickingIPA) { result in
                switch result {
                case .success(let urls):
                    let ipa = pickingIPA
                    updatesOnly = false
                    Task { await store.importFiles(urls, isIPA: ipa) }
                case .failure:
                    store.notice = pickingIPA ? "ipa-invalid" : "source-invalid"
                }
            }
            .sheet(item: $sharedIPA) { item in
                ActivitySheet(file: item.url)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var addSection: some View {
        Section {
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
                    .focused($field, equals: .website)
                    .submitLabel(.next)
                    .onSubmit { field = .version }
            } else {
                TextField("repo", text: $repo)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($field, equals: .repository)
                    .submitLabel(.next)
                    .onSubmit { field = .version }
            }
            TextField("installed", text: $installed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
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
        } header: {
            Text("intro")
        }
    }

    private var importSection: some View {
        Section {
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
                    updatesOnly = false
                    Task { await store.importRepositories(input) }
                }
                TextField("source-url", text: $source)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($field, equals: .source)
                    .submitLabel(.go)
                    .onSubmit(importURL)
                Button("source-add", action: importURL)
                Button("source-file") { selectFile(isIPA: false) }
                Button("ipa-import") { selectFile(isIPA: true) }
            }
            .disabled(store.importing)
            if store.importing {
                ProgressView("importing")
            } else if let count = store.importCount {
                Text("Imported \(count) apps").foregroundStyle(.secondary)
                if store.importFailed > 0 {
                    Text("\(store.importFailed) files could not be read").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var settingsSection: some View {
        Section("settings") {
            DisclosureGroup("token") {
                Text("token-help").font(.caption).foregroundStyle(.secondary)
                SecureField("token", text: $tokenInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($field, equals: .token)
                Button("token-save") {
                    let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !token.isEmpty, token.count <= 256, !token.contains(where: { $0.isWhitespace }) else { return }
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
            Toggle("automatic", isOn: Binding(get: { store.automatic }, set: store.setAutomatic))
            Toggle("notifications", isOn: Binding(get: { store.notifications }, set: { enabled in
                Task { await store.setNotifications(enabled) }
            }))
            if let reset = store.blockedUntil, reset > .now {
                Text("GitHub API requests paused until \(reset.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var trackedSection: some View {
        let count = store.apps.filter(\.hasUpdate).count
        let apps = updatesOnly ? store.apps.filter(\.hasUpdate) : store.apps
        return Section {
            Picker("app-list", selection: $updatesOnly) {
                Text("all-apps").tag(false)
                Text("Updates (\(count))").tag(true)
            }
            .pickerStyle(.segmented)
            if apps.isEmpty {
                Text(LocalizedStringKey(updatesOnly ? "no-updates" : "empty"))
                    .foregroundStyle(.secondary)
            }
            ForEach(apps) { app in
                appRow(app)
            }
        } header: {
            Text(LocalizedStringKey(updatesOnly ? "updates" : "tracked"))
        }
    }

    private func appRow(_ app: TrackedApp) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                AppIcon(app: app)
                VStack(alignment: .leading) {
                    Text(app.displayName).font(.headline)
                    if let identity = app.bundleId ?? (app.repo.isEmpty ? nil : app.repo), identity != app.displayName {
                        Text(identity).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if app.kind == .github {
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
            if let version = app.importedVersion {
                Text("IPA version: \(version)").font(.caption).foregroundStyle(.secondary)
                Button("use-installed") {
                    field = nil
                    store.useImportedVersion(app.id)
                }.buttonStyle(.borderless)
            }
            if app.kind == .ipa {
                attachControls(app)
            } else if app.kind == .source && app.sourceURL == nil {
                Text("source-snapshot").font(.caption).foregroundStyle(.secondary)
            }
            if let release = app.release {
                releaseDetails(app, release)
            } else if app.kind == .website, app.websiteChecked != nil {
                Text("website-unknown").foregroundStyle(.secondary)
                if let asset = app.websiteAsset {
                    downloadButton(asset)
                }
            }
            if app.kind == .website, let url = app.sourceURL {
                if app.release == nil { Link("website-open", destination: url).buttonStyle(.borderless) }
                if app.websiteChecked != nil, app.websiteAsset == nil {
                    Text("website-no-download").font(.caption).foregroundStyle(.secondary)
                }
            }
            if store.pending.contains(app.id) {
                ProgressView("checking")
            } else if let error = store.errors[app.id] {
                Text(LocalizedStringKey(error)).foregroundStyle(.secondary)
            }
            HStack {
                if app.canCheck {
                    Button("check") {
                        field = nil
                        Task { await store.check(app.id) }
                    }
                    .disabled(store.pending.contains(app.id))
                }
                Spacer()
                Button("remove", role: .destructive) { store.remove(app.id) }
                    .disabled(store.pending.contains(app.id))
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func attachControls(_ app: TrackedApp) -> some View {
        if attachID == app.id {
            TextField("repo", text: $attachedRepo)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .focused($field, equals: .attach(app.id))
                .submitLabel(.done)
                .onSubmit { attach(app) }
            Button("link-repo") { attach(app) }.buttonStyle(.borderless)
            if let notice = store.notice {
                Text(LocalizedStringKey(notice)).font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Button("link-repo") {
                attachedRepo = ""
                attachID = app.id
                field = .attach(app.id)
            }.buttonStyle(.borderless)
        }
    }

    @ViewBuilder
    private func releaseDetails(_ app: TrackedApp, _ release: Release) -> some View {
        Text(LocalizedStringKey(versionStatus(app.installed, release.tag).rawValue)).fontWeight(.semibold)
        Text("Latest release: \(release.tag)")
        if publicURL(release.url.absoluteString) != nil {
            Link(LocalizedStringKey(app.kind == .website ? "website-open" : "open"),
                 destination: release.url).buttonStyle(.borderless)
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
        ForEach(assets.filter { isAppIPA($0.name) && publicURL($0.url.absoluteString) != nil }) { asset in
            downloadButton(asset)
        }
    }

    private func downloadButton(_ asset: Release.Asset) -> some View {
        Button {
            field = nil
            Task { await download(asset) }
        } label: {
            if downloading.contains(asset.url) { ProgressView() }
            else { Label(asset.name, systemImage: "square.and.arrow.down") }
        }
        .buttonStyle(.borderless)
        .disabled(downloading.contains(asset.url))
        .accessibilityHint(Text("download-share"))
    }

    private var channelOptions: some View {
        ForEach(ReleaseChannel.allCases, id: \.self) { value in
            Text(LocalizedStringKey(value.rawValue)).tag(value)
        }
    }

    private func addApp() {
        if let url = publicURL(repo.trimmingCharacters(in: .whitespacesAndNewlines)),
           let host = url.host?.lowercased(), !["github.com", "www.github.com"].contains(host) {
            website = repo
            websiteMode = true
            addWebsite()
            return
        }
        guard let id = store.add(repo, installed: installed, channel: channel) else { return }
        field = nil
        repo = ""
        installed = ""
        channel = .stable
        updatesOnly = false
        Task { await store.check(id) }
    }

    private func selectFile(isIPA: Bool) {
        field = nil
        pickingIPA = isIPA
        filePicker = true
    }

    private func importURL() {
        field = nil
        updatesOnly = false
        Task { await store.importSourceURL(source) }
    }

    private func addWebsite() {
        guard let id = store.addWebsite(website, installed: installed, direct: directIPA) else { return }
        field = nil
        repo = ""
        website = ""
        installed = ""
        directIPA = false
        updatesOnly = false
        Task { await store.check(id) }
    }

    private func attach(_ app: TrackedApp) {
        if let linked = store.attachRepository(attachedRepo, to: app.id) {
            field = nil
            attachID = nil
            Task { await store.check(linked) }
        }
    }

    private func download(_ asset: Release.Asset) async {
        guard downloading.insert(asset.url).inserted else { return }
        defer { downloading.remove(asset.url) }
        do { sharedIPA = SharedIPA(url: try await downloadIPA(asset)) }
        catch { store.notice = "download-failed" }
    }
}

private struct AppIcon: View {
    let app: TrackedApp

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.accentColor)
            Text(String(app.displayName.prefix(2)).uppercased())
                .font(.caption.bold()).foregroundStyle(.white)
            if let data = app.iconData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = app.iconURL, publicURL(url.absoluteString) != nil {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10))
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
