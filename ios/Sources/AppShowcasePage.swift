import SwiftUI

struct AppShowcasePage: View {
    let app: TrackedApp
    let tracked: Bool
    let busy: Bool
    let settings: AnyView?
    let action: (() -> Void)?
    let load: () async -> AppShowcase?

    @State private var fetched: AppShowcase?
    @State private var selectedScreenshot: AppShowcaseScreenshot?

    private var media: AppShowcase? {
        let primary = app.showcase ?? fetched
        let publisher = PublisherShowcase.lookup(app)
        if var merged = primary {
            if merged.description == nil { merged.description = publisher?.description }
            if merged.screenshots.isEmpty { merged.screenshots = publisher?.screenshots ?? [] }
            if merged.features?.isEmpty != false { merged.features = publisher?.features }
            return merged
        }
        return publisher
    }
    private var keyReachFeatures: [LocalizedStringKey] {
        ["keyreach-showcase-keyboard", "keyreach-showcase-clipboard", "keyreach-showcase-themes"]
    }
    private var screenshots: [AppShowcaseScreenshot] {
        if app.hasKeyReachShowcase {
            let folder = "https://raw.githubusercontent.com/ahalotaibi/KeyReach-Releases/main/assets/screenshots/"
            return ["tools.jpg", "mac-silver-ar.jpg", "mac-silver-en.jpg", "windows-style-folders.jpg"]
                .compactMap { publicURL(folder + $0) }
                .map { AppShowcaseScreenshot(url: $0) }
        }
        let publisher = media?.screenshots ?? []
        return publisher.isEmpty ? BundledShowcasePreviews.screenshots(for: app) : publisher
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                if !screenshots.isEmpty { gallery }
                if app.hasKeyReachShowcase || media?.features?.isEmpty == false { features }
                if let description = media?.description, !description.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        heading("showcase-about")
                        Text(verbatim: description).font(.subheadline)
                            .foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let settings {
                    VStack(alignment: .leading, spacing: 8) {
                        heading("showcase-settings")
                            .accessibilityIdentifier("ipa-watch-showcase-settings")
                        settings
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .task(id: [app.id, app.repo, app.sourceURL?.absoluteString ?? "", app.sourceEntryName ?? ""]) {
            fetched = nil
            guard !app.hasKeyReachShowcase, app.showcase == nil else { return }
            let result = await load()
            if !Task.isCancelled { fetched = result }
        }
        .sheet(item: $selectedScreenshot) { image in
            NavigationStack {
                ScrollView {
                    screenshotArtwork(image, expanded: true)
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                }
                .navigationTitle("showcase-screenshots")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("done") { selectedScreenshot = nil }
                    }
                }
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                AppIcon(app: app, size: 70)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: app.displayName).font(.title2.bold())
                        .accessibilityIdentifier("ipa-watch-showcase-title")
                    if app.hasKeyReachShowcase {
                        Text(verbatim: "3amer al3otaibi").foregroundStyle(.secondary)
                    } else if let developer = app.developerName, !developer.isEmpty {
                        Text(verbatim: developer).foregroundStyle(.secondary)
                    }
                    if tracked, !app.installedVersionLabel.isEmpty {
                        Text("installed") + Text(verbatim: " · " + app.installedVersionLabel)
                    } else if let release = app.release {
                        Text(verbatim: release.versionLabel).font(.subheadline.monospacedDigit())
                    }
                    if let subtitle = media?.subtitle, subtitle != media?.description {
                        Text(verbatim: subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let bundleID = app.bundleId, !bundleID.isEmpty {
                        Text(verbatim: bundleID).font(.caption2.monospaced())
                            .foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { actions }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private var actions: some View {
        if let action {
            Button(action: action) {
                Label(LocalizedStringKey(tracked ? "showcase-check" : "track-app"),
                      systemImage: tracked ? "arrow.clockwise" : "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
            .accessibilityIdentifier("ipa-watch-showcase-primary")
        }
        if let url = app.showcaseURL {
            Link(destination: url) {
                Label(LocalizedStringKey(isAppStoreURL(url) ? "suggested-open-app-store" : "showcase-view-source"),
                      systemImage: "arrow.up.right")
            }
            .buttonStyle(.bordered)
        }
    }

    private var gallery: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("showcase-screenshots").accessibilityIdentifier("ipa-watch-showcase-gallery")
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(screenshots) { image in
                        Button { selectedScreenshot = image } label: {
                            screenshotArtwork(image, expanded: false)
                            .frame(width: CGFloat(image.aspectRatio) * 210, height: 210)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 13))
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("showcase-screenshot"))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func screenshotArtwork(_ image: AppShowcaseScreenshot, expanded: Bool) -> some View {
        if image.url.isFileURL {
            if let bitmap = UIImage(contentsOfFile: image.url.path) {
                Image(uiImage: bitmap).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary).padding(expanded ? 40 : 0)
            }
        } else {
            AsyncImage(url: image.url) { phase in
                if let picture = phase.image { picture.resizable().scaledToFit() }
                else if phase.error != nil { Image(systemName: "photo").foregroundStyle(.secondary).padding(expanded ? 40 : 0) }
                else { ProgressView().padding(expanded ? 40 : 0) }
            }
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("showcase-features")
            VStack(alignment: .leading, spacing: 10) {
                if app.hasKeyReachShowcase {
                    ForEach(keyReachFeatures.indices, id: \.self) { index in
                        Label(keyReachFeatures[index], systemImage: "checkmark.circle.fill").font(.subheadline)
                    }
                } else if let labels = media?.features {
                    ForEach(labels.indices, id: \.self) { index in
                        Label {
                            Text(verbatim: labels[index])
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        .font(.subheadline)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
    }
}
