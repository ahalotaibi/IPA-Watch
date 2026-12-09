import { isAppStoreURL } from './website.mjs';
import { buildNumber, isInstalled, installationStatus, mergeInventory, normalizeInstalled, releaseVersions, tracksTweak, isITorrentRepository, verifyITorrentRelease,
  sourceVariant, inMyApps, catalogGroup, canTrack, installationMatch, readInventory, removeCatalog, replaceUpdateSource, unlinkUpdateSource, recordConfirmedInstallation } from './inventory.mjs';
import { repository, githubURL, versionParts } from './core.mjs';
import { channels, matchesChannel, ReleaseClient } from './releases.mjs';
import { appKey, appName, bulkRepositories, bulkSourceURLs, isAppIPA, normalizeSource, publicURL, SourceClient } from './imports.mjs';
import { CatalogError, readCatalog, readCatalogFile } from './catalogs.mjs';
import { inspectIPA } from './ipa.mjs';
import { SourceDiscovery, verifiedAutomaticSource } from './discovery.mjs';
import { commitHash, isCombinedLiveContainer, verifyCombinedNightly } from './nightly.mjs';
import { WebsiteClient } from './website.mjs';
import { applyFolderEdit, folderDuplicateNames, folderPickerApps, groupFolderApps, pruneFolderApps, removeFolder } from './folders.mjs';
import { translations } from './translations.mjs';
import { aboutWords, folderWords } from './string-tables.mjs';
import { appVersionDisplay } from './version.mjs';

const languages = new Set(['en', 'ar', 'es', 'fr', 'de', 'ja', 'ko', 'hi', 'ur']);
const rtlLanguages = new Set(['ar', 'ur']);
const themes = new Set(['aurora', 'snow', 'lighthouse', 'orange', 'cyan', 'black']);
const retiredThemes = new Set(['midnight-halo', 'neon-pulse', 'neon-horizon', 'sunset', 'cyberpunk', 'neonNightRoad']);
function normalizeTheme(value) {
  if (themes.has(value)) return value;
  if (retiredThemes.has(value)) return 'aurora';
  return 'aurora';
}
const extras = {
  en: {
    language: 'Language', editSource: 'Edit Source', needsSetup: 'Needs setup', githubAuthenticated: 'GitHub authenticated',
    requestsRemaining: 'requests remaining', checkingProgress: 'Checking {current} of {total} apps',
    checkedProgress: 'Checked {current} apps · {total} updates', checkSuccessCount: 'Successful checks: {count}',
    checkAvailableCount: 'Available updates: {count}', checkFailedCount: 'Could not verify: {count}',
    sourceChannel: 'Provided by source', retryCheck: 'Retry', sourceProgramCount: '{count} apps in this catalog',
    iTorrentUnverified: 'The iTorrent release could not be matched to the official catalog. Check the source and app variant, then retry.',
    bulkSourceURLs: 'Catalog URLs, one per line', bulkSourceAdd: 'Import catalogs', bulkSourceResult: 'Catalog import results'
  },
  ar: {
    language: 'اللغة', editSource: 'عدّل المصدر', needsSetup: 'يحتاج تجهيز', githubAuthenticated: 'تم التحقق من GitHub',
    requestsRemaining: 'طلب متبقي', checkingProgress: 'جاري فحص {current} من {total} تطبيق',
    checkedProgress: 'تم فحص {current} تطبيق · {total} تحديث', checkSuccessCount: 'عمليات الفحص الناجحة: {count}',
    checkAvailableCount: 'التحديثات المتاحة: {count}', checkFailedCount: 'تعذّر التحقق: {count}',
    sourceChannel: 'يحددها المصدر', retryCheck: 'أعد الفحص', sourceProgramCount: '{count} تطبيق في هذا الكتالوج',
    iTorrentUnverified: 'تعذّرت مطابقة إصدار iTorrent مع الكتالوج الرسمي. تأكد من المصدر ونسخة التطبيق وأعد الفحص.',
    bulkSourceURLs: 'روابط الكتالوجات، رابط في كل سطر', bulkSourceAdd: 'استيراد الكتالوجات', bulkSourceResult: 'نتائج استيراد الكتالوجات'
  }
};

const words = {
  en: { intro: 'Track stable GitHub releases for the iOS apps you sideload.', repo: 'GitHub repository',
    installed: 'Installed version', add: 'Track app', list: 'Tracked apps', refresh: 'Check all',
    check: 'Check', remove: 'Remove', empty: 'Add a public GitHub repository to get started.',
    invalid: 'Enter owner/repository or a GitHub repository URL.', duplicate: 'You already track this repository.',
    missing: 'No public release found for this channel.', limited: 'GitHub rate limit reached. Affected checks will retry after the reset.',
    failed: 'Could not reach GitHub. Try again.', storage: 'Local storage is unavailable. Changes may be lost.',
    nightlyUnverified: 'Nightly comparison cannot be verified', installedCommit: 'Installed commit (optional)',
    buildUnverified: 'Version matches — build unverified', baseInstalled: 'Installed base app version',
    tweakInstalled: 'Installed tweak version', tweakBuild: 'Installed tweak build',
    latestBase: 'Latest base app', latestTweak: 'Latest tweak', versionUnknown: 'Unknown',
    update: 'Update available', current: 'Up to date', ahead: 'Installed version is newer',
    unknown: 'Version comparison unavailable', latest: 'Latest release', checking: 'Checking…',
    unchecked: 'Ready to check', checked: 'Last successful check', open: 'Open release',
    settings: 'Settings', token: 'Personal access token (optional)', tokenSave: 'Use token', tokenRemove: 'Clear token',
    tokenHelp: 'Use a read-only GitHub token. It stays in this page’s memory until you close or reload it.',
    tokenSet: 'Using a GitHub token.', tokenUnset: 'Using GitHub without a token.',
    tokenHTTPS: 'A secure HTTPS connection is required to use a token.',
    rate: 'GitHub API requests paused until', unauthorized: 'GitHub rejected the token. Replace or clear it in Settings.',
    forbidden: 'GitHub denied access to this repository.',
    feed: 'From GitHub’s Atom feed.', redirect: 'From GitHub’s latest-release redirect.',
    edit: 'Edit installed version', done: 'Done', channel: 'Release channel',
    stable: 'Stable', beta: 'Beta', nightly: 'Nightly',
    imports: 'Import apps', bulk: 'GitHub repositories, one per line', bulkAdd: 'Import repositories',
    source: 'AltStore or SideStore source URL', sourceAdd: 'Import source', json: 'Import a source JSON file',
    addSource: '+ Add Source', addSourceTitle: 'Add a source', addSourceURL: 'Source catalog URL',
    addSourceFile: 'Or choose a source JSON file', previewSource: 'Preview source', saveSource: 'Save source',
    sourceName: 'Source name', sourceSaved: 'Source saved. Its apps are listed under Sources; none were added to My Apps.',
    sourceOnly: 'This source is saved. Its apps could not be read as update links.',
    sourceTooLarge: 'This source is too large. IPA Watch can read catalogs up to 8 MB and 500 apps.',
    sourceFormat: 'This link did not return a readable AltStore or SideStore source.',
    sourceConnection: 'Could not reach this source. Check the address or your connection.',
    ipa: 'Import IPA files', shareFile: 'Choose a downloaded IPA to share', share: 'Share',
    all: 'All apps', updates: 'Updates', noUpdates: 'No updates found for apps with an installed version.',
    sourceInvalid: 'The source is invalid or too large.', sourceUnavailable: 'Could not read the source URL. Try importing its JSON file.',
    ipaInvalid: 'Could not read the IPA metadata.', imported: 'Import finished', importFailed: 'Could not import',
    duplicateImport: 'No new apps to import.', noSource: 'Add a source to check this app for updates.',
    bundleMismatch: 'That repository is already linked to a different bundle ID.',
    sourceFile: 'Source snapshot. Import its URL to check for new versions.', importedVersion: 'IPA version',
    useInstalled: 'Use as installed version', linkRepository: 'Link repository', download: 'Download',
    shareUnavailable: 'File sharing is unavailable here. Use your device’s Files app.',
    monitorApp: 'Monitor this app', markInstalled: 'Mark as installed', confirmInstall: 'Confirm you installed this update.',
    testNotification: 'Test Notification', testBody: 'This is a test notification from IPA Watch.',
    testSubmitted: 'Test notification sent.', testFailed: 'The notification could not be sent.',
    notificationPrompt: 'Notification permission has not been requested.',
    notificationUnavailable: 'Notifications are unavailable here. On iPhone, add IPA Watch to the Home Screen first.',
    navAdd: 'Add', navApps: 'Apps', navSettings: 'Settings', noticeInstalled: 'Installed', noticeUpdate: 'Update',
    tokenTest: 'Test Token', tokenReset: 'Quota resets', lastSuccess: 'Last successful check',
    noMonitored: 'Add an app or turn on monitoring to check for updates.',
    automatic: 'Check periodically while the app is open', notifications: 'Enable notifications',
    notificationsOn: 'Notifications enabled', notificationsOff: 'Notifications are disabled in this browser.',
    githubType: 'GitHub repository', websiteType: 'Official website or IPA',
    appStoreReference: 'Official version for reference only', appStoreUnavailable: 'Could not retrieve the App Store listing for this region.',
    officialStoreVersion: 'Official App Store version', openAppStore: 'Open in App Store',
    officialStoreInstallation: 'I installed this app from the App Store', noReleaseAssets: 'This release has no downloadable app IPA.',
    websiteIdentityChanged: 'This link now points to a different app. Review the update source.',
    website: 'Website, update JSON, or IPA URL', websiteDirect: 'Treat as a direct IPA download',
    websiteAdd: 'Track website or IPA', websiteInvalid: 'Enter a valid HTTPS website or IPA link.',
    websiteUnavailable: 'Could not read this website. Try its update JSON or IPA link. The browser may block access.',
    websiteUnknown: 'Latest version could not be verified from this source.',
    websiteNoDownload: 'No IPA download link was found.', websiteOpen: 'Open source' },
  ar: {
    nightlyUnverified: 'تعذّر التحقق من مقارنة Nightly', installedCommit: 'رمز الكومِت المثبّت (اختياري)',
    buildUnverified: 'الإصدار مطابق — رقم البناء غير مؤكّد', baseInstalled: 'إصدار التطبيق الأساسي المثبّت',
    tweakInstalled: 'إصدار التعديل المثبّت', tweakBuild: 'رقم بناء التعديل المثبّت',
    latestBase: 'أحدث إصدار أساسي', latestTweak: 'أحدث إصدار للتعديل', versionUnknown: 'غير معروف', intro: 'تابع إصدارات GitHub المستقرة لتطبيقات الآيفون التي تثبّتها من خارج المتجر.', repo: 'مستودع GitHub',
    installed: 'الإصدار المثبّت', add: 'تابع التطبيق', list: 'التطبيقات المتابَعة', refresh: 'افحص الكل',
    check: 'افحص', remove: 'إزالة', empty: 'أضف مستودع GitHub عاماً للبدء.',
    invalid: 'أدخل owner/repository أو رابط مستودع GitHub.', duplicate: 'أنت تتابع هذا المستودع بالفعل.',
    missing: 'لم يُعثر على إصدار عام لهذه القناة.', limited: 'بلغت حد طلبات GitHub. سيُعاد الفحص بعد إعادة الضبط.',
    failed: 'تعذّر الاتصال بـ GitHub. حاول مرة أخرى.', storage: 'التخزين المحلي غير متاح وقد تفقد التغييرات.',
    update: 'يتوفر تحديث', current: 'محدّث', ahead: 'الإصدار المثبّت أحدث',
    unknown: 'تعذّرت مقارنة الإصدارين', latest: 'آخر إصدار', checking: 'جارٍ الفحص…',
    unchecked: 'جاهز للفحص', checked: 'آخر فحص ناجح', open: 'افتح الإصدار',
    settings: 'الإعدادات', token: 'رمز الوصول الشخصي (اختياري)', tokenSave: 'استخدم الرمز', tokenRemove: 'امسح الرمز',
    tokenHelp: 'استخدم رمز GitHub للقراءة فقط. يبقى الرمز في ذاكرة الصفحة حتى تغلقها أو تعيد تحميلها.',
    tokenSet: 'يُستخدم رمز وصول GitHub.', tokenUnset: 'يُستخدم GitHub بدون رمز وصول.',
    tokenHTTPS: 'استخدام رمز الوصول يتطلب اتصال HTTPS آمناً.',
    rate: 'طلبات GitHub متوقفة مؤقتاً حتى', unauthorized: 'رفض GitHub الرمز. استبدله أو امسحه من الإعدادات.',
    forbidden: 'رفض GitHub الوصول إلى هذا المستودع.',
    feed: 'من موجز Atom في GitHub.', redirect: 'من رابط أحدث إصدار في GitHub.',
    edit: 'عدّل الإصدار المثبّت', done: 'تم', channel: 'قناة الإصدار',
    stable: 'مستقر', beta: 'تجريبي', nightly: 'ليلي',
    imports: 'استيراد التطبيقات', bulk: 'مستودعات GitHub، مستودع في كل سطر', bulkAdd: 'استورد المستودعات',
    source: 'رابط مصدر AltStore أو SideStore', sourceAdd: 'استورد المصدر', json: 'استورد ملف JSON للمصدر',
    addSource: '+ إضافة مصدر', addSourceTitle: 'إضافة مصدر', addSourceURL: 'رابط كتالوج المصدر',
    addSourceFile: 'أو اختر ملف JSON للمصدر', previewSource: 'معاينة المصدر', saveSource: 'حفظ المصدر',
    sourceName: 'اسم المصدر', sourceSaved: 'تم حفظ المصدر. تطبيقاته ظاهرة في «المصادر» وما أضيف أي منها إلى «تطبيقاتي».',
    sourceOnly: 'تم حفظ المصدر، لكن ما قدرنا نقرأ تطبيقاته كروابط تحديث.',
    sourceTooLarge: 'هذا المصدر كبير جدًا. يستطيع IPA Watch قراءة كتالوجات حتى 8 ميجابايت و500 تطبيق.',
    sourceFormat: 'هذا الرابط ما رجّع ملف مصدر AltStore أو SideStore صالح.',
    sourceConnection: 'تعذّر الوصول إلى هذا المصدر. تأكّد من الرابط أو اتصالك.',
    ipa: 'استورد ملفات IPA', shareFile: 'اختر ملف IPA منزّلاً للمشاركة', share: 'مشاركة',
    all: 'كل التطبيقات', updates: 'التحديثات', noUpdates: 'لا توجد تحديثات مكتشفة للتطبيقات التي لها إصدار مثبّت.',
    sourceInvalid: 'المصدر غير صالح أو حجمه كبير.', sourceUnavailable: 'تعذّرت قراءة الرابط. جرّب استيراد ملف JSON للمصدر.',
    ipaInvalid: 'تعذّرت قراءة معلومات ملف IPA.', imported: 'اكتمل الاستيراد', importFailed: 'تعذّر استيراد',
    duplicateImport: 'لا توجد تطبيقات جديدة للاستيراد.', noSource: 'أضف مصدرًا لفحص تحديثات هذا التطبيق.',
    bundleMismatch: 'هذا المستودع مرتبط بالفعل بمعرّف تطبيق مختلف.',
    sourceFile: 'نسخة من ملف المصدر. استورد رابط المصدر لفحص الإصدارات الجديدة.', importedVersion: 'إصدار ملف IPA',
    useInstalled: 'استخدمه كإصدار مثبّت', linkRepository: 'اربط المستودع', download: 'تنزيل',
    shareUnavailable: 'مشاركة الملفات غير متاحة هنا. استخدم تطبيق الملفات على جهازك.',
    monitorApp: 'راقب هذا التطبيق', markInstalled: 'تم التثبيت', confirmInstall: 'أكّد أنك ثبّت هذا التحديث.',
    testNotification: 'اختبار التنبيه', testBody: 'هذا تنبيه تجريبي من IPA Watch.',
    testSubmitted: 'تم إرسال تنبيه الاختبار.', testFailed: 'تعذّر إرسال التنبيه.',
    notificationPrompt: 'لم يُطلب إذن التنبيهات بعد.',
    notificationUnavailable: 'التنبيهات غير متاحة هنا. على الآيفون، أضف IPA Watch إلى الشاشة الرئيسية أولاً.',
    navAdd: 'إضافة', navApps: 'التطبيقات', navSettings: 'الإعدادات', noticeInstalled: 'المثبّت', noticeUpdate: 'التحديث',
    tokenTest: 'اختبار التوكن', tokenReset: 'تتجدّد الحصة', lastSuccess: 'آخر فحص ناجح',
    noMonitored: 'أضف تطبيق أو فعّل مراقبته عشان تفحص التحديثات.',
    automatic: 'افحص دورياً أثناء فتح التطبيق', notifications: 'فعّل التنبيهات',
    notificationsOn: 'التنبيهات مفعّلة', notificationsOff: 'التنبيهات غير مسموحة في هذا المتصفح.',
    githubType: 'مستودع GitHub', websiteType: 'موقع رسمي أو IPA',
    appStoreReference: 'الإصدار الرسمي للمرجع فقط', appStoreUnavailable: 'تعذّر جلب صفحة التطبيق من متجر هذه المنطقة.',
    officialStoreVersion: 'إصدار App Store الرسمي', openAppStore: 'افتح في App Store',
    officialStoreInstallation: 'ثبّت هذا التطبيق من App Store', noReleaseAssets: 'هذا الإصدار لا يحتوي على ملف IPA قابل للتنزيل.',
    websiteIdentityChanged: 'الرابط يشير الآن إلى تطبيق مختلف. راجع مصدر التحديث.',
    website: 'رابط الموقع أو ملف التحديث JSON أو IPA', websiteDirect: 'تعامل معه كرابط تنزيل IPA مباشر',
    websiteAdd: 'تابع الموقع أو ملف IPA', websiteInvalid: 'أدخل رابط HTTPS صالحاً لموقع أو ملف IPA.',
    websiteUnavailable: 'تعذّرت قراءة الموقع. جرّب رابط ملف التحديث JSON أو IPA. قد يمنع المتصفح الوصول.',
    websiteUnknown: 'تعذّر التحقق من آخر إصدار من هذا المصدر.',
    websiteNoDownload: 'لم يُعثر على رابط تنزيل IPA.', websiteOpen: 'افتح المصدر' }
};
const combinedErrors = {
  en: { combinedAssetMissing: 'The official Nightly release has no combined IPA.', combinedIdentityMismatch: 'The IPA does not contain the expected LiveContainer and SideStore bundle IDs.', combinedMetadataMissing: 'The combined IPA is missing a version or build.', combinedBrowserBlocked: 'GitHub blocks reading the IPA in this browser. Download and import the official combined Nightly IPA, then validate again.' },
  ar: { combinedAssetMissing: 'إصدار Nightly الرسمي ما فيه ملف IPA مدمج.', combinedIdentityMismatch: 'معرّفات LiveContainer وSideStore داخل الملف ما تطابق النسخة المطلوبة.', combinedMetadataMissing: 'الإصدار أو رقم البناء ناقص في الملف المدمج.', combinedBrowserBlocked: 'GitHub يمنع المتصفح من قراءة الملف. نزّل ملف Nightly المدمج الرسمي واستورده، ثم أعد التحقق.' }
};

const byId = id => document.getElementById(id);
let language = 'en', items = [], notice = '', checkingAll = false;
let batchStatus, lastSuccess = 0, tokenQuota, tokenError, testingToken = false;
let originFilter = 'all';
let page = 'home', searchName = '', installer = '', theme = 'aurora', preview = null, backupStatus = '';
let sourceBulkReport = [];
const openCatalogs = new Set();
const expandedFolders = new Set();
let folderRenameOnly = false;
const folderStorage = 'ipa-watch-app-folders';
const sourceStorage = 'ipa-watch-sources';
let savedSources = [];
let addingSource = false;
let sourceLoading = false;
let sourceDraft = null;
let sourceError = '';
const folderGroupNames = [
  ['suggested-featured', ["Andarium", "TubeHaus"]],
  ['suggested-tools', ['WQFiles', 'WQ Toolkit', 'Regitela', 'StikDebug', 'StikPair', 'GestaltX', 'iCTRL', 'rootshell', 'iPadn', 'Minis', 'iSH', 'iTorrent']],
  ['suggested-signing', ['SideStore', 'Feather', 'SideInstaller', 'LiveContainer', 'ryP0', 'LCSign', 'Zeus', 'ESign Reborn', 'Husk']],
  ['suggested-social', ['ASJTok', 'BHTikTok', 'BHInstagram', 'BHTwitter', 'RyukGram', 'RyukGram (Duplicate)']],
  ['suggested-entertainment', ['Stremio', 'MovieBoxPro', 'Nuvio', 'Harbor', 'VidGrab', 'Mori']],
  ['suggested-car', ['Carlizu', 'CastCar', 'CarScreen', 'APTV', 'CarCanvas']]
];
const folderText = key => (folderWords[language] ?? folderWords.en)[key];
const aboutText = key => (aboutWords[language] ?? aboutWords.en)[key];
const tubeHausRepo = 'biolend83/tubehaus';
const tubeHausDownload = 'https://github.com/biolend83/tubehaus/releases/download/app-v2.7.0/TubeHaus-2.7.0-ipad.ipa';
const tubeHausDownloadLabel = () => language === 'ar' ? 'تحميل IPA (2.7.0)' : 'Download IPA (2.7.0)';
const suggestedReferences = new Map([
  ['TubeHaus', ['GitHub', 'https://github.com/' + tubeHausRepo]],
  ['MovieBoxPro', ['Website', 'https://www.movieboxpro.app/ipa']],
  ['Harbor', ['GitHub', 'https://github.com/fslalhaitham-crypto/harbor-on-ios-']],
  ['Carlizu', ['App Store', 'https://apps.apple.com/app/id6818243651']],
  ['CastCar', ['App Store', 'https://apps.apple.com/app/id6834363699']],
  ['CarScreen', ['App Store', 'https://apps.apple.com/app/id6824029240']],
  ['APTV', ['Website', 'https://aptv.app/']]
]);
function renderSuggestedReferences() {
  const section = byId('suggested-references');
  section.replaceChildren();
  for (const key of ['suggested-featured', 'suggested-tools', 'suggested-entertainment', 'suggested-car']) {
    const apps = folderGroupNames.find(([group]) => group === key)?.[1] ?? [];
    const details = document.createElement('details');
    const title = document.createElement('summary');
    title.textContent = folderText(key);
    const list = document.createElement('ul');
    for (const name of apps) {
      const row = document.createElement('li');
      row.textContent = name === 'WQFiles' ? 'WQ Files' : name;
      const reference = suggestedReferences.get(name);
      const betaReference = name === 'CarScreen' ? ['TestFlight', 'https://testflight.apple.com/join/qhSC25jc'] : null;
      const directDownload = name === 'TubeHaus' ? [tubeHausDownloadLabel(), tubeHausDownload] : null;
      for (const [label, href] of [reference, betaReference, directDownload].filter(Boolean)) {
        const link = document.createElement('a');
        link.href = href;
        link.textContent = label;
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
        row.append(' · ', link);
      }
      list.append(row);
    }
    details.append(title, list);
    section.append(details);
  }
}

// One root-owned Lighthouse backdrop. The still frame stays visible until the
// video can actually play, and under Reduce Motion the video is never started.
const lighthouseScene = document.querySelector('.lighthouse-scene');
const lighthouseVideo = document.querySelector('.lighthouse-video');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
if (lighthouseScene && lighthouseVideo) {
  lighthouseVideo.addEventListener('playing', () => lighthouseScene.classList.add('playing'));
  lighthouseVideo.addEventListener('pause', () => lighthouseScene.classList.remove('playing'));
}
function syncLighthouse() {
  if (!lighthouseScene || !lighthouseVideo) return;
  const active = theme === 'lighthouse' && !reducedMotion.matches && !document.hidden;
  if (!active) {
    lighthouseVideo.pause();
    lighthouseScene.classList.remove('playing');
    return;
  }
  if (!lighthouseVideo.getAttribute('src')) lighthouseVideo.src = './lighthouse-loop.mp4';
  if (!lighthouseVideo.paused) return;
  const started = lighthouseVideo.play();
  if (started?.catch) started.catch(() => lighthouseScene.classList.remove('playing'));
}
let appFolders = [];
let editingFolder = null;
try {
  const saved = JSON.parse(localStorage.getItem(folderStorage) ?? '[]');
  if (Array.isArray(saved)) appFolders = saved.filter(folder => typeof folder?.id === 'string' &&
    typeof folder.name === 'string' && Array.isArray(folder.appKeys));
} catch { /* Use the ungrouped list when there is no readable folder state. */ }
try {
  const saved = JSON.parse(localStorage.getItem(sourceStorage) ?? '[]');
  if (Array.isArray(saved)) savedSources = saved.filter(source => typeof source?.id === 'string' &&
    typeof source.name === 'string' && Number.isFinite(source.count));
} catch { /* Keep the sources that were readable. */ }
let catalogNotice = '';
let importResult, importing = false, appList = 'installed', automatic = true, lastAutomatic = 0, websiteMode = false;
let shareFile;
const pending = new Set(), errors = new Map();
const client = new ReleaseClient();
const sourceClient = new SourceClient();
const websiteClient = new WebsiteClient();
const discovery = new SourceDiscovery({ catalogs: sourceClient, websites: websiteClient, releases: client, storage: localStorage });
const discoveryState = new Map();
let discoveryApp = null, manualSourceDraft = null, inventoryDraft = [];
let discoveryQueue = Promise.resolve();
const tokenAllowed = window.isSecureContext && window.location.protocol === 'https:';
let anonymousReset = 0;
let resetTimer;
try {
  installer = localStorage.getItem('ipa-watch-signer') ?? '';
  const savedTheme = localStorage.getItem('ipa-watch-palette') ?? 'aurora';
  theme = normalizeTheme(savedTheme);
  if (savedTheme && savedTheme !== theme) localStorage.setItem('ipa-watch-palette', theme);
  const savedLanguage = localStorage.getItem('ipa-watch-language');
  language = languages.has(savedLanguage) ? savedLanguage : 'en';
  items = JSON.parse(localStorage.getItem('ipa-watch-v1') ?? '[]');
  if (!Array.isArray(items)) items = [];
  let normalized = false;
  for (const item of items) {
    const before = JSON.stringify(item);
    normalizeInstalled(item);
    if (before !== JSON.stringify(item)) normalized = true;
    if (!item.provider) item.provider = 'github';
    const legacy = !channels.includes(item.channel);
    if (legacy) item.channel = 'stable';
    if (item.provider === 'github' && item.latest?.channel !== item.channel &&
        !matchesChannel(item.latest?.tag, item.channel, undefined, '', item.repo)) item.latest = null;
    if (item.provider === 'github' && item.feed?.channel !== item.channel) item.feed = null;
    if (legacy && !item.latest) item.retry = true;
  }
  if (normalized) localStorage.setItem('ipa-watch-v1', JSON.stringify(items));
  const reset = Number(localStorage.getItem('ipa-watch-anonymous-reset'));
  if (Number.isFinite(reset) && reset > Date.now()) anonymousReset = reset;
  client.blockedUntil = anonymousReset;
  automatic = localStorage.getItem('ipa-watch-periodic') !== 'off';
  lastAutomatic = Number(localStorage.getItem('ipa-watch-last-periodic')) || 0;
  lastSuccess = Number(localStorage.getItem('ipa-watch-last-success')) ||
    Math.max(0, ...items.map(item => Date.parse(item.feed?.checked ?? item.latest?.checked) || 0));
} catch { notice = 'storage'; }

const inventoryWords = {
  en: { installedApps: 'Installed Apps', availableApps: 'Available Apps', inventoryFile: 'Scan Installed Apps',
    inventoryHelp: 'Choose an installed-app list from a trusted USB scan. iOS and the browser cannot scan the phone directly.',
    trackInventory: 'Track Selected Apps',
    inventoryInvalid: 'Choose a JSON file with a valid installedApps list.', installedUnknown: 'Installed version unknown',
    build: 'Installed build number', confirmUnknown: 'Confirm installed (version unknown)' },
  ar: {
    nightlyUnverified: 'تعذّر التحقق من مقارنة Nightly', installedCommit: 'رمز الكومِت المثبّت (اختياري)',
    buildUnverified: 'الإصدار مطابق — رقم البناء غير مؤكّد', baseInstalled: 'إصدار التطبيق الأساسي المثبّت',
    tweakInstalled: 'إصدار التعديل المثبّت', tweakBuild: 'رقم بناء التعديل المثبّت',
    latestBase: 'أحدث إصدار أساسي', latestTweak: 'أحدث إصدار للتعديل', versionUnknown: 'غير معروف', installedApps: 'التطبيقات المثبّتة', availableApps: 'التطبيقات المتاحة', inventoryFile: 'افحص التطبيقات المثبّتة',
    inventoryHelp: 'اختر ملف التطبيقات الناتج من فحص USB لجهاز موثوق. الآيفون والمتصفح ما يتيحون الفحص المباشر من داخل IPA Watch.',
    trackInventory: 'تابع التطبيقات المحددة',
    inventoryInvalid: 'اختر ملف JSON يحتوي على قائمة installedApps صالحة.', installedUnknown: 'الإصدار المثبّت غير معروف',
    build: 'رقم البناء المثبّت', confirmUnknown: 'تأكيد التثبيت (الإصدار غير معروف)' }
};
const originLabels = {
  en: { filter: 'Source', all: 'All sources', github: 'GitHub repository', catalog: 'Source catalog',
    file: 'IPA file', link: 'Direct IPA link', website: 'Website', inventory: 'Installed inventory',
    empty: 'No apps from this source.' },
  ar: {
    nightlyUnverified: 'تعذّر التحقق من مقارنة Nightly', installedCommit: 'رمز الكومِت المثبّت (اختياري)',
    buildUnverified: 'الإصدار مطابق — رقم البناء غير مؤكّد', baseInstalled: 'إصدار التطبيق الأساسي المثبّت',
    tweakInstalled: 'إصدار التعديل المثبّت', tweakBuild: 'رقم بناء التعديل المثبّت',
    latestBase: 'أحدث إصدار أساسي', latestTweak: 'أحدث إصدار للتعديل', versionUnknown: 'غير معروف', filter: 'المصدر', all: 'كل المصادر', github: 'مستودع GitHub', catalog: 'كتالوج التطبيقات',
    file: 'ملف IPA', link: 'رابط IPA مباشر', website: 'موقع ويب', inventory: 'قائمة التطبيقات المثبّتة',
    empty: 'ما فيه تطبيقات من هذا المصدر.' }
};
const libraryWords = {
  en: { bulkSourceURLs: 'Catalog URLs, one per line', bulkSourceAdd: 'Import catalogs', bulkSourceResult: 'Catalog import results',
    bulkSourceSaved: 'Saved catalogs', bulkSourceFailed: 'Failed catalogs', bulkSourceNone: 'No valid catalog URLs.',
    findSource: 'Find Update Source', findingSource: 'Looking for an update source…',
    noReliableSource: 'No source could be verified. Try the app’s official website, catalog, App Store link, or direct IPA link.', manualSource: 'Enter a source URL or GitHub repository',
    reviewSource: 'Identity needs review', catalogMatch: 'Matches the app name and publisher metadata',
    manualEntry: 'Enter Source Manually', sourceHeading: 'Update Source', githubReleaseChannel: 'GitHub release channel', validateSource: 'Validate Source', validatingSource: 'Validating source…',
    manualSourceFailed: 'This link did not return a matching release. Check the URL and app variant.', saveSource: 'Save',
    changeSource: 'Change Update Source', unlinkSource: 'Unlink update source', unlinkConfirm: 'Unlink this source and keep the app?',
    sourceConflict: 'Could not replace the source. Confirm the app identity and try again.',
    useSource: 'Use this source', confirmSource: 'Confirm this source publishes updates for this exact app.',
    unknownVersion: 'Version unavailable', home: 'Home', tracked: 'My Apps', sources: 'Sources', local: 'Local imports', trackApp: 'Track App',
    trackedApp: 'Tracked', removeCatalog: 'Remove source', keepTracked: 'Apps in My Apps will be kept.',
    missingSource: 'Update source is no longer available.', alreadyTracked: 'This app is already tracked.',
    noSources: 'No sources or imported files here.', addCatalog: 'Add entire catalog', search: 'Search apps', details: 'App details', sign: 'Preferred installer',
    ask: 'Ask each time', palette: 'Theme', aurora: 'Aurora', snow: 'Snow', orange: 'Orange', cyan: 'Cyan', black: 'Black', lighthouse: 'Lighthouse',
    resetMyApps: 'Clear My Apps', resetMyAppsConfirm: 'Remove every app from My Apps? Your installed apps and imported catalogs will stay.',
    export: 'Export backup', restore: 'Restore backup', restored: 'Apps and sources restored.',
    invalidBackup: 'This backup could not be read.', advanced: 'Advanced settings', select: 'Choose apps to import',
    selected: 'Import selected', cancel: 'Cancel', smart: 'GitHub, source, website or IPA link',
    addSource: '+ Add Source', addSourceTitle: 'Add a source', addSourceURL: 'Source catalog URL',
    addSourceFile: 'Or choose a source JSON file', previewSource: 'Preview source', saveSource: 'Save source',
    sourceName: 'Source name' },
  ar: { bulkSourceURLs: 'روابط الكتالوجات، رابط في كل سطر', bulkSourceAdd: 'استيراد الكتالوجات', bulkSourceResult: 'نتائج استيراد الكتالوجات',
    bulkSourceSaved: 'الكتالوجات المحفوظة', bulkSourceFailed: 'الكتالوجات الفاشلة', bulkSourceNone: 'لا توجد روابط كتالوج صالحة.',
    findSource: 'ابحث عن مصدر تحديث', findingSource: 'جاري البحث عن مصدر تحديث…',
    noReliableSource: 'ما قدرنا نتحقق من المصدر. جرّب رابط الموقع الرسمي أو الكتالوج أو App Store أو رابط IPA مباشر.', manualSource: 'أدخل رابط المصدر أو مستودع GitHub',
    reviewSource: 'تأكّد من هوية التطبيق', catalogMatch: 'مطابق لاسم التطبيق وبيانات الناشر',
    manualEntry: 'أدخل المصدر يدويًا', sourceHeading: 'مصدر التحديث', githubReleaseChannel: 'قناة إصدار GitHub', validateSource: 'تحقّق من المصدر', validatingSource: 'جاري التحقق من المصدر…',
    manualSourceFailed: 'الرابط ما رجّع إصدار يطابق التطبيق. تأكّد من الرابط ونسخة التطبيق.', saveSource: 'حفظ',
    changeSource: 'غيّر مصدر التحديث', unlinkSource: 'فك ربط مصدر التحديث', unlinkConfirm: 'تفك الربط وتحتفظ بالتطبيق؟',
    sourceConflict: 'تعذّر تغيير المصدر. تأكّد من هوية التطبيق وحاول مرة ثانية.',
    useSource: 'استخدم هذا المصدر', confirmSource: 'أكّد أن هذا المصدر ينشر تحديثات لنفس التطبيق.',
    unknownVersion: 'الإصدار غير متاح', home: 'الرئيسية', tracked: 'تطبيقاتي', sources: 'المصادر', local: 'الملفات المستوردة', trackApp: 'تابع التطبيق',
    trackedApp: 'متابَع', removeCatalog: 'إزالة المصدر', keepTracked: 'التطبيقات في «تطبيقاتي» راح تبقى.',
    missingSource: 'مصدر التحديث غير متاح.', alreadyTracked: 'هذا التطبيق متابَع بالفعل.',
    noSources: 'ما فيه مصادر أو ملفات مستوردة هنا.', addCatalog: 'إضافة الكتالوج بالكامل', search: 'ابحث عن تطبيق', details: 'تفاصيل التطبيق', sign: 'أداة التثبيت المفضّلة',
    ask: 'اسألني كل مرة', palette: 'الثيم', aurora: 'أورورا', snow: 'ثلج', orange: 'برتقالي', cyan: 'سماوي', black: 'أسود', lighthouse: 'المنارة',
    resetMyApps: 'امسح قائمة تطبيقاتي', resetMyAppsConfirm: 'تشيل كل التطبيقات من «تطبيقاتي»؟ تطبيقات الآيفون والكتالوجات اللي استوردتها راح تبقى.',
    export: 'تصدير نسخة احتياطية', restore: 'استعادة نسخة احتياطية', restored: 'تمت استعادة التطبيقات والمصادر.',
    invalidBackup: 'تعذّرت قراءة النسخة الاحتياطية.', advanced: 'إعدادات متقدمة', select: 'اختر التطبيقات للاستيراد',
    selected: 'استيراد المحدّد', cancel: 'إلغاء', smart: 'رابط GitHub أو مصدر أو موقع أو ملف IPA',
    addSource: '+ إضافة مصدر', addSourceTitle: 'إضافة مصدر', addSourceURL: 'رابط كتالوج المصدر',
    addSourceFile: 'أو اختر ملف JSON للمصدر', previewSource: 'معاينة المصدر', saveSource: 'حفظ المصدر',
    sourceName: 'اسم المصدر' }
};
const localized = (table, entries, key) => translations[language]?.[table]?.[key] ?? entries[language]?.[key] ?? entries.en[key];
const w = key => localized('libraryWords', libraryWords, key) ?? localized('words', words, key) ?? localized('extras', extras, key);
const t = key => localized('inventoryWords', inventoryWords, key) ?? localized('words', words, key) ??
  localized('combinedErrors', combinedErrors, key) ?? localized('extras', extras, key);
const origin = key => localized('originLabels', originLabels, key);
const message = (key, values = {}) => localized('extras', extras, key)
  .replace(/\{(\w+)\}/g, (_, field) => values[field] ?? '');

function appOrigin(item) {
  switch (item.provider) {
    case 'ipa': return item.inventoryOnly ? 'inventory' : 'file';
    case 'website': return item.websiteDirect ? 'link' : 'website';
    case 'source': return 'catalog';
    default: return 'github';
  }
}
function saveAppFolders(folders) {
  try {
    localStorage.setItem(folderStorage, JSON.stringify(folders));
    appFolders = folders;
    return true;
  } catch {
    notice = 'storage';
    render();
    return false;
  }
}

function moveAppToFolder(key, folderID) {
  if (folderID) expandedFolders.add(folderID);
  saveAppFolders(appFolders.map(folder => ({
    ...folder,
    appKeys: [...folder.appKeys.filter(id => id !== key), ...(folder.id === folderID ? [key] : [])]
  })));
  render();
}

const folderSectionIcons = {
  'suggested-featured': '★', 'suggested-tools': '🛠', 'suggested-signing': '✍',
  'suggested-social': '💬', 'suggested-entertainment': '▶', 'suggested-car': '🚗', 'my-apps': '📱'
};
let folderSearchName = '';
let folderDraftKeys = new Set();
let folderOpenInitialized = false;
const openFolderSections = new Set(['suggested-featured']);

function folderOtherNames(key) {
  return folderDuplicateNames(appFolders, key, editingFolder);
}

function renderFolderPicker() {
  const picker = byId('folder-picker');
  picker.replaceChildren();
  if (folderRenameOnly) return;
  const query = folderSearchName.trim().toLowerCase();
  const candidates = folderPickerApps(appFolders, items.filter(inMyApps), editingFolder, appKey);
  const matching = query ? candidates.filter(item => appName(item).toLowerCase().includes(query)) : candidates;
  const groups = groupFolderApps(matching, folderGroupNames, item => appName(item), 'my-apps');
  if (!folderOpenInitialized && groups.length) {
    openFolderSections.clear();
    openFolderSections.add(groups[0][0]);
    for (const [key, entries] of groups) {
      if (entries.some(item => folderDraftKeys.has(appKey(item)))) openFolderSections.add(key);
    }
    folderOpenInitialized = true;
  }
  if (!groups.length) {
    picker.append(element('p', folderText(query ? 'searchEmpty' : 'empty')));
    return;
  }
  for (const [key, entries] of groups) {
    const title = key === 'my-apps' ? folderText('back') : folderText(key);
    const expanded = Boolean(query) || openFolderSections.has(key);
    const section = element('details');
    section.className = 'folder-picker-section';
    section.dataset.section = key;
    section.open = expanded;
    section.ontoggle = () => {
      if (folderSearchName.trim()) return;
      if (section.open) openFolderSections.add(key); else openFolderSections.delete(key);
    };
    const heading = element('summary');
    heading.className = 'folder-picker-heading';
    const icon = element('span', folderSectionIcons[key] ?? '📁');
    icon.className = 'folder-picker-icon';
    icon.setAttribute('aria-hidden', 'true');
    const name = element('span', title);
    name.className = 'folder-picker-name';
    const count = element('span', new Intl.NumberFormat(language).format(entries.length));
    count.className = 'folder-picker-count';
    const chevron = element('span', '›');
    chevron.className = 'folder-picker-chevron';
    chevron.setAttribute('aria-hidden', 'true');
    heading.append(icon, name, count, chevron);
    section.append(heading);
    const rows = element('div');
    rows.className = 'folder-picker-rows';
    for (const item of entries) {
      const keyOfApp = appKey(item);
      const row = element('label');
      row.className = 'folder-picker-row';
      const text = element('div');
      text.className = 'folder-picker-row-text';
      text.append(appHeader(item));
      const others = folderOtherNames(keyOfApp);
      if (others.length) {
        const hint = element('small', folderText('alsoIn').replace('{names}', others.join(', ')));
        hint.className = 'folder-also-in';
        text.append(hint);
      }
      const select = element('input');
      select.type = 'checkbox';
      select.value = keyOfApp;
      select.checked = folderDraftKeys.has(keyOfApp);
      select.onchange = () => {
        if (select.checked) folderDraftKeys.add(keyOfApp); else folderDraftKeys.delete(keyOfApp);
      };
      row.append(text, select);
      rows.append(row);
    }
    section.append(rows);
    picker.append(section);
  }
}

function showFolderEditor(folder = null, renameOnly = false) {
  editingFolder = folder?.id ?? null;
  folderRenameOnly = renameOnly;
  folderSearchName = '';
  folderDraftKeys = new Set(folder?.appKeys ?? []);
  folderOpenInitialized = false;
  openFolderSections.clear();
  openFolderSections.add('suggested-featured');
  byId('folder-dialog-title').textContent = folderText(!folder ? 'new' : renameOnly ? 'rename' : 'edit');
  byId('folder-name-label').textContent = folderText('name');
  byId('folder-name').value = folder?.name ?? '';
  byId('folder-save').textContent = folderText('save');
  byId('folder-cancel').textContent = folderText('cancel');
  byId('folder-search').value = '';
  byId('folder-search').placeholder = folderText('search');
  byId('folder-search').setAttribute('aria-label', folderText('search'));
  byId('folder-search-wrap').hidden = renameOnly;
  renderFolderPicker();
  byId('folder-dialog').showModal();
  byId('folder-name').focus();
}

function folderRow(folder, count, members) {
  const row = element('li');
  row.className = 'my-app-folder';
  row.dataset.folderID = folder.id;
  const expanded = Boolean(searchName) || expandedFolders.has(folder.id);

  const header = element('div');
  header.className = 'my-app-folder-header';
  const toggle = element('button');
  toggle.type = 'button';
  toggle.className = 'my-app-folder-toggle';
  toggle.setAttribute('aria-expanded', String(expanded));
  const icon = element('span', '📁');
  icon.setAttribute('aria-hidden', 'true');
  const name = element('bdi', folder.name);
  name.className = 'my-app-folder-name';
  const total = element('small', new Intl.NumberFormat(language).format(count));
  total.className = 'my-app-folder-count';
  const chevron = element('span', '›');
  chevron.className = 'my-app-folder-chevron';
  chevron.setAttribute('aria-hidden', 'true');
  toggle.append(icon, name, total, chevron);
  toggle.onclick = () => {
    if (expandedFolders.has(folder.id)) expandedFolders.delete(folder.id);
    else expandedFolders.add(folder.id);
    render();
  };

  const options = element('details');
  options.className = 'my-app-folder-options';
  const summary = element('summary', '⋯');
  summary.setAttribute('role', 'button');
  summary.setAttribute('aria-label', folderText('options'));
  const menu = element('div');
  menu.className = 'folder-menu-actions';
  const action = (key, run) => {
    const item = element('button', folderText(key));
    item.type = 'button';
    item.onclick = run;
    return item;
  };
  menu.append(
    action('rename', () => showFolderEditor(folder, true)),
    action('edit', () => showFolderEditor(folder)),
    action('delete', () => {
      if (saveAppFolders(removeFolder(appFolders, folder.id))) expandedFolders.delete(folder.id);
      options.open = false;
      render();
    })
  );
  options.append(summary, menu);
  header.append(toggle, options);
  row.append(header);

  if (expanded) {
    const apps = element('ul');
    apps.className = 'my-app-folder-apps';
    apps.append(...members);
    row.append(apps);
  }
  return row;
}

byId('folder-new').onclick = () => showFolderEditor();
byId('folder-cancel').onclick = () => byId('folder-dialog').close();
byId('folder-search').oninput = event => {
  folderSearchName = event.target.value;
  renderFolderPicker();
};
byId('folder-form').onsubmit = event => {
  event.preventDefault();
  const input = byId('folder-name');
  const name = input.value.trim();
  if (!name) { input.value = ''; input.reportValidity(); return; }
  const available = new Set(items.filter(inMyApps).map(appKey));
  const appKeys = [...folderDraftKeys].filter(key => available.has(key));
  const id = editingFolder ?? crypto.randomUUID();
  const folders = applyFolderEdit(appFolders, { id }, { name, appKeys, renameOnly: folderRenameOnly });
  if (saveAppFolders(folders)) byId('folder-dialog').close();
  render();
};

function save() {
  try {
    localStorage.setItem('ipa-watch-v1', JSON.stringify(items));
    if (appFolders.length) {
      const tracked = items.filter(inMyApps).map(appKey);
      const folders = pruneFolderApps(appFolders, tracked);
      if (folders.some((folder, index) => folder.appKeys.length !== appFolders[index].appKeys.length)) saveAppFolders(folders);
    }
    localStorage.setItem(sourceStorage, JSON.stringify(savedSources));
    localStorage.setItem('ipa-watch-language', language);
    localStorage.setItem('ipa-watch-anonymous-reset', String(anonymousReset));
    localStorage.setItem('ipa-watch-periodic', automatic ? 'on' : 'off');
    localStorage.setItem('ipa-watch-last-periodic', String(lastAutomatic));
    if (lastSuccess) localStorage.setItem('ipa-watch-last-success', String(lastSuccess));
  } catch { notice = 'storage'; }
}
function element(tag, value) {
  const node = document.createElement(tag);
  if (value) node.textContent = value;
  return node;
}
function button(label, action) {
  const node = element('button', t(label));
  node.type = 'button';
  node.onclick = action;
  return node;
}
function link(label, url) {
  const node = element('a', label);
  const safe = publicURL(url);
  if (safe) node.href = safe;
  return node;
}

const visibleRelease = item => item.feed ?? item.latest;
const hasUpdate = item => {
  const release = visibleRelease(item);
  return release && isInstalled(item) && installationStatus(item, release) === 'update';
};
const canCheck = item => item.provider === 'github' || Boolean(item.sourceURL);
const monitors = item => canCheck(item) && inMyApps(item) && item.monitorUpdates !== false;
const sendingNotifications = new Set();
let focusedUpdate;
let lastBadge;
let testNotificationStatus = '';

function syncUpdateBadges() {
  const count = items.filter(hasUpdate).length;
  byId('installed-total').textContent = items.filter(isInstalled).length;
  byId('updates-total').textContent = count;
  byId('current-total').textContent = items.filter(item => isInstalled(item) && visibleRelease(item) &&
    installationStatus(item, visibleRelease(item)) === 'current').length;
  for (const id of ['updates-badge', 'apps-badge']) {
    const badge = byId(id);
    badge.hidden = count === 0;
    badge.textContent = count ? String(count) : '';
  }
  if (count === lastBadge || typeof navigator.setAppBadge !== 'function') return;
  lastBadge = count;
  Promise.resolve().then(() => !count && typeof navigator.clearAppBadge === 'function'
    ? navigator.clearAppBadge() : navigator.setAppBadge(count))
    .catch(() => { if (lastBadge === count) lastBadge = undefined; });
}

function openUpdate(key) {
  const item = items.find(app => appKey(app) === key);
  if (!item) return;
  focusedUpdate = key;
  searchName = '';
  page = hasUpdate(item) ? 'updates' : 'home';
  originFilter = 'all';
  appList = hasUpdate(item) ? 'updates' : inMyApps(item) ? 'installed' : 'available';
  render();
  const row = [...byId('list').children].find(node => node.dataset.appKey === key);
  row?.scrollIntoView({ block: 'start' });
  row?.focus({ preventScroll: true });
}

const supportsNotifications = () => 'Notification' in window && 'serviceWorker' in navigator;

function appHeader(item) {
  const header = element('div');
  header.className = 'app-title';
  const name = appName(item);
  const iconURL = /^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(item.icon ?? '') ? item.icon : publicURL(item.iconURL);
  // Publisher catalog entry com.xitrix.iTorrent2 (XITRIX/iTorrent).
  const hasITorrentIcon = item.bundleId?.toLowerCase() === 'com.xitrix.itorrent2' ||
    (!item.bundleId && isITorrentRepository(item.repo));
  const bundledIcon = hasITorrentIcon ? './icons/itorrent.png' : null;
  const image = element('span', name.slice(0, 2).toUpperCase());
  image.className = 'app-icon';
  image.setAttribute('aria-hidden', 'true');
  if (iconURL || bundledIcon) {
    const icon = element('img');
    icon.src = iconURL ?? bundledIcon;
    icon.alt = '';
    icon.referrerPolicy = 'no-referrer';
    icon.loading = 'lazy';
    icon.addEventListener('error', () => {
      if (bundledIcon && icon.getAttribute('src') !== bundledIcon) icon.src = bundledIcon;
      else icon.remove();
    });
    image.append(icon);
  }
  const text = element('div');
  const title = element('h3', name);
  title.dir = 'auto';
  text.append(title);
  const version = [item.installed, item.installedTweak].filter(Boolean).join(' / ');
  if (version) text.append(element('small', version));
  header.append(image, text);
  return header;
}

function rememberInstallation(item, release) {
  if (!item || !release) return;
  item.pendingInstallation = { release, started: Date.now(), prompted: false };
  save();
}

async function confirmInstallation(item, release) {
  if (!release || !items.includes(item)) return;
  const versions = releaseVersions(item, release);
  const label = [versions.base?.version, versions.tweak?.version].filter(Boolean).join(' / ') || release.tag;
  if (!window.confirm(appName(item) + ' · ' + label + '\n' + t('confirmInstall'))) return;
  if (!recordConfirmedInstallation(item, release)) return;
  save();
  render();
  if (hasUpdate(item)) return;
  try {
    const registration = await navigator.serviceWorker?.getRegistration();
    const delivered = await registration?.getNotifications?.({ tag: 'ipa-watch-update:' + appKey(item) });
    for (const notification of delivered ?? []) notification.close();
  } catch {}
}

function promptReturnedInstaller() {
  const newest = items.filter(item => item.pendingInstallation && !item.pendingInstallation.prompted)
    .sort((a, b) => b.pendingInstallation.started - a.pendingInstallation.started)[0];
  if (!newest) return;
  const pending = newest.pendingInstallation;
  pending.prompted = true;
  save();
  void confirmInstallation(newest, pending.release);
}

function assetLinks(assets, item, release) {
  const group = element('div');
  group.className = 'actions';
  for (const asset of assets) {
    if (!isAppIPA(asset.name) || !publicURL(asset.url)) continue;
    const download = link(t('download') + ' ' + asset.name, asset.url);
    download.download = asset.name;
    download.addEventListener('click', () => rememberInstallation(item, release));
    group.append(download);
    if (navigator.share) group.append(button('share', async () => {
      try {
        await navigator.share({ title: asset.name, url: asset.url });
        rememberInstallation(item, release);
      }
      catch (error) {
        if (error.name !== 'AbortError') { notice = 'shareUnavailable'; render(); }
      }
    }));
  }
  return group;
}

function render() {
  const active = document.activeElement;
  const editing = active?.dataset.installedRepo;
  const selection = editing ? [active.selectionStart, active.selectionEnd] : null;
  let editor;
  document.documentElement.lang = language;
  document.documentElement.dir = rtlLanguages.has(language) ? 'rtl' : 'ltr';
  byId('language-label').textContent = message('language');
  byId('language').value = language;
  byId('about-heading').textContent = aboutText('heading');
  byId('app-version-label').textContent = aboutText('version');
  byId('app-version-value').textContent = appVersionDisplay;
  const [projectLabel, starLabel, shareLabel] = ({"en":["Official GitHub Repository","Give us a Star","Share IPA Watch"],"ar":["المستودع الرسمي على GitHub","عطنا نجمة","شارك IPA Watch"],"de":["Offizielles GitHub-Repository","Gib uns einen Stern","IPA Watch teilen"],"es":["Repositorio oficial en GitHub","Danos una estrella","Compartir IPA Watch"],"fr":["Dépôt GitHub officiel","Donnez-nous une étoile","Partager IPA Watch"],"hi":["आधिकारिक GitHub रिपॉज़िटरी","हमें एक स्टार दें","IPA Watch साझा करें"],"ja":["公式 GitHub リポジトリ","スターをお願いします","IPA Watch を共有"],"ko":["공식 GitHub 저장소","별표를 눌러 주세요","IPA Watch 공유"],"ur":["آفیشل GitHub ریپوزٹری","ہمیں ایک اسٹار دیں","IPA Watch شیئر کریں"]})[language] ?? ["Official GitHub Repository","Give us a Star","Share IPA Watch"];
  byId('about-repository').textContent = projectLabel;
  byId('about-star-text').textContent = starLabel;
  byId('about-star').setAttribute('aria-label', starLabel);
  byId('about-share').textContent = shareLabel;
  for (const [id, key] of Object.entries({
    intro: 'intro', 'repo-label': 'repo', 'version-label': 'installed', 'add-label': 'add', 'channel-label': 'channel',
    tracked: 'list', refresh: 'refresh', settings: 'settings', 'token-label': 'token',
    'token-save': 'tokenSave', 'token-remove': 'tokenRemove', 'test-token': 'tokenTest', 'imports-label': 'imports',
    'bulk-label': 'bulk', 'bulk-add': 'bulkAdd', 'source-label': 'source', 'source-add': 'sourceAdd',
    'bulk-source-label': 'bulkSourceURLs', 'bulk-source-add': 'bulkSourceAdd',
    'add-github': 'githubType', 'add-website': 'websiteType', 'website-label': 'website',
    'website-version-label': 'installed', 'website-direct-label': 'websiteDirect', 'website-add': 'websiteAdd',
    'json-label': 'json', 'ipa-label': 'ipa', 'share-file-text': 'shareFile', 'share-file-action': 'share',
    'automatic-label': 'automatic', notifications: 'notifications', 'test-notification': 'testNotification',
    'bottom-add': 'navAdd', 'bottom-apps': 'navApps', 'bottom-settings': 'navSettings',
    'all-tab': 'installedApps', 'available-tab': 'availableApps', 'scan-installed': 'inventoryFile', 'scan-installed-help': 'inventoryHelp'
  })) byId(id).textContent = t(key) ?? w(key);
  byId('add').hidden = websiteMode;
  byId('website-form').hidden = !websiteMode;
  byId('add-github').setAttribute('aria-pressed', String(!websiteMode));
  byId('add-website').setAttribute('aria-pressed', String(websiteMode));
  if (byId("suggested-references").dataset.language !== language) { renderSuggestedReferences(); byId("suggested-references").dataset.language = language; }
  document.documentElement.dataset.palette = theme;
  syncLighthouse();
  byId('add-panel').hidden = page !== 'add';
  byId('settings-panel').hidden = page !== 'settings';
  byId('apps-section').hidden = page !== 'home' && page !== 'updates';
  byId('dashboard').hidden = page !== 'home';
  byId('all-tab').hidden = byId('available-tab').hidden = page !== 'home';
  byId('updates-tab').hidden = page !== 'updates';
  for (const [id, key] of Object.entries({
     'bottom-apps': 'home', 'all-tab': 'tracked', 'available-tab': 'sources', 'search-label': 'search', 'signer-label': 'sign',
    'reset-my-apps': 'resetMyApps', 'palette-label': 'palette', 'backup-export': 'export', 'backup-label': 'restore', 'advanced-label': 'advanced',
     'preview-title': 'select', 'preview-import': 'selected', 'preview-cancel': 'cancel', 'preview-all': 'addCatalog', 'repo-label': 'smart',
     'add-source': 'addSource', 'add-source-title': 'addSourceTitle', 'add-source-fetch': 'previewSource',
     'add-source-url-label': 'addSourceURL', 'add-source-file-label': 'addSourceFile',
     'add-source-name-label': 'sourceName', 'add-source-save': 'saveSource', 'add-source-cancel': 'cancel',
     'add-source-close': 'cancel'
  })) byId(id).textContent = w(key);
  byId('bottom-updates').textContent = t('updates');
  byId('installed-title').textContent = t('installedApps');
  byId('updates-total-title').textContent = t('updates');
  byId('current-title').textContent = t('current');
  byId('app-search').value = searchName;
  byId('signer').options[0].textContent = w('ask');
  byId('signer').value = installer;
  for (const option of byId('palette').options) option.textContent = w(option.value);
  byId('palette').value = theme;
  byId('reset-my-apps').disabled = checkingAll || pending.size > 0 || importing || !items.some(inMyApps);
  byId('backup-status').textContent = backupStatus ? w(backupStatus) : '';
  byId('source-preview').hidden = !preview;
  byId('add-source').hidden = !(page === 'home' && appList === 'available');
  byId('add-source-error').textContent = sourceError ? w(sourceError) : '';
  byId('add-source-preview').hidden = !sourceDraft;
  byId('add-source-fetch').disabled = sourceLoading;
  byId('add-source-save').disabled = !sourceDraft;
  if (sourceDraft) {
    byId('add-source-name').textContent = sourceDraft.summary.name;
    byId('add-source-count').textContent = message('sourceProgramCount', { count: sourceDraft.summary.count });
  }
  if (sourceBulkReport.length) {
    const saved = sourceBulkReport.filter(entry => entry.ok).length;
    const failed = sourceBulkReport.length - saved;
    byId('bulk-source-result').textContent = w('bulkSourceResult') + ': ' + saved + ' ' +
      w('bulkSourceSaved') + (failed ? ' · ' + failed + ' ' + w('bulkSourceFailed') : '') + ' — ' +
      sourceBulkReport.map(entry => `${entry.url} — ${entry.ok ? w('bulkSourceSaved') : (w(entry.error) || entry.error)}`).join(' | ');
  } else {
    byId('bulk-source-result').textContent = '';
  }
  syncUpdateBadges();
  const showFolders = page === 'home' && appList === 'installed';
  byId('folder-new').hidden = !showFolders;
  byId('folder-new').textContent = '📁 ' + folderText('new');
  byId('all-tab').setAttribute('aria-pressed', String(appList === 'installed'));
  byId('available-tab').setAttribute('aria-pressed', String(appList === 'available'));
  byId('updates-tab').setAttribute('aria-pressed', String(appList === 'updates'));
  byId('tracked').textContent = appList === 'updates' ? t('updates') : w(appList === 'installed' ? 'tracked' : 'sources');
  byId('source-filter-label').textContent = origin('filter');
  for (const option of byId('source-filter').options) option.textContent = origin(option.value);
  byId('source-filter').value = originFilter;
  byId('automatic').checked = automatic;
  const available = supportsNotifications();
  byId('notifications').hidden = !available || Notification.permission !== 'default';
  byId('test-notification').hidden = !available || Notification.permission === 'denied';
  byId('notifications-state').textContent = t(!available ? 'notificationUnavailable' :
    Notification.permission === 'granted' ? 'notificationsOn' :
    Notification.permission === 'denied' ? 'notificationsOff' : 'notificationPrompt');
  byId('test-notification-state').textContent = testNotificationStatus ? t(testNotificationStatus) : '';
  byId('share-file-label').hidden = !navigator.share || !navigator.canShare;
  byId('share-file-action').hidden = !shareFile;
  for (const id of ['bulk-add', 'source-add', 'source-file', 'inventory-file', 'ipa-file', 'bulk-source-add']) byId(id).disabled = importing;
  for (const option of byId('channel').options) option.textContent = t(option.value);
  byId('token-help').textContent = t(tokenAllowed ? 'tokenHelp' : 'tokenHTTPS');
  byId('token-state').textContent = t(client.hasToken ? 'tokenSet' : 'tokenUnset');
  byId('token').disabled = byId('token-save').disabled = !tokenAllowed || checkingAll || pending.size > 0;
  byId('token-remove').disabled = !client.hasToken || checkingAll || pending.size > 0 || testingToken;
  byId('token-save').disabled ||= testingToken;
  byId('test-token').disabled = !client.hasToken || testingToken;
  byId('token-test-state').textContent = testingToken ? t('checking') : tokenError ? t(tokenError) : tokenQuota ?
    (message('githubAuthenticated') + ' · ' + tokenQuota.remaining + '/' + tokenQuota.limit + ' ' + message('requestsRemaining')) +
      ' · ' + t('tokenReset') + ' ' + new Date(tokenQuota.reset * 1000).toLocaleString(language) : '';
  const remaining = client.blockedUntil - Date.now();
  byId('rate').textContent = remaining > 0
    ? t('rate') + ' ' + new Date(client.blockedUntil).toLocaleString(language) : '';
  clearTimeout(resetTimer);
  if (remaining > 0 || items.some(item => item.retry)) {
    const delay = remaining > 0 ? remaining + 10 : checkingAll || pending.size ? 250 : 0;
    resetTimer = setTimeout(onCooldownTimer, Math.min(delay, 2_147_483_647));
  }
  byId('notice').textContent = importResult ? t('imported') + ' (' + importResult.total + ')' +
    (importResult.failed ? ' · ' + t('importFailed') + ' (' + importResult.failed + ')' : '') : notice ? t(notice) : '';
  const matching = items.filter(item => appName(item).toLocaleLowerCase(language).includes(searchName.toLocaleLowerCase(language)));
  renderCatalogs(matching);
  const shown = (appList === 'available' ? [] : matching.filter(item =>
    appList === 'updates' ? hasUpdate(item) : inMyApps(item) || item.provider === 'ipa' && !canCheck(item)))
    .sort((a, b) => Number(Boolean(hasUpdate(b))) - Number(Boolean(hasUpdate(a))));
  byId('empty').textContent = shown.length || appList === 'available' ||
    (showFolders && !searchName && appFolders.length) ? '' : originFilter !== 'all' ? origin('empty') :
    t(appList === 'updates' ? 'noUpdates' : 'empty');
  byId('refresh').disabled = checkingAll;
  const progress = byId('check-progress');
  progress.hidden = !checkingAll || !batchStatus?.total;
  if (batchStatus?.total) {
    progress.max = batchStatus.total;
    progress.value = batchStatus.completed;
  }
  const checkedUpdates = batchStatus?.checked.filter(item => items.includes(item) && !errors.has(item) && hasUpdate(item)).length ?? 0;
  byId('check-summary').textContent = !batchStatus ? '' : !batchStatus.total ? t('noMonitored') : checkingAll
    ? message('checkingProgress', { current: Math.min(batchStatus.completed + 1, batchStatus.total), total: batchStatus.total })
    : message('checkedProgress', { current: batchStatus.completed, total: checkedUpdates });
  renderCheckResults();
  byId('check-last').textContent = lastSuccess ? t('lastSuccess') + ' · ' + new Date(lastSuccess).toLocaleString(language) : '';
  const cards = shown.map(item => {
    const row = element('li');
    row.dataset.appKey = appKey(item);
    row.tabIndex = -1;
    if (focusedUpdate === appKey(item)) row.classList.add('notification-target');
    const title = appHeader(item);
    const details = element('details');
    details.append(element('summary', w('details')));
    const type = element('small', origin(appOrigin(item)));
    const identity = appOrigin(item) === 'github' ? item.repo : item.bundleId;
    details.append(type);
    if (identity) details.append(element('p', identity));
    const version = element('input');
    version.dir = 'ltr';
    version.enterKeyHint = 'done';
    version.maxLength = 100;
    version.value = item.installed;
    version.dataset.installedRepo = appKey(item);
    if (editing === appKey(item)) editor = version;
    const label = element('label', t(tracksTweak(item) ? 'baseInstalled' : 'edit'));
    label.append(version);
    const edit = element('form');
    const done = element('button', t('done'));
    edit.className = 'installed-editor';
    edit.append(label, done);
    edit.onsubmit = event => {
      event.preventDefault();
      document.activeElement?.blur();
      version.blur();
      normalizeInstalled(item);
      save();
      render();
    };
    const channel = element('select');
    channel.disabled = pending.has(item);
    for (const value of channels) {
      const option = element('option', t(value));
      option.value = value;
      channel.append(option);
    }
    channel.value = item.channel;
    const channelLabel = element('label', t('channel'));
    channelLabel.append(channel);
    channel.onchange = () => changeReleaseChannel(item, channel.value);
    const result = element('p');
    result.setAttribute('role', 'status');
    const release = visibleRelease(item);
    if (isAppStoreURL(item.sourceURL) && !item.importedVersion && !item.importedBundleId && !item.installedTweak && item.versionLayout !== 'split') {
      const official = element('input');
      official.type = 'checkbox';
      official.checked = item.officialStoreInstallation === true;
      official.onchange = () => { item.officialStoreInstallation = official.checked; save(); render(); void notifyUpdates([item]); };
      const label = element('label');
      label.append(official, t('officialStoreInstallation'));
      details.append(label);
    }
    const updateStatus = () => {
      const key = release ? installationStatus(item, release) : 'unchecked';
      result.textContent = t(key);
      result.className = key;
    };
    updateStatus();
    version.oninput = () => {
      const parts = versionParts(version.value);
      if ((versionParts(item.installed)?.version ?? item.installed) !== (parts?.version ?? version.value)) {
        item.installedBuild = null;
        item.installedCommit = null;
        item.installedRollingFingerprint = null;
      }
      item.installed = version.value;
      if (parts?.build) item.installedBuild = parts.build;
      save();
      updateStatus();
      syncUpdateBadges();
      byId('notice').textContent = notice ? t(notice) : '';
    };
    row.append(title, result);
    if (item.sourceMissing) row.append(element('p', w('missingSource')));
    if (item.provider === 'github') details.append(channelLabel);
    if (tracksTweak(item)) {
      const tweak = element('input');
      tweak.value = item.installedTweak ?? '';
      tweak.dir = 'ltr';
      tweak.maxLength = 100;
      const tweakBuild = element('input');
      tweakBuild.value = item.installedTweakBuild ?? '';
      tweakBuild.dir = 'ltr';
      tweakBuild.maxLength = 64;
      tweak.oninput = () => {
        const parts = versionParts(tweak.value);
        if ((versionParts(item.installedTweak)?.version ?? item.installedTweak) !== (parts?.version ?? tweak.value)) {
          item.installedTweakBuild = null;
        }
        item.installedTweak = tweak.value;
        if (parts?.build) item.installedTweakBuild = parts.build;
        tweakBuild.value = item.installedTweakBuild ?? '';
        save();
        updateStatus();
        syncUpdateBadges();
      };
      tweakBuild.oninput = () => {
        item.installedTweakBuild = buildNumber(tweakBuild.value);
        save();
        updateStatus();
        syncUpdateBadges();
      };
      for (const [key, control] of [['tweakInstalled', tweak], ['tweakBuild', tweakBuild]]) {
        const label = element('label', t(key));
        label.append(control);
        edit.insertBefore(label, done);
      }
    }
    if (isInstalled(item)) {
      if (!item.installed?.trim() && !(item.repo === 'faroukbmiled/ryukgram' && item.installedTweak)) row.append(element('p', t('installedUnknown')));
      const build = element('input');
      build.value = item.installedBuild ?? '';
      build.dir = 'ltr';
      build.maxLength = 64;
      build.oninput = () => {
        item.installedBuild = buildNumber(build.value);
        save();
        updateStatus();
        syncUpdateBadges();
      };
      const buildLabel = element('label', t('build'));
      buildLabel.append(build);
      edit.insertBefore(buildLabel, done);
    } else {
      row.append(button('confirmUnknown', () => {
        item.installationConfirmed = true;
        appList = 'installed';
        save();
        render();
      }));
    }
    if (item.provider === 'github') {
      const commit = element('input');
      commit.dir = 'ltr';
      commit.maxLength = 40;
      commit.value = item.installedCommit ?? '';
      const access = element('label', t('installedCommit'));
      access.append(commit);
      edit.insertBefore(access, done);
      commit.onchange = () => {
        item.installedCommit = commitHash(commit.value);
        item.installedRollingFingerprint = null;
        save();
        updateStatus();
        syncUpdateBadges();
        if (item.channel === 'nightly') void checkItem(item);
      };
    }
    details.append(edit);
    if (item.importedVersion) {
      const imported = element('div', t('importedVersion') + ' ' + item.importedVersion);
      imported.className = 'actions';
      if (!item.installed?.trim() || item.installed.trim() === item.importedVersion) imported.append(button('useInstalled', () => {
        item.installed = item.importedVersion;
        item.installedBuild = item.importedBuild ?? null;
        item.installedCommit = item.importedCommit ?? null;
        item.installedRollingFingerprint = null;
        appList = 'installed';
        save();
        render();
      }));
      details.append(imported);
    }
    details.append(updateSourceActions(item));
    if (item.provider === 'github' && item.repo === tubeHausRepo) {
      const directDownload = element('p');
      directDownload.append(link(tubeHausDownloadLabel(), tubeHausDownload));
      details.append(directDownload);
    }
    if (canCheck(item)) {
      const unlink = element('button', w('unlinkSource'));
      unlink.onclick = () => {
        if (!window.confirm(w('unlinkConfirm'))) return;
        unlinkUpdateSource(item);
        errors.delete(item);
        discoveryState.delete(appKey(item));
        save();
        render();
      };
      details.append(unlink);
    }
    if (item.provider === 'source' && !item.sourceURL) details.append(element('small', t('sourceFile')));
    if (release) row.append(result);
    if (release) {
      const versionLabel = (parts, build) => {
        const value = build ?? parts?.build;
        return parts ? parts.version + (value ? ' (' + value + ')' : '') : t('versionUnknown');
      };
      const latest = element('p');
      if (isAppStoreURL(item.sourceURL)) {
        latest.append(t('officialStoreVersion') + ' ', element('bdi', release.tag));
      } else if (release.channel === 'nightly' && release.rolling) {
        latest.append(t('latest') + ' ', element('bdi', versionLabel(versionParts(release.rolling.version), release.rolling.build)));
        if (release.rolling.commit) latest.append(' · ', element('bdi', release.rolling.commit.slice(0, 9)));
      } else if (tracksTweak(item, release)) {
        const { base, tweak } = releaseVersions(item, release);
        latest.append(t('latestBase') + ' ', element('bdi', versionLabel(base, release.build)),
          element('br'), t('latestTweak') + ' ', element('bdi', versionLabel(tweak, release.tweakBuild)));
      } else {
        latest.append(t('latest') + ' ', element('bdi', versionParts(release.tag)
          ? versionLabel(versionParts(release.tag), release.build) : release.tag));
      }
      latest.append(' · ', link(t(isAppStoreURL(item.sourceURL) ? 'openAppStore' : item.provider === 'website' ? 'websiteOpen' : 'open'), release.url));
      if (hasUpdate(item)) {
        const asset = release.assets?.find(file => isAppIPA(file.name) && publicURL(file.url));
        const encoded = asset ? encodeURIComponent(asset.url) : '';
        const url = asset && installer === 'sidestore' ? 'sidestore://install?url=' + encoded :
          asset && installer === 'feather' ? 'feather://install/' + asset.url : asset?.url ?? release.url;
        const versions = releaseVersions(item, release);
        const next = [versions.base?.version, versions.tweak?.version].filter(Boolean).join(' / ');
        if (next) row.append(element('small', next));
        if (url) {
          const action = link(t('noticeUpdate'), url);
          if (asset) action.addEventListener('click', () => rememberInstallation(item, release));
          row.append(action);
        }
      }
      details.append(latest);
      const checked = new Date(release.checked);
      if (!Number.isNaN(checked.getTime())) {
        details.append(element('small', t('checked') + ' ' + checked.toLocaleString(language)));
      }
      if (item.feed) row.append(element('p', t(item.feed.source === 'redirect' ? 'redirect' : 'feed')));
      const assetSource = item.feed?.tag === item.latest?.tag ? item.latest : release;
      if (item.provider === 'github' && !assetSource?.assets?.some(asset => isAppIPA(asset.name) && publicURL(asset.url))) {
        details.append(element('p', t('noReleaseAssets')));
      }
      details.append(assetLinks(assetSource?.assets ?? [], item, release));
    }
    if (item.provider === 'website') {
      if (!release) row.append(link(t('websiteOpen'), item.sourceURL));
      if (!release && item.websiteChecked) {
        row.append(element('p', t('websiteUnknown')));
        if (item.websiteAsset) row.append(assetLinks([item.websiteAsset]));
      }
      if (item.websiteChecked && !item.websiteAsset && !isAppStoreURL(item.sourceURL)) row.append(element('small', t('websiteNoDownload')));
    }
    const alert = pending.has(item) ? 'checking' : errors.get(item);
    if (alert) {
      const message = element('p', t(alert));
      message.setAttribute('role', 'status');
      row.append(message);
    }
    const actions = element('div');
    actions.className = 'actions';
    if (canCheck(item)) {
      const monitoring = element('label', t('monitorApp'));
      monitoring.className = 'setting';
      const toggle = element('input');
      toggle.type = 'checkbox';
      toggle.checked = monitors(item);
      toggle.onchange = () => {
        if (toggle.checked || item.monitorUpdates === true) item.trackedExplicit = true;
        item.monitorUpdates = toggle.checked;
        save();
        if (toggle.checked) void checkItem(item); else render();
      };
      monitoring.prepend(toggle);
      actions.append(monitoring);
    }
    if (hasUpdate(item) || item.pendingInstallation || item.pendingRolling) {
      const mark = button('markInstalled', () => confirmInstallation(item,
        item.pendingInstallation?.release ?? item.pendingRolling ?? visibleRelease(item)));
      mark.classList.add('mark-installed-action');
      row.append(mark);
    }
    const check = button('check', () => checkItem(item));
    check.disabled = pending.has(item);
    if (canCheck(item)) actions.append(check);
    const remove = () => {
      items = items.filter(other => other !== item);
      errors.delete(item);
      save();
      render();
    };
    actions.append(button('remove', remove));
    if (showFolders && appFolders.length && inMyApps(item)) {
      const label = element('label', folderText('move'));
      const picker = element('select');
      picker.className = 'app-folder-picker';
      const main = element('option', folderText('main'));
      main.value = '';
      picker.append(main);
      for (const folder of appFolders) {
        const option = element('option', folder.name);
        option.value = folder.id;
        picker.append(option);
      }
      picker.value = appFolders.find(folder => folder.appKeys.includes(appKey(item)))?.id ?? '';
      picker.onchange = () => moveAppToFolder(appKey(item), picker.value);
      label.append(picker);
      actions.append(label);
    }
    details.append(actions);
    row.append(details);
    if (showFolders) addRemoveSwipe(row, remove);
    return row;
  });
  const grouped = new Set();
  const folderRows = showFolders ? appFolders.flatMap(folder => {
    const members = cards.filter(card => folder.appKeys.includes(card.dataset.appKey));
    if (searchName && !members.length) return [];
    members.forEach(card => grouped.add(card));
    const count = items.filter(item => inMyApps(item) && folder.appKeys.includes(appKey(item))).length;
    return [folderRow(folder, count, members)];
  }) : [];
  const ungrouped = cards.filter(card => !grouped.has(card));
  const needsSetup = appList === 'installed' ? cards.filter((card, index) => !grouped.has(card) && !canCheck(shown[index])) : [];
  if (needsSetup.length) {
    const group = element('li');
    const disclosure = element('details');
    disclosure.append(element('summary', message('needsSetup') + ' (' + needsSetup.length + ')'));
    const entries = element('ul');
    entries.append(...needsSetup);
    disclosure.append(entries);
    disclosure.open = openCatalogs.has('needs-update-source') || !!searchName;
    disclosure.ontoggle = () => {
      if (disclosure.open) openCatalogs.add('needs-update-source');
      else openCatalogs.delete('needs-update-source');
    };
    group.append(disclosure);
    const pendingCards = new Set(needsSetup);
    byId('list').replaceChildren(...folderRows, group, ...ungrouped.filter(card => !pendingCards.has(card)));
  } else {
    byId('list').replaceChildren(...folderRows, ...ungrouped);
  }
  if (editor && selection) {
    editor.focus({ preventScroll: true });
    editor.setSelectionRange(...selection);
  }
}

function addRemoveSwipe(row, remove) {
  const action = button('remove', remove);
  action.className = 'swipe-remove';
  action.hidden = true;
  const content = element('div');
  content.className = 'swipe-row-content';
  content.append(...row.childNodes);
  row.append(content, action);
  row.classList.add('swipe-row');
  let start;
  row.addEventListener('touchstart', event => {
    start = event.touches.length === 1 && !event.target.closest('button, input, select, a, summary, label')
      ? event.touches[0] : null;
  }, { passive: true });
  row.addEventListener('touchcancel', () => { start = null; });
  row.addEventListener('touchend', event => {
    if (!start) return;
    const end = event.changedTouches[0];
    const dx = end.clientX - start.clientX;
    const dy = end.clientY - start.clientY;
    start = null;
    if (Math.abs(dx) < 48 || Math.abs(dx) <= 1.5 * Math.abs(dy)) return;
    for (const revealed of byId('list').querySelectorAll('.swipe-remove')) revealed.hidden = true;
    if (dx < 0) action.hidden = false;
  }, { passive: true });
}

async function checkItem(item, alert = true, refresh = false, catalogRequests = new Map()) {
  if (pending.has(item) || !items.includes(item) || !canCheck(item)) return;
  pending.add(item);
  const source = [item.provider, item.repo, item.sourceURL, item.channel];
  const isCurrent = () => items.includes(item) && item.provider === source[0] && item.repo === source[1] &&
    item.sourceURL === source[2] && item.channel === source[3];
  item.retry = false;
  errors.delete(item);
  render();
  try {
    let result;
    if (item.provider === 'website') {
      let site;
      try { site = await websiteClient.check(item.sourceURL, item.websiteDirect, refresh); }
      catch { throw new Error(isAppStoreURL(item.sourceURL) ? 'appStoreUnavailable' : 'websiteUnavailable'); }
      if (isCurrent()) {
        if (item.bundleId && site.bundleId && item.bundleId.toLowerCase() !== site.bundleId.toLowerCase()) {
          throw new Error('websiteIdentityChanged');
        }
        item.name = site.name ?? item.name;
        item.iconURL = site.iconURL ?? item.iconURL;
        item.bundleId = site.bundleId ?? item.bundleId;
        item.websiteAsset = site.asset ?? null;
        item.websiteChecked = site.checked;
        if (site.version) item.latest = {
          tag: site.version, build: site.build, url: item.sourceURL, checked: site.checked,
          assets: site.asset ? [site.asset] : []
        };
      }
      result = {};
      if (!site.version) errors.set(item, 'websiteUnknown');
      else if (['current', 'ahead', 'update'].includes(installationStatus(item, item.latest))) {
        lastSuccess = Math.max(lastSuccess, Date.parse(site.checked) || 0);
      }
    } else if (item.provider === 'source') {
      if (!catalogRequests.has(item.sourceURL)) catalogRequests.set(item.sourceURL, sourceClient.read(item.sourceURL, refresh));
      const imported = (await catalogRequests.get(item.sourceURL)).find(entry =>
        sourceVariant(entry.bundleId, entry.name) === sourceVariant(item.bundleId, item.sourceEntryName ?? item.name));
      if (!imported?.latest) throw new Error('missing');
      if (isCurrent()) {
        item.name = imported.name;
        item.iconURL ??= imported.iconURL;
      }
      result = { release: imported.latest };
      const release = imported.latest;
      if (item.sourceURL === 'https://dl.strem.io/apple/altstore/source.json' &&
          imported.bundleId === 'com.stremio.pal' && release.manifestURL && !release.assets?.length &&
          /^\d+(\.\d+)+$/.test(release.tag) && /^\d+$/.test(release.build ?? '')) {
        const url = `https://dl.strem.io/apple/${release.tag}b${release.build}/ios/stremio_iOS.ipa`;
        const site = await websiteClient.check(url, true).catch(() => null);
        if (site?.asset && site.bundleId === imported.bundleId && site.version === release.tag && site.build === release.build) {
          result.release = { ...release, assets: [site.asset] };
        }
      }
    } else {
      result = await client.check(item.repo, item.latest, item.feed, item.channel, refresh);
      if (isITorrentRepository(item.repo) && result.release && result.release.channel !== 'nightly') {
        const catalogURL = 'https://xitrix.github.io/iTorrent/AltStore.json';
        if (!catalogRequests.has(catalogURL)) catalogRequests.set(catalogURL, fetch(catalogURL, {
          credentials: 'omit', signal: AbortSignal.timeout(8000)
        }).then(response => {
          if (!response.ok) throw new Error('websiteUnavailable');
          return response.json();
        }));
        const verified = verifyITorrentRelease(item, result.release, await catalogRequests.get(catalogURL));
        if (!verified) throw new Error('iTorrentUnverified');
        result.release = verified;
      }
      if (result.release?.rolling) {
        if (isCombinedLiveContainer(item)) {
          result.release = await verifyCombinedNightly(result.release, url => websiteClient.readPackage(url), item.combinedPackage);
        }
        result.release = await client.verifyRolling(item.repo, result.release, item.installedCommit);
      }
    }
    if (isCurrent()) {
      if (result.release) {
        item.latest = result.release;
        item.feed = null;
      }
      if (result.feed) item.feed = result.feed;
      const found = result.release ?? result.feed;
      if (found && !result.warning && ['current', 'ahead', 'update'].includes(installationStatus(item, found))) {
        lastSuccess = Math.max(lastSuccess, Date.parse(found.checked) || 0);
      }
      if (!item.name && found && item.provider === 'github' && githubURL(found.url)) {
        item.name = new URL(found.url).pathname.split('/')[2]?.replace(/[-_]+/g, ' ');
      }
      if (result.warning) {
        errors.set(item, result.warning.message);
        item.retry = result.warning.message === 'limited';
      }
    }
  } catch (error) {
    if (isCurrent()) {
      const fallback = item.provider === 'github' ? 'failed' : item.provider === 'website' ? (isAppStoreURL(item.sourceURL) ? 'appStoreUnavailable' : 'websiteUnavailable') : 'missing';
      errors.set(item, t(error.message) ? error.message : fallback);
      item.retry = error.message === 'limited';
    }
  } finally {
    if (!client.hasToken) anonymousReset = client.blockedUntil;
    save();
    pending.delete(item);
    render();
    if (alert && isCurrent()) void notifyUpdates([item]);
  }
}

function changeReleaseChannel(item, value) {
  if (pending.has(item) || item.channel === value) return;
  item.channel = value;
  item.latest = item.feed = null;
  item.retry = false;
  save();
  void checkItem(item, true, true);
}

function renderCheckResults() {
  const checked = batchStatus?.checked.filter(item => items.includes(item) && canCheck(item)) ?? [];
  const outcomes = new Map(checked.map(item => {
    const release = visibleRelease(item);
    const status = release && installationStatus(item, release);
    return [item, { status, reason: errors.get(item) ?? (!isInstalled(item) ? 'versionUnknown' :
      ['current', 'ahead', 'update'].includes(status) ? null : status || 'missing') }];
  }));
  const failures = checked.filter(item => outcomes.get(item).reason);
  const counts = byId('check-counts');
  counts.hidden = checkingAll || !checked.length;
  byId('checks-success').textContent = message('checkSuccessCount', { count: checked.length - failures.length });
  byId('checks-current').textContent = t('current') + ' · ' +
    checked.filter(item => !outcomes.get(item).reason && outcomes.get(item).status === 'current').length;
  const updates = byId('checks-updates');
  updates.textContent = message('checkAvailableCount', {
    count: checked.filter(item => !outcomes.get(item).reason && outcomes.get(item).status === 'update').length
  });
  updates.onclick = () => { page = 'updates'; appList = 'updates'; render(); };
  byId('check-errors').hidden = checkingAll || !failures.length;
  byId('check-errors-title').textContent = message('checkFailedCount', { count: failures.length });
  byId('check-errors-list').replaceChildren(...failures.map(item => {
    const row = element('li');
    const source = item.sourceURL || (item.provider === 'github' ? 'https://github.com/' + item.repo : '');
    const reason = outcomes.get(item).reason;
    row.append(appHeader(item), element('p', t(reason) ?? t('unknown')));
    if (source) row.append(element('p', source));
    const label = element('label', t('channel') + ' ');
    if (item.provider === 'github') {
      const select = element('select');
      for (const channel of channels) {
        const option = element('option', t(channel));
        option.value = channel;
        select.append(option);
      }
      select.value = item.channel;
      select.disabled = pending.has(item);
      select.onchange = () => changeReleaseChannel(item, select.value);
      label.append(select);
    } else label.append(message('sourceChannel'));
    const retry = element('button', message('retryCheck'));
    retry.disabled = pending.has(item);
    retry.onclick = () => checkItem(item, true, true);
    const edit = element('button');
    edit.onclick = () => openManualSource(item, true);
    edit.textContent = message('editSource');
    row.append(label, retry, edit);
    if (['versionUnknown', 'unknown', 'buildUnverified', 'nightlyUnverified'].includes(reason)) {
      const editVersion = element('button', t('edit'));
      editVersion.onclick = () => {
        page = 'home';
        appList = 'installed';
        searchName = '';
        render();
        const input = [...byId('list').querySelectorAll('[data-installed-repo]')]
          .find(field => field.dataset.installedRepo === appKey(item));
        if (input) {
          for (let parent = input.parentElement; parent; parent = parent.parentElement) {
            if (parent.tagName === 'DETAILS') parent.open = true;
          }
          input.focus();
        }
      };
      row.append(editVersion);
    }
    return row;
  }));
}

async function checkBatch(batch, refresh = false) {
  if (checkingAll) return;
  const catalogRequests = new Map();
  batchStatus = { total: batch.length, completed: 0, checked: [] };
  byId('check-errors').open = false;
  checkingAll = batch.length > 0;
  render();
  try {
    for (const item of batch) {
      if (pending.has(item)) {
        while (pending.has(item)) await new Promise(resolve => setTimeout(resolve, 75));
      } else {
        await checkItem(item, false, refresh, catalogRequests);
      }
      if (items.includes(item) && canCheck(item)) batchStatus.checked.push(item);
      batchStatus.completed++;
      render();
    }
    await notifyUpdates(batch);
  } finally {
    checkingAll = false;
    render();
  }
}

async function notifyUpdates(candidates = items) {
  if (!supportsNotifications() || Notification.permission !== 'granted') return;
  const registration = await navigator.serviceWorker.getRegistration();
  if (!registration?.showNotification) return;
  const releaseKey = item => {
    const release = visibleRelease(item);
    const { base, tweak } = releaseVersions(item, release);
    if (release.rolling) return [release.tag, release.rolling.commit ?? release.rolling.fingerprint,
      release.rolling.version, release.rolling.build].filter(Boolean).join('\n');
    return [release.tag, release.build ?? base?.build, release.tweakVersion, release.tweakBuild ?? tweak?.build]
      .filter(Boolean).join('\n');
  };
  for (const item of candidates) {
    if (!items.includes(item) || errors.has(item) || !monitors(item) || !hasUpdate(item)) continue;
    const key = appKey(item);
    const version = releaseKey(item);
    if (sendingNotifications.has(key) || item.lastNotified === version ||
        item.notifiedReleases?.includes(version)) continue;
    sendingNotifications.add(key);
    try {
      const release = visibleRelease(item);
      const { base, tweak } = releaseVersions(item, release);
      const installed = [item.installed, item.installedTweak].filter(Boolean).join(' / ') || t('versionUnknown');
      const label = (parts, build) => parts ? parts.version + ((build ?? parts.build) ? ' (' + (build ?? parts.build) + ')' : '') : '';
      const latest = [label(base, release.build), label(tweak, release.tweakBuild)].filter(Boolean).join(' / ');
      const icon = /^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(item.icon ?? '') ? item.icon :
        publicURL(item.iconURL) ?? new URL('./icon-192.png', location.href).href;
      const submit = async () => {
        if (!items.includes(item) || errors.has(item) || !hasUpdate(item) || releaseKey(item) !== version) return;
        const persisted = JSON.parse(localStorage.getItem('ipa-watch-v1') ?? '[]').find(app => appKey(app) === key);
        if (persisted?.lastNotified === version || persisted?.notifiedReleases?.includes(version)) return;
        await registration.showNotification(appName(item), {
        body: t('noticeInstalled') + ' ' + installed + ' · ' + t('noticeUpdate') + ' ' + latest,
        tag: 'ipa-watch-update:' + key, icon, data: { appKey: key, version }
      });
        item.lastNotified = version;
        item.notifiedReleases = [...(item.notifiedReleases ?? []), version];
        save();
      };
      if (navigator.locks) await navigator.locks.request('ipa-watch-notification:' + key, submit);
      else await submit();
    } catch {} finally {
      sendingNotifications.delete(key);
    }
  }
}

async function periodicCheck(resuming = false) {
  if (!automatic || document.hidden || checkingAll || pending.size ||
      Date.now() - lastAutomatic < (resuming ? 5 : 30) * 60_000 || !items.some(monitors)) return;
  lastAutomatic = Date.now();
  save();
  await checkBatch(items.filter(monitors));
}

byId('source-filter').onchange = event => { originFilter = event.target.value; render(); };
byId('all-tab').onclick = () => { appList = 'installed'; render(); };
byId('available-tab').onclick = () => { appList = 'available'; render(); };
byId('updates-tab').onclick = () => { appList = 'updates'; render(); };
byId('automatic').onchange = () => { automatic = byId('automatic').checked; save(); void periodicCheck(); };
byId('notifications').onclick = async () => {
  await Notification.requestPermission();
  lastBadge = undefined;
  render();
  void notifyUpdates();
};
byId('test-notification').onclick = async () => {
  try {
    if (Notification.permission === 'default') await Notification.requestPermission();
    if (Notification.permission !== 'granted') throw new Error('permission');
    const registration = await navigator.serviceWorker.ready;
    await registration.showNotification('IPA Watch', {
      body: t('testBody'), tag: 'ipa-watch-test', icon: './icon-192.png'
    });
    testNotificationStatus = 'testSubmitted';
  } catch { testNotificationStatus = 'testFailed'; }
  lastBadge = undefined;
  render();
};
function showPage(target) {
  page = target;
  searchName = '';
  if (target === 'home') { appList = 'installed'; expandedFolders.clear(); }
  if (target === 'updates') appList = 'updates';
  render();
  window.scrollTo(0, 0);
}
for (const [id, target] of [['bottom-apps', 'home'], ['bottom-updates-link', 'updates'],
  ['bottom-add', 'add'], ['bottom-settings', 'settings'], ['dashboard-updates', 'updates']]) {
  byId(id).onclick = event => { event.preventDefault(); showPage(target); };
}
byId('app-search').oninput = event => { searchName = event.target.value; render(); };
byId('signer').onchange = event => { installer = event.target.value; localStorage.setItem('ipa-watch-signer', installer); };
byId('palette').onchange = event => { theme = normalizeTheme(event.target.value); localStorage.setItem('ipa-watch-palette', theme); render(); syncLighthouse(); };
byId('preview-cancel').onclick = () => { preview = null; render(); };
byId('preview-all').onclick = () => {
  const entries = preview ?? [];
  preview = null;
  finishImport(mergeSource(entries));
};
byId('preview-import').onclick = () => {
  const selected = [...byId('preview-apps').querySelectorAll('input:checked')].map(input => preview[Number(input.value)]);
  if (selected.length) { preview = null; finishImport(mergeSource(selected)); }
};
byId('reset-my-apps').onclick = () => {
  if (checkingAll || pending.size || importing || !items.some(inMyApps) || !window.confirm(w('resetMyAppsConfirm'))) return;
  items = items.flatMap(item => {
    if (!inMyApps(item)) return [item];
    errors.delete(item);
    discoveryState.delete(appKey(item));
    if (!catalogGroup(item)) return [];
    const { key, name, bundleId, developerName, developerURL, icon, iconURL, sourceURL, catalogID, catalogLabel,
      sourceEntryName, latest, versionLayout } = item;
    return [{ key, name, bundleId, developerName, developerURL, icon, iconURL, sourceURL, catalogID, catalogLabel,
      sourceEntryName, latest, versionLayout, provider: 'source', repo: '', installed: '', channel: 'stable' }];
  });
  batchStatus = null;
  appList = 'installed';
  save();
  render();
};
byId('backup-export').onclick = () => {
  const url = URL.createObjectURL(new Blob([JSON.stringify(items)], { type: 'application/json' }));
  const download = link('', url);
  download.download = 'IPA-Watch-Backup.json';
  download.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};
byId('backup-file').onchange = async event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  try {
    if (file.size > 32_000_000) throw new Error();
    const incoming = JSON.parse(await file.text());
    if (!Array.isArray(incoming) || incoming.length > 5000 || incoming.some(item => !item ||
        typeof appKey(item) !== 'string' || typeof item.installed !== 'string' ||
        (item.sourceURL && !publicURL(item.sourceURL)) ||
        (item.repo && repository(item.repo) !== item.repo) ||
        (item.latest && (!publicURL(item.latest.url) || !Array.isArray(item.latest.assets))) ||
        (item.feed && (!publicURL(item.feed.url) || !Array.isArray(item.feed.assets))))) throw new Error();
    const keys = new Set(items.map(appKey));
    for (const item of incoming) {
      if (keys.has(appKey(item))) continue;
      keys.add(appKey(item));
      normalizeInstalled(item);
      items.push(item);
    }
    save();
    backupStatus = 'restored';
  } catch { backupStatus = 'invalidBackup'; }
  render();
};
byId('share-file').onchange = () => { shareFile = byId('share-file').files[0]; render(); };
byId('about-share').onclick = async event => {
  if (!navigator.share) return;
  event.preventDefault();
  const url = byId('about-share').href;
  try { await navigator.share({ title: 'IPA Watch', url }); }
  catch (error) { if (error.name !== 'AbortError') window.location.assign(url); }
};

byId('share-file-action').onclick = async () => {
  const data = { files: [shareFile] };
  if (!navigator.canShare?.(data)) { notice = 'shareUnavailable'; importResult = null; render(); return; }
  try { await navigator.share(data); }
  catch (error) { if (error.name !== 'AbortError') { notice = 'shareUnavailable'; importResult = null; render(); } }
};

function updateSourceActions(item) {
  const actions = element('div');
  actions.className = 'source-actions';
  actions.append(element('strong', w('sourceHeading')));
  if (canCheck(item)) {
    actions.append(element('span', item.provider === 'github' ? origin('github') : item.sourceURL));
    const edit = element('button', message('editSource'));
    edit.onclick = () => openManualSource(item, true);
    actions.append(edit);
  }
  const manual = element('button', w('manualEntry'));
  manual.onclick = () => openManualSource(item);
  actions.append(discoveryButton(item), manual);
  return actions;
}

function discoveryButton(item) {
  const control = element('button', w('findSource'));
  control.onclick = () => {
    discoveryApp = item;
    renderDiscovery();
    const dialog = byId('discovery-dialog');
    if (!dialog.open) dialog.showModal();
    if (!discoveryState.has(appKey(item))) void discover(item);
  };
  return control;
}

function renderDiscovery() {
  if (!discoveryApp) return;
  const state = discoveryState.get(appKey(discoveryApp));
  byId('discovery-title').textContent = w(canCheck(discoveryApp) ? 'changeSource' : 'findSource') + ' · ' + appName(discoveryApp);
  byId('discovery-close').textContent = w('cancel');
  byId('discovery-manual').textContent = w('manualEntry');
  byId('discovery-status').textContent = state?.conflict ? w('sourceConflict') : state?.loading ? w('findingSource') :
    state && !state.results.length ? w('noReliableSource') : '';
  byId('discovery-results').replaceChildren(...(state?.results ?? []).map(candidate => {
    const row = element('li');
    row.append(appHeader({ name: candidate.name, iconURL: candidate.iconURL, icon: discoveryApp.icon }));
    if (candidate.developer) row.append(element('p', candidate.developer));
    row.append(element('p', candidate.release?.tag ?? w('unknownVersion')));
    row.append(link(candidate.url, candidate.url));
    row.append(element('p', w(candidate.reliable ? 'catalogMatch' : 'reviewSource')));
    const use = element('button', w('useSource'));
    use.onclick = () => {
      const item = discoveryApp;
      if (!items.includes(item) || !window.confirm(w('confirmSource'))) return;
      if (!replaceUpdateSource(items, item, candidate)) {
        const state = discoveryState.get(appKey(item));
        if (state) state.conflict = true;
        renderDiscovery();
        return;
      }
      errors.delete(item);
      byId('discovery-dialog').close();
      page = 'home';
      appList = 'installed';
      save();
      render();
    };
    row.append(use);
    return row;
  }));
}

function discover(item, autoLink = false) {
  const key = appKey(item);
  if (discoveryState.get(key)?.loading) return;
  discoveryState.set(key, { loading: true, results: [] });
  renderDiscovery();
  discoveryQueue = discoveryQueue.catch(() => {}).then(async () => {
    let results = [];
    try { results = await discovery.find(item, items); } catch {}
    discoveryState.set(key, { loading: false, results });
    if (autoLink && items.includes(item) && !canCheck(item) && !item.sourceMissing && item.monitorUpdates !== false) {
      const source = verifiedAutomaticSource(item, results);
      const sourceAlreadyTracked = source && items.some(other => other !== item && inMyApps(other) &&
        (source.repo ? other.repo === source.repo : other.sourceURL === source.url &&
          sourceVariant(other.bundleId, other.name) === sourceVariant(item.bundleId, item.name)));
      if (source && !sourceAlreadyTracked && replaceUpdateSource(items, item, source)) {
        save();
        render();
        await checkItem(item, true, true);
      }
    }
    if (discoveryApp === item) renderDiscovery();
  });
}

byId('discovery-close').onclick = () => byId('discovery-dialog').close();
byId('discovery-manual').onclick = () => {
  if (!discoveryApp) return;
  const item = discoveryApp;
  byId('discovery-dialog').close();
  openManualSource(item);
};

function openManualSource(item, prefill = false) {
  manualSourceDraft = { item, request: 0, results: null, channel: item.channel ?? 'stable' };
  byId('manual-source-url').value = prefill ? item.sourceURL || item.repo || '' : '';
  renderManualSource();
  byId('manual-source-dialog').showModal();
}

function renderManualSource() {
  const draft = manualSourceDraft;
  if (!draft) return;
  byId('manual-source-title').textContent = w('manualEntry') + ' · ' + appName(draft.item);
  byId('manual-source-label').textContent = w('manualSource');
  byId('manual-source-channel-label').textContent = w('githubReleaseChannel');
  const channel = byId('manual-source-channel');
  channel.replaceChildren(...channels.map(value => {
    const option = element('option', t(value));
    option.value = value;
    return option;
  }));
  channel.value = draft.channel;
  byId('manual-source-validate').textContent = w('validateSource');
  byId('manual-source-validate').disabled = draft.loading || !byId('manual-source-url').value.trim();
  byId('manual-source-save').textContent = w('saveSource');
  byId('manual-source-save').disabled = draft.loading || !draft.selected;
  byId('manual-source-cancel').textContent = w('cancel');
  byId('manual-source-status').textContent = draft.conflict ? w('sourceConflict') : draft.loading ? w('validatingSource') :
    (localized('combinedErrors', combinedErrors, draft.error) ?? (draft.results?.length === 0 ? w('manualSourceFailed') : ''));
  byId('manual-source-results').replaceChildren(...(draft.results ?? []).map(candidate => {
    const row = element('li');
    const radio = element('input');
    radio.type = 'radio';
    radio.name = 'validated-source';
    radio.checked = draft.selected === candidate;
    radio.onchange = () => { draft.selected = candidate; byId('manual-source-save').disabled = false; };
    const label = element('label');
    label.append(radio, candidate.name + ' · ' + (candidate.release?.rolling?.version ?? candidate.release?.tag ?? w('unknownVersion')));
    row.append(label, element('p', candidate.url));
    if (!candidate.reliable) row.append(element('p', w('reviewSource')));
    return row;
  }));
}

function resetManualSourceValidation() {
  const draft = manualSourceDraft;
  if (!draft) return;
  draft.request++;
  Object.assign(draft, { loading: false, results: null, selected: null, conflict: false, error: null });
  renderManualSource();
}
byId('manual-source-url').oninput = resetManualSourceValidation;
byId('manual-source-channel').onchange = event => {
  if (!manualSourceDraft) return;
  manualSourceDraft.channel = event.target.value;
  resetManualSourceValidation();
};
byId('manual-source-form').onsubmit = async event => {
  event.preventDefault();
  const draft = manualSourceDraft;
  const input = byId('manual-source-url').value.trim();
  if (!draft || !input || draft.loading) return;
  const request = ++draft.request;
  Object.assign(draft, { loading: true, results: null, selected: null, conflict: false, error: null });
  renderManualSource();
  let results = [];
  let error;
  try { results = await discovery.find({ ...draft.item, channel: draft.channel }, items, input); } catch (failure) { error = failure.message; }
  if (draft !== manualSourceDraft || request !== draft.request) return;
  Object.assign(draft, { loading: false, results, error, selected: results.length === 1 ? results[0] : null });
  renderManualSource();
};
byId('manual-source-save').onclick = () => {
  const draft = manualSourceDraft;
  if (!draft?.selected || draft.loading) return;
  if (!replaceUpdateSource(items, draft.item, draft.selected)) {
    draft.conflict = true;
    renderManualSource();
    return;
  }
  if (draft.selected.kind === 'github') draft.item.channel = draft.selected.release?.channel ?? draft.channel;
  errors.delete(draft.item);
  byId('manual-source-dialog').close();
  page = 'home';
  appList = 'installed';
  save();
  render();
};
byId('manual-source-cancel').onclick = () => {
  manualSourceDraft = null;
  byId('manual-source-dialog').close();
};
byId('manual-source-dialog').onclose = event => {
  if (!event.currentTarget.open) manualSourceDraft = null;
};

function renderCatalogs(matching) {
  const container = byId('catalogs');
  container.hidden = appList !== 'available';
  if (container.hidden) return;
  const groups = new Map();
  for (const item of matching) {
    const key = catalogGroup(item) ?? (item.provider === 'ipa' && !inMyApps(item) ? 'local-ipa' : null);
    if (!key) continue;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(item);
  }
  container.replaceChildren();
  if (!groups.size) container.append(element('p', w('noSources')));
  if (catalogNotice) container.append(element('p', w(catalogNotice)));
  for (const [key, group] of groups) {
    const section = element('details');
    section.open = openCatalogs.has(key) || !!searchName;
    section.ontoggle = () => {
      if (section.open) openCatalogs.add(key); else openCatalogs.delete(key);
    };
    const title = group[0].catalogLabel ?? (group[0].sourceURL ? new URL(group[0].sourceURL).host : w('local'));
    const heading = element('summary', (key === 'local-ipa' ? w('local') : title) + ' (' + group.length + ')');
    if (key === 'local-ipa') heading.className = 'local-import-heading';
    section.append(heading);
    const cards = element('ul');
    for (const app of group) {
      const entry = element('li');
      entry.append(appHeader(app));
      if (app.latest?.tag) entry.append(element('small', app.latest.tag));
      const control = element('button', w(inMyApps(app) ? 'trackedApp' : 'trackApp'));
      control.disabled = inMyApps(app);
      control.onclick = () => {
        if (!canTrack(app, items)) {
          catalogNotice = 'alreadyTracked';
          render();
          return;
        }
        catalogNotice = '';
        app.trackedExplicit = app.monitorUpdates = true;
        save();
        render();
        if (canCheck(app)) void checkItem(app);
      };
      entry.append(control);
      if (app.provider === 'ipa' || app.sourceMissing) entry.append(updateSourceActions(app));
      cards.append(entry);
    }
    section.append(cards);
    if (key !== 'local-ipa') {
      const remove = element('button', w('removeCatalog'));
      remove.onclick = () => {
        if (!window.confirm(w('keepTracked'))) return;
        if (savedSources.some(source => source.id === key)) {
          removeSavedSource(key);
          return;
        }
        items = removeCatalog(items, key);
        openCatalogs.delete(key);
        save();
        render();
      };
      section.append(remove);
    }
    container.append(section);
  }
  for (const source of savedSources) {
    if (groups.has(source.id)) continue;
    const section = element('details');
    section.open = openCatalogs.has(source.id) || !!searchName;
    section.ontoggle = () => {
      if (section.open) openCatalogs.add(source.id); else openCatalogs.delete(source.id);
    };
    const heading = element('summary', source.name + ' (' + source.count + ')');
    section.append(heading, element('p', w('sourceOnly')));
    const remove = element('button', w('removeCatalog'));
    remove.onclick = () => {
      if (!window.confirm(w('keepTracked'))) return;
      removeSavedSource(source.id);
    };
    section.append(remove);
    container.append(section);
  }
}

function mergeSource(entries) {
  for (const incoming of entries) {
    const identity = sourceVariant(incoming.bundleId, incoming.name);
    const existing = items.find(item => sourceVariant(item.bundleId, item.name) === identity &&
      item.provider === 'source' && !item.sourceMissing && catalogGroup(item) === catalogGroup(incoming));
    if (!existing) {
      while (items.some(item => item.key === incoming.key)) incoming.key += ':catalog';
      items.push(incoming);
      continue;
    }
    existing.name = incoming.name;
    existing.iconURL = incoming.iconURL ?? existing.iconURL;
    existing.provider = 'source';
    existing.sourceURL = incoming.sourceURL;
    existing.catalogID = incoming.catalogID;
    existing.catalogLabel = incoming.catalogLabel;
    delete existing.sourceMissing;
    if (incoming.latest) existing.latest = incoming.latest;
  }
  return entries.length;
}

function saveCatalogRecord(summary, entries) {
  const id = summary.url ?? ('file:' + summary.filename.toLowerCase());
  const record = {
    id, url: summary.url ?? null, filename: summary.filename ?? null, name: summary.name,
    count: summary.count, addedAt: Date.now()
  };
  const index = savedSources.findIndex(source => source.id === id);
  if (index >= 0) savedSources[index] = record; else savedSources.push(record);
  mergeSource(entries);
  openCatalogs.add(id);
  return id;
}

function saveCatalogSource(summary, entries) {
  saveCatalogRecord(summary, entries);
  catalogNotice = '';
  sourceDraft = null;
  sourceError = '';
  addingSource = false;
  sourceLoading = false;
  notice = 'sourceSaved';
  page = 'home';
  appList = 'available';
  searchName = '';
  save();
  render();
  byId('add-source-dialog').close();
}

// Paste-many sources is a separate workflow: each catalog is validated and
// saved on its own, duplicates are skipped, failures are reported per URL, and
// none of the imported apps are tracked automatically.
async function importBulkSources(text) {
  const urls = bulkSourceURLs(text);
  const invalid = [...new Set(text.split(/\r?\n/).map(line => line.trim()).filter(line => line && !publicURL(line)))];
  if (!urls.length && !invalid.length) { sourceBulkReport = []; notice = 'sourceInvalid'; render(); return; }
  if (importing) return;
  importing = true;
  sourceBulkReport = invalid.map(url => ({ url, ok: false, error: "sourceInvalid" }));
  render();
  for (const url of urls) {
    if (savedSources.some(source => source.id === url)) {
      sourceBulkReport.push({ url, ok: true });
      continue;
    }
    try {
      const { summary, entries } = await readCatalog(url);
      if (!entries.length) throw new CatalogError('format');
      saveCatalogRecord(summary, entries);
      sourceBulkReport.push({ url, ok: true });
    } catch (error) {
      const kind = error instanceof CatalogError ? error.kind : 'connection';
      sourceBulkReport.push({
        url, ok: false,
        error: kind === 'size' ? 'sourceTooLarge' : kind === 'format' ? 'sourceFormat' : 'sourceConnection'
      });
    }
  }
  importing = false;
  page = 'home';
  appList = 'available';
  originFilter = 'all';
  notice = '';
  save();
  render();
}

function removeSavedSource(id) {
  savedSources = savedSources.filter(source => source.id !== id);
  items = removeCatalog(items, id);
  openCatalogs.delete(id);
  save();
  render();
}

function openAddSource() {
  addingSource = true;
  sourceDraft = null;
  sourceError = '';
  render();
  byId('add-source-dialog').showModal();
  byId('add-source-url').focus();
}

function closeAddSource() {
  addingSource = false;
  sourceLoading = false;
  sourceDraft = null;
  sourceError = '';
  if (byId('add-source-dialog').open) byId('add-source-dialog').close();
  render();
}

async function previewSource(load) {
  sourceError = '';
  sourceDraft = null;
  sourceLoading = true;
  render();
  try {
    sourceDraft = await load();
  } catch (error) {
    const kind = error instanceof CatalogError ? error.kind : 'connection';
    sourceError = kind === 'size' ? 'sourceTooLarge' : kind === 'format' ? 'sourceFormat' : 'sourceConnection';
  }
  sourceLoading = false;
  render();
}

function finishImport(total, failed = 0, list = 'available') {
  importResult = { total, failed };
  notice = '';
  originFilter = 'all';
  appList = list;
  page = 'home';
  importing = false;
  save();
  render();
}

byId('bulk-form').onsubmit = event => {
  event.preventDefault();
  const repos = bulkRepositories(byId('bulk').value).filter(repo => !items.some(item => item.repo === repo));
  if (!repos.length || repos.length > 100) { importResult = null; notice = 'duplicateImport'; render(); return; }
  document.activeElement?.blur();
  const added = repos.map(repo => ({ repo, provider: 'github', installed: '', channel: 'stable', latest: null }));
  added.forEach(normalizeInstalled);
  items.push(...added);
  event.target.reset();
  finishImport(added.length);
  void checkBatch(added);
};

async function importSource(load, quiet = false) {
  importing = true;
  importResult = null;
  render();
  try {
    const entries = await load();
    if (!entries.length) throw new Error('sourceInvalid');
    preview = entries;
    importing = false;
    page = 'add';
    const choices = byId('preview-apps');
    choices.replaceChildren(...entries.map((item, index) => {
      const label = element('label', appName(item));
      const input = element('input');
      input.type = 'checkbox';
      input.value = index;
      label.className = 'setting';
      label.prepend(input);
      return label;
    }));
    render();
    return true;
  }
  catch (error) {
    if (!quiet) notice = ['sourceInvalid', 'sourceTooLarge', 'sourceFormat', 'sourceUnavailable'].includes(error.message)
      ? error.message : 'sourceUnavailable';
    importing = false;
    render();
  }
}

byId('source-form').onsubmit = event => {
  event.preventDefault();
  const url = publicURL(byId('source-url').value.trim());
  if (!url) { importResult = null; notice = 'sourceInvalid'; render(); return; }
  document.activeElement?.blur();
  void importSource(() => sourceClient.read(url));
};
byId('bulk-source-form').onsubmit = event => {
  event.preventDefault();
  const input = byId('bulk-source-urls');
  const text = input.value;
  document.activeElement?.blur();
  if (bulkSourceURLs(text).length) input.value = '';
  void importBulkSources(text);
};
function addWebsite(input, installed, direct) {
  importResult = null;
  const url = publicURL(input.trim());
  if (!url) { notice = 'websiteInvalid'; render(); return false; }
  const canonical = new URL(url);
  canonical.hash = '';
  const key = 'website:' + canonical.href;
  if (items.some(item => appKey(item) === key)) { notice = 'duplicate'; render(); return false; }
  const item = {
    key, provider: 'website', name: canonical.hostname, sourceURL: canonical.href,
    websiteDirect: direct, installed, channel: 'stable'
  };
  document.activeElement?.blur();
  items.push(item);
  originFilter = 'all';
  page = 'home';
  appList = 'installed';
  notice = '';
  save();
  void checkItem(item);
  return true;
}
byId('website-form').onsubmit = event => {
  event.preventDefault();
  if (addWebsite(byId('website-url').value, byId('website-version').value.trim(), byId('website-direct').checked)) {
    event.target.reset();
  }
};
byId('add-github').onclick = () => { websiteMode = false; render(); };
byId('add-website').onclick = () => { websiteMode = true; render(); };
byId('scan-installed').onclick = () => byId('inventory-file').click();

function openInventoryPreview() {
  byId('inventory-title').textContent = t('inventoryFile');
  byId('inventory-confirm').textContent = t('trackInventory');
  byId('inventory-confirm').disabled = true;
  byId('inventory-cancel').textContent = w('cancel');
  byId('inventory-results').replaceChildren(...inventoryDraft.map((entry, index) => {
    const row = element('li');
    const label = element('label');
    const select = element('input');
    select.type = 'checkbox';
    select.value = String(index);
    select.onchange = () => {
      byId('inventory-confirm').disabled = !byId('inventory-results').querySelector('input:checked');
    };
    const version = entry.installedVersion ? entry.installedVersion + (entry.installedBuildVersion ? ' (' + entry.installedBuildVersion + ')' : '') :
      t('installedUnknown');
    const known = installationMatch(items, entry.bundleId, typeof entry.name === 'string' ? entry.name : null);
    const icon = appHeader(known ?? { name: entry.name || entry.bundleId }).firstElementChild;
    const details = element('span');
    details.append(element('strong', entry.name || entry.bundleId), element('small', entry.bundleId + ' · ' + version));
    label.className = 'inventory-app-row';
    label.append(icon, details, select);
    row.append(label);
    return row;
  }));
  byId('inventory-dialog').showModal();
}
byId('inventory-cancel').onclick = () => byId('inventory-dialog').close();
byId('inventory-confirm').onclick = () => {
  const selected = [...byId('inventory-results').querySelectorAll('input:checked')]
    .map(input => inventoryDraft[Number(input.value)]);
  if (!selected.length) return;
  const count = mergeInventory(items, { installedApps: selected });
  byId('inventory-dialog').close();
  finishImport(count, 0, 'installed');
  const checked = new Set();
  for (const entry of selected) {
    const app = installationMatch(items, entry.bundleId, typeof entry.name === 'string' ? entry.name : null);
    if (!app || app.monitorUpdates === false) continue;
    if (canCheck(app)) checked.add(app);
    else if (!app.sourceMissing) discover(app, true);
  }
  if (checked.size) void checkBatch([...checked], true);
};

byId('inventory-file').onchange = async event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file || importing) return;
  importing = true;
  importResult = null;
  render();
  try {
    if (file.size > 8 * 1024 * 1024) throw new Error('inventoryInvalid');
    inventoryDraft = readInventory(JSON.parse(await file.text()));
    importing = false;
    render();
    openInventoryPreview();
  } catch {
    notice = 'inventoryInvalid';
    importing = false;
    render();
  }
};

byId('source-file').onchange = () => {
  const file = byId('source-file').files[0];
  byId('source-file').value = '';
  if (!file) return;
  void importSource(async () => {
    if (file.size > 8 * 1024 * 1024) throw new Error('sourceInvalid');
    try { return normalizeSource(JSON.parse(await file.text()), undefined, file.name); }
    catch { throw new Error('sourceInvalid'); }
  });
};
byId('add-source').onclick = openAddSource;
byId('add-source-form').onsubmit = event => {
  event.preventDefault();
  const url = publicURL(byId('add-source-url').value.trim());
  if (!url) { sourceError = 'sourceFormat'; render(); return; }
  void previewSource(() => readCatalog(url));
};
byId('add-source-file').onchange = () => {
  const file = byId('add-source-file').files[0];
  byId('add-source-file').value = '';
  if (!file) return;
  void previewSource(() => readCatalogFile(file));
};
byId('add-source-save').onclick = () => {
  if (sourceDraft) saveCatalogSource(sourceDraft.summary, sourceDraft.entries);
};
byId('add-source-cancel').onclick = closeAddSource;
byId('add-source-close').onclick = closeAddSource;
byId('add-source-dialog').addEventListener('close', () => {
  sourceDraft = null;
  sourceError = '';
  addingSource = false;
  render();
});
byId('ipa-file').onchange = async () => {
  const files = [...byId('ipa-file').files];
  byId('ipa-file').value = '';
  if (!files.length) return;
  importing = true;
  render();
  let added = 0, failed = 0;
  const imported = [];
  for (const file of files) {
    try {
      const metadata = await inspectIPA(file);
      if (metadata.preferredIPAName === 'LiveContainer+SideStore.ipa' && file.size <= 64 * 1024 * 1024) {
        const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', await file.arrayBuffer()));
        metadata.combinedPackage = {
          bundleId: metadata.bundleId, preferredIPAName: metadata.preferredIPAName,
          importedVersion: metadata.importedVersion, importedBuild: metadata.importedBuild, importedCommit: metadata.importedCommit,
          digest: 'sha256:' + Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('')
        };
      }
      const existing = metadata.bundleId === 'com.kdt.livecontainer'
        ? items.find(item => item.bundleId === metadata.bundleId &&
            Boolean(isCombinedLiveContainer(item)) === Boolean(metadata.preferredIPAName))
        : installationMatch(items, metadata.bundleId, metadata.name);
      if (existing) {
        delete existing.officialStoreInstallation;
        existing.importedName = metadata.name;
        existing.importedBundleId = metadata.bundleId;
        delete existing.inventoryOnly;
        existing.importedVersion = metadata.importedVersion;
        existing.importedBuild = metadata.importedBuild;
        existing.importedCommit = metadata.importedCommit;
        if (metadata.combinedPackage) {
          existing.combinedPackage = metadata.combinedPackage;
          existing.preferredIPAName = metadata.preferredIPAName;
        }
        existing.developerName ??= metadata.developerName;
        existing.developerURL ??= metadata.developerURL;
        existing.icon ??= metadata.icon;
        if (existing.provider === 'ipa' || existing.sourceMissing) imported.push(existing);
      } else {
        const name = metadata.preferredIPAName === 'LiveContainer+SideStore.ipa' ? 'LiveContainer + SideStore' : metadata.name;
        const item = { ...metadata, name, provider: 'ipa', key: 'ipa:' + sourceVariant(metadata.bundleId, name), installed: '', channel: 'stable' };
        items.push(item);
        imported.push(item);
      }
      added++;
    } catch { failed++; }
  }
  if (imported.length) openCatalogs.add('local-ipa');
  finishImport(added, failed);
  for (const item of new Set(imported)) void discover(item, true);
};

function onCooldownTimer() {
  if (client.blockedUntil > Date.now() || checkingAll || pending.size) {
    render();
    return;
  }
  client.blockedUntil = 0;
  if (!client.hasToken && anonymousReset) {
    anonymousReset = 0;
    save();
  }
  const retries = items.filter(item => item.retry && monitors(item));
  if (retries.length) void checkBatch(retries).then(notifyUpdates);
  else render();
}

byId('github-settings').onsubmit = event => {
  event.preventDefault();
  if (!tokenAllowed || pending.size || checkingAll) return;
  const token = byId('token').value.trim();
  byId('token').value = '';
  if (!token || /\s/.test(token)) return;
  client.setToken(token);
  tokenQuota = tokenError = undefined;
  errors.clear();
  render();
};
byId('token-remove').onclick = () => {
  client.setToken('');
  tokenQuota = tokenError = undefined;
  client.blockedUntil = anonymousReset;
  errors.clear();
  render();
};
byId('language').onchange = event => {
  if (!languages.has(event.target.value)) return;
  language = event.target.value;
  save();
  render();
};
byId('refresh').onclick = () => {
  void checkBatch(items.filter(monitors), true);
  for (const app of items) {
    if (app.inventoryOnly && !canCheck(app) && !app.sourceMissing && app.monitorUpdates !== false) discover(app, true);
  }
};
byId('test-token').onclick = async () => {
  if (!client.hasToken || testingToken) return;
  testingToken = true;
  tokenQuota = tokenError = undefined;
  render();
  try { tokenQuota = await client.testToken(); }
  catch (error) { tokenError = ['unauthorized', 'forbidden', 'limited'].includes(error.message) ? error.message : 'failed'; }
  finally { testingToken = false; render(); }
};
byId('add').onsubmit = async event => {
  event.preventDefault();
  importResult = null;
  const repo = repository(byId('repo').value);
  const installed = byId('version').value.trim();
  const suppliedURL = publicURL(byId('repo').value.trim());
  if (!repo && suppliedURL && !['github.com', 'www.github.com'].includes(new URL(suppliedURL).hostname)) {
    const path = new URL(suppliedURL).pathname;
    if (/\.ipa$/i.test(path)) {
      if (addWebsite(suppliedURL, installed, true)) event.target.reset();
    } else if (/\.json$/i.test(path)) {
      await importSource(() => sourceClient.read(suppliedURL));
    } else if (!await importSource(() => sourceClient.read(suppliedURL), true)) {
      if (addWebsite(suppliedURL, installed, false)) event.target.reset();
    }
    return;
  }
  if (!repo || items.some(item => item.repo === repo)) {
    notice = repo ? 'duplicate' : 'invalid';
    render();
    return;
  }
  const item = { repo, provider: 'github', installed, channel: byId('channel').value, latest: null };
  normalizeInstalled(item);
  items.push(item);
  notice = '';
  originFilter = 'all';
  page = 'home';
  appList = 'installed';
  document.activeElement?.blur();
  event.target.reset();
  save();
  checkItem(item);
};

const bottomBar = document.querySelector('.bottom-nav');
if (typeof ResizeObserver === 'function') {
  new ResizeObserver(() => {
    document.documentElement.style.setProperty('--bottom-nav-height', bottomBar.offsetHeight + 'px');
  }).observe(bottomBar);
}
function isTextControl(target) {
  return target instanceof HTMLTextAreaElement ||
    (target instanceof HTMLInputElement && ['text', 'url', 'search', 'number', 'password'].includes(target.type));
}
byId('add-panel').addEventListener('focusin', event => {
  if (isTextControl(event.target) && matchMedia('(max-width: 650px)').matches) bottomBar.style.visibility = 'hidden';
});
byId('add-panel').addEventListener('focusout', event => {
  if (!isTextControl(event.relatedTarget)) bottomBar.style.removeProperty('visibility');
});
render();
const destination = new URL(location.href).searchParams.get('update');
if (destination) openUpdate(destination);
window.addEventListener('pageshow', () => {
  render();
  promptReturnedInstaller();
  void periodicCheck(true);
});
reducedMotion.addEventListener?.('change', syncLighthouse);
document.addEventListener('visibilitychange', () => {
  syncLighthouse();
  if (!document.hidden) {
    lastBadge = undefined;
    render();
    promptReturnedInstaller();
    void periodicCheck(true);
  }
});
setInterval(periodicCheck, 60_000);
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.addEventListener('message', event => {
    if (event.data?.type === 'openUpdate') openUpdate(event.data.key);
  });
  navigator.serviceWorker.register('./sw.js').then(async () => {
    await navigator.serviceWorker.ready;
    await notifyUpdates();
    void periodicCheck(true);
  }).catch(console.warn);
}
