# IPA Watch

Track stable GitHub releases for sideloaded iOS apps. IPA Watch is an MIT-licensed project with an installable web app and a SwiftUI app for iOS 16 or later.

## Use it

1. Enter a public GitHub repository (for example, `SideStore/SideStore`).
2. Enter the version you have installed, if known. You can edit it later.
3. Check an app or use **Check all**. Open the release or one of its linked IPA assets when available.

Both apps support English, Arabic, and system light and dark modes. The web app has a language switch, and the iOS app uses the system’s preferred language for IPA Watch. Each app keeps its own local list, installed versions, and last successful checks. The web app can reopen offline after the service worker finishes caching it. New checks need a connection and use GitHub’s unauthenticated public API, which can rate-limit requests. GitHub’s latest stable release endpoint excludes drafts and prereleases. Tags with unsupported version formats report an unknown comparison unless the two texts match. Checks run on demand. Installed versions are entered manually.

## Run on Windows

From the extracted project directory, with Python 3 and Node.js 22 or later:

```powershell
python -m http.server 8000 --bind 127.0.0.1 --directory web
```

Open [IPA Watch locally](http://127.0.0.1:8000/). Run the checks in a separate terminal:

```powershell
node --test tests/web.test.mjs
```

## Publish from your GitHub account

1. Create a public repository called `IPA-Watch`. If using the commands below, create it empty, with README and license initialization disabled.
2. Under **Settings → Pages → Build and deployment**, choose **GitHub Actions** as the source. If this setting becomes available after the first push, select it and rerun the **Web tests and GitHub Pages** workflow.
3. Upload this project to the `main` branch using GitHub Desktop or Git. From the extracted project directory:

```powershell
git init -b main
git add .
git commit -m "Build IPA Watch"
git remote add origin https://github.com/YOUR_USERNAME/IPA-Watch.git
git push -u origin main
```

Git may prompt for your identity and GitHub sign-in. The web workflow publishes from the `web` directory. Open the deployed URL shown under the workflow’s **github-pages** environment. On iPhone, open that URL in Safari and select **Share → Add to Home Screen**.

The **iOS tests and unsigned IPA** workflow runs on a GitHub-hosted Mac. After a successful run, download the **IPA-Watch-unsigned** artifact and extract `IPA-Watch-unsigned.ipa`. This device build is prepared for external signing. Installation requires a compatible signing method and valid credentials. Keep signing certificates, passwords and profiles private. The included workflows use no signing credentials and do not publish a signed release.

To build locally on a Mac with Xcode and XcodeGen, run `xcodegen generate --spec ios/project.yml --project ios`, then open `ios/IPAWatch.xcodeproj` and select the **IPAWatch** scheme and an iPhone simulator.

## Shared roadmap

- **AltStore and SideStore sources** — Add a provider for public source JSON, map source apps by bundle ID, show source version history and IPA links, and reuse GitHub’s version comparison and status display. Support source failures and preserve the last successful result.
- **IPA import** — Accept a user-selected IPA on web and iOS. Read the main app’s `Info.plist` locally and show its bundle ID, marketing version, and build number. Let the user confirm which tracked app to update. Handle binary plists, invalid archives, and bounded reads. Leave signing and installation to the user’s signing tool.
- **Shared compatibility checks** — Keep common version, source, and import fixtures so web and iOS can be tested against the same cases as providers are added.
