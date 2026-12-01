# IPA Watch

Track stable GitHub releases for sideloaded iOS apps. IPA Watch is an MIT-licensed project with an installable web app and a SwiftUI app for iOS 16 or later.

## Use it

1. Enter a public GitHub repository (for example, `SideStore/SideStore`).
2. Enter the version you have installed, if known. You can edit it later.
3. Check an app or use **Check all**. Open the release or one of its linked IPA assets when available.

Both apps support English, Arabic, and system light and dark modes. The web app has a language switch, and the iOS app uses the system’s preferred language for IPA Watch. Each app keeps its own local list, installed versions, and last successful checks. Edit any app’s installed version in its row. The new comparison is calculated locally as you type.

Each tracked app has a release channel. **Stable** is the default and excludes nightlies, alpha and beta builds, release candidates, and releases explicitly marked “do not use” in their title. **Beta** shows alpha, beta, and release-candidate builds. **Nightly** shows development builds. The apps scan up to 100 recent GitHub releases using both tags and release metadata. Existing tracked repositories and installed versions carry over.

The apps reuse successful REST checks for 15 minutes and send an ETag when available after that. Checks for the same repository and channel share a request. If GitHub limits requests, the apps show the reset time and automatically retry affected checks while open or when they return to the foreground.

Both apps attempt the public GitHub Releases Atom feed during rate limits or connection failures and filter it by channel. On Stable, they can also try GitHub’s latest-release redirect and validate its destination tag. These fallbacks do not provide direct IPA asset links. Browsers can block them through CORS, in which case the web app shows the saved release. The web app can also reopen offline after its service worker caches it.

Under **GitHub settings**, you can use an optional fine-grained personal access token with read access to the release repositories. iOS stores it in the device’s Keychain. The web app keeps it in page memory over HTTPS and clears it on reload or close. Both apps send it only to GitHub’s REST API. Public checks work without a token.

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
