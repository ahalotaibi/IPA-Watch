# IPA Watch

Track stable GitHub releases for sideloaded iOS apps. IPA Watch is an MIT-licensed project with an installable web app and a SwiftUI app for iOS 16 or later.

## Download IPA Watch 1.4

[Official release](https://github.com/ahalotaibi/IPA-Watch/releases/tag/v1.4) · [Unsigned iPhone IPA](https://github.com/ahalotaibi/IPA-Watch/releases/download/v1.4/IPA-Watch-1.4-unsigned.ipa) · [Website](https://ahalotaibi.github.io/IPA-Watch/landing.html) · [3amer Repo feed](https://raw.githubusercontent.com/ahalotaibi/IPA-Watch/main/source.json)

**Signing & Installation:** Sign supported IPAs with your own compatible signing identity. Ordinary installation uses local HTTPS and iOS confirmation; optional experimental paired installation uses a paired iPhone and LocalDevVPN. Support for expanded IPA archives up to 3 GB and compatible app extensions, including keyboards, widgets and share extensions, requires matching profiles. The IPA Watch download is unsigned; to keep existing data, install over your current copy using the same compatible signing identity.

**New in 1.4:** Manage IPAs in four dedicated Files folders (Input, Output, Signed, Unsigned), track Apple TV updates separately, download verified tvOS packages inside IPA Watch and share them to a compatible TV installer. Check All and background progress are improved, including Dynamic Island and large catalog handling.

**What's New:** Faster and more resilient Check All, searchable installed app scans, expanded suggested app categories with official icons and screenshots, clearer update notifications, full-screen Fogata/Ronin/I_C_U themes included in the app, and a clearer AI-agent selector in nine languages.

## iPhone screenshots

<table align="center">
  <tr><td><a href="web/landing/lighthouse-settings.jpg"><img src="web/landing/lighthouse-settings.jpg" alt="Lighthouse" width="145"></a></td><td><a href="web/landing/aurora-orange.jpg"><img src="web/landing/aurora-orange.jpg" alt="Aurora · Orange" width="145"></a></td></tr>
  <tr><td><a href="web/landing/big-ben-night.jpg"><img src="web/landing/big-ben-night.jpg" alt="Big Ben · Snow Night (Arabic)" width="145"></a></td><td><a href="web/landing/big-ben-day.jpg"><img src="web/landing/big-ben-day.jpg" alt="Big Ben · Snow Day" width="145"></a></td></tr>
</table>

## Use it

1. Enter a public GitHub repository (for example, `SideStore/SideStore`).
2. Enter the version you have installed, if known. You can edit it later.
3. Check an app or use **Check all**. The **Updates** tab counts apps with an installed version and a verified newer version. Download releases from their cards. On iOS, tapping an IPA downloads the file and opens the share sheet for compatible signing apps. In the PWA, download the file, then select it in **Choose a downloaded IPA to share** to share it as a file in browsers that support Web Share. The web app can also share a download link.

**Import apps** accepts bulk GitHub lists, AltStore or SideStore source URLs, source JSON files, and IPA files. URL imports can refresh all apps from the same source using one request. If a source blocks browser requests, import its JSON file as a snapshot. IPA import reads the main app’s name, bundle ID, marketing version, and available PNG icon locally. Icons found only in compiled asset catalogs may fall back to initials. GitHub repositories use a friendly name and initials until app metadata is available. Select **Use as installed version** to record that version after installation. Link an imported IPA to GitHub for update checks, or import a matching source.

Use **Track website or IPA** for projects published outside GitHub. Enter the official HTTPS page, official update JSON, or the IPA link. A website can declare a version and download using SoftwareApplication JSON-LD, a same-origin linked update JSON file, or a single-app AltStore source. ESign Reborn’s homepage resolves to the publisher’s official `source.json`. If a direct file URL has no `.ipa` extension, select **Treat as a direct IPA download**. The apps read the IPA’s marketing version using bounded byte-range requests when supported and retain the download link if the version cannot be verified. Browser cross-origin restrictions can prevent the PWA from reading a site or inspecting an IPA. In that case, try the publisher’s update JSON URL. The apps do not infer version numbers from filenames or page text.

An ordinary iOS app cannot read the full installed-app list or other apps’ installed versions through public APIs. URL-scheme queries can only detect apps with specific registered schemes and provide no version. IPA Watch uses explicit installed versions and local file metadata.

Both apps support English, Arabic, and system light and dark modes. The web app has a language switch, and the iOS app uses the system’s preferred language for IPA Watch. Each app keeps its own local list, installed versions, and last successful checks. Edit any app’s installed version in its row. The new comparison is calculated locally as you type.

Each tracked app has a release channel. **Stable** is the default and excludes nightlies, alpha and beta builds, release candidates, and releases explicitly marked “do not use” in their title. **Beta** shows alpha, beta, and release-candidate builds. **Nightly** shows development builds. The apps scan up to 100 recent GitHub releases using both tags and release metadata. Existing tracked repositories and installed versions carry over.

The apps reuse successful REST checks for 15 minutes and send an ETag when available after that. Checks for the same repository and channel share a request. If GitHub limits requests, the apps show the reset time and automatically retry affected checks while open or when they return to the foreground.

Both apps attempt the public GitHub Releases Atom feed during rate limits or connection failures and filter it by channel. On Stable, they can also try GitHub’s latest-release redirect and validate its destination tag. These fallbacks do not provide direct IPA asset links. Browsers can block them through CORS, in which case the web app shows the saved release. The web app can also reopen offline after its service worker caches it.

Under **GitHub settings**, you can use an optional fine-grained personal access token with read access to the release repositories. iOS stores it in the device’s Keychain. The web app keeps it in page memory over HTTPS and clears it on reload or close. Both apps send it only to GitHub’s REST API. Public checks work without a token.

On iOS, the **Add** tab holds URL tracking and imports, and **Apps** holds your tracked apps and updates. **Settings** holds Aurora, GitHub options, periodic checks, and notification controls. Enable update notifications and use **Test Notification** to verify delivery. The app shows the permissions iOS reports for alerts and Home Screen badges. Successful release checks notify once per app version, including while IPA Watch is open. The badge shows the number of apps with an available update.

On iOS, tap **Install** next to an IPA to choose SideStore, Feather, LCSign, or Share or Save. SideStore and Feather accept the verified HTTPS download URL. LCSign uses the iOS share sheet with the downloaded IPA. If a direct handoff cannot open the signing app, IPA Watch downloads the file and offers sharing instead.

Use **Mark as Installed** on an app’s card after signing and installing its update. If you handed off an IPA from IPA Watch, it offers that version. If you installed an update elsewhere, it offers the latest verified version for you to confirm. The badge and Updates list reflect the installed version you confirm, so an even newer release stays on the list.

Periodic checks run about every 30 minutes while the apps are open. iOS decides when a background refresh can run. The PWA checks while open or when it returns to the foreground and uses browser notifications where permission and service workers are supported. It has no push server.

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

## Test fixtures

The shared fixtures cover SideStore and LiveContainer release channels and a small sample IPA with a binary property list and an embedded PNG. ZIPFoundation handles archive reads in the native app.

### Installed inventory

SideStore and AltStore source JSON goes into **Available Apps**. Choose
**Import installed inventory (JSON)** for an inventory of apps you know are
installed. IPA Watch accepts this format:

```json
{"installedApps":[{"bundleIdentifier":"app.ish.iSH","installedVersion":"1.3.2","installedBuildVersion":"494"}]}
```

If the signing tool changes the bundle identifier, supply the original as
**originalBundleIdentifier**. Leave out versions or builds you cannot verify.
An IPA import reads the package metadata. Use **Use as installed version**
after you have installed that package. Existing manually entered versions
appear in **Installed Apps**.

Builds are compared when the marketing versions match and both builds are
available. IPA Watch reads **buildVersion** from source metadata and does not
infer a build from a download URL.

Apple's URL scheme API only reports whether a declared scheme has a handler.
Its Installed Application List command belongs to device management. Normal
sideloaded apps and PWAs lack access to other apps' installation metadata
and to SideStore's private inventory.

### Automatic checks, notifications and badges

Automatic checks cover confirmed installations with a configured online source
and apps you explicitly track. A GitHub repository or website you add directly
is tracked automatically. Imported catalog entries become eligible when you
confirm installation or turn on **Monitor this app**. A check on an individual
card remains available for a catalog entry you are considering. Source JSON
files are snapshots, so link or import the online catalog to refresh them.

When enabled, both apps check on launch and return to the foreground, with a
five-minute minimum between those checks. They also check periodically while
open, using release caches, conditional GitHub requests, cooldowns, and a
30-minute interval. iOS additionally requests BGAppRefreshTask opportunities.
The system schedules them based on availability, usage, and power conditions;
the requested earliest start is not a scheduled delivery time. Force-quitting
or disabling Background App Refresh can prevent background runs.

After you grant notification permission, the native app and supported web
browsers use the system's notification API. Notifications open the relevant app
in IPA Watch. The app clears the update count when you confirm installation.
The native badge uses iOS notification settings. On iOS/iPadOS 16.4 and later,
the web app must be added to the Home Screen and granted notification permission
for WebKit's notification and Badging APIs. Other browsers vary. A PWA timer
cannot run reliably after the app closes, and badge display is platform-specific.

Server monitoring feasibility: a hosted service could pool public releases
by source and channel, use publisher GitHub webhook events where installed,
and poll other catalogs with conditional requests. Web Push would need VAPID
keys and opt-in per-device subscriptions. Native remote delivery needs a
provisioned push entitlement, a matching bundle identity, and protected Apple
APNs credentials. GitHub Pages hosts static files and cannot operate that
service. This release uses local checks and notifications with no subscription.
It does not upload users' inventory, tokens or installed-version history,
and does not promise immediate alerts while the app is closed.

### Library and appearance

Home separates available catalog entries from installed and explicitly tracked
apps. Updates lists confirmed comparisons. Use Add to paste a repository, source,
website, or IPA link, or to choose an IPA or source file. Pick the entries you want
from the source preview before importing. Settings stores your preferred installer
and one of four animated palettes, including grayscale Black. Reduce Motion takes
precedence over the palette animation.

Backups include the current platform's app records, source URLs and cached
metadata. Restore adds missing entries and keeps records already on the device.
Backups do not include GitHub credentials or notification permissions.

Home has separate My Apps and Sources views. A source is a folder you can
browse without tracking its apps. Adding an entire catalog or importing the
selected entries only changes Sources. Explicitly track an individual entry
to put it in My Apps. IPA Watch uses the bundle identifier together with the
app name to distinguish variants such as Instagram and RyukGram. Removing a
source preserves tracked and installed records and marks their source as
unavailable. Check all only checks monitored entries. It shows progress,
warnings, the known update count, and the most recent successful check.

Test Token sends the saved token only to GitHub's rate-limit endpoint and
displays its core quota and reset time. It does not display the token.

### Find an update source

Import an IPA and open **Find Update Source** from the imported app. IPA Watch
checks imported catalogs and documented publisher metadata, then looks for a
matching public GitHub repository when appropriate. It keeps bundle identity
and app names separate so a modified app does not inherit the original app's
source. Developer fields are used when present in the IPA. Every link requires
confirmation. If an official site or catalog cannot establish the app identity,
IPA Watch leaves the source unset. You can check a manual URL in the same view.

Public GitHub lookup results are cached locally. Only public metadata is
requested for discovery; IPA files and GitHub tokens are not sent to search.

### Rolling Nightly releases

The Nightly channel verifies update order using published versions and builds,
or GitHub commit ancestry when both commits are known. Edit Installed commit
under App details, or import the installed IPA and confirm its version. Asset
IDs, timestamps and digests identify when to re-read metadata. They do not
establish update order on their own. IPA reads are bounded to ZIP metadata and
Info.plist. For LiveContainer, IPA Watch also reads the publisher’s manifest or
commit-pinned Info.plist. Divergent histories are shown as unverified.

Use **Change Update Source** in any tracked app’s details to review a new
catalog, repository, website, or direct IPA source. Switching sources keeps
the tracked record, installed version and build, app icon, and notification
history. **Unlink update source** keeps the record and clears the old release
information. AltStore PAL catalogs such as Stremio can provide version and
build metadata through an installation manifest. IPA Watch tracks those
releases without representing a PAL manifest as a direct IPA download.

After handing an update to an installer, IPA Watch records the offered release
and asks for confirmation when you return. Confirm only after installation
succeeds. The app uses the offered version and available build metadata, even
if the upstream Nightly changed while the installer was open. Downloading an
IPA alone does not change the installed record. Release tags with lettered
revisions, such as VidGrab 1.3.6c, are compared in release order.

## Installed app inventory

IPA Watch cannot enumerate installed apps from the iOS sandbox or from a web app. Apple’s public URL query checks a declared URL scheme, which supplies neither the list of apps nor their versions. LaunchServices’ private workspace interfaces have no public entitlement for this use. Apple’s separate Installed Application List command requires an authorized device-management enrollment. IPA Watch does not use private LaunchServices APIs or read pairing files.

SideStore uses a device pairing and LocalDevVPN for its own workflows. IPA Watch has no supported external API for reading SideStore’s My Apps list. Guests stored in LiveContainer are not system-installed apps, so a USB app scan will show the host without claiming that it scanned its guests. The imported inventory format can carry a list explicitly exported by another trusted tool. A package or catalog alone provides no evidence of an installation.

### Optional Windows USB scan

1. Install Python 3 and libimobiledevice’s [ideviceinstaller](https://github.com/libimobiledevice/ideviceinstaller/releases) (1.1.1 or newer). Make sure Windows recognizes the iPhone and that ideviceinstaller is on your PATH.
2. Connect and unlock your own iPhone and approve **Trust** on the phone when prompted.
3. From the project directory, run `py tools/scan_installed.py`. Use `--tool` to pass the full path to ideviceinstaller if needed. Use `--output` to choose a fresh filename for a later scan.
4. Transfer the JSON to your device if needed. In IPA Watch choose **Add → Scan Installed Apps**, open the JSON, then select which entries to track. The inventory and selection stay local. Update-source searches run for selected apps that lack an update source.

The USB helper queries app names, bundle identifiers, marketing versions, and builds exposed by the system. Missing metadata stays unknown. The helper does not export pairing records, app data, or icons. Existing tracked icons and remote update sources are preserved.
