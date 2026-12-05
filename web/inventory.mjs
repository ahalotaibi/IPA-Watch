import { isAppStoreURL } from './website.mjs';
import { status, versionParts, isRyukGramRepository } from './core.mjs';
import { commitHash, sameCommit, rollingVersion } from './nightly.mjs';

export function buildNumber(value) {
  const text = typeof value === 'string' || Number.isSafeInteger(value) ? String(value).trim() : '';
  return text.length <= 64 && /^[0-9]+(?:\.[0-9]+)*$/.test(text) ? text : null;
}

export function sourceVariant(bundleId, name = '') {
  return bundleId ? bundleId.toLowerCase() + '|' + name.trim().replace(/\s+/g, ' ').toLowerCase() : null;
}

export function isInstalled(app) {
  return app.installationConfirmed === true || !!app.installed?.trim() || !!app.installedTweak?.trim();
}

export function inMyApps(app) {
  return isInstalled(app) || app.trackedExplicit === true || app.monitorUpdates === true ||
    app.provider === 'github' || app.provider === 'website';
}

export function catalogGroup(app) {
  return app.provider === 'source' && !app.sourceMissing ?
    app.catalogID ?? app.sourceURL ?? 'legacy-local-catalog' : null;
}

export function canTrack(app, apps) {
  const identity = sourceVariant(app.bundleId, app.name);
  return !identity || !apps.some(other => other !== app && inMyApps(other) &&
    sourceVariant(other.bundleId, other.name) === identity);
}

export function installationMatch(items, bundleId, name) {
  const candidates = items.filter(item => item.bundleId?.toLowerCase() === bundleId.toLowerCase());
  const identity = value => (value ?? '').normalize('NFC').toLowerCase().replace(/[\s_.-]+/g, '');
  const named = name ? candidates.filter(item => identity(item.name) === identity(name)) : candidates;
  const tracked = named.filter(inMyApps);
  return tracked.find(item => item.provider === 'github' || item.sourceURL) ?? tracked[0] ??
    named.find(item => item.provider === 'ipa') ?? (named.length === 1 ? named[0] : null);
}

export function removeCatalog(items, key) {
  return items.filter(item => {
    if (catalogGroup(item) !== key) return true;
    if (!inMyApps(item)) return false;
    if (item.monitorUpdates === true) item.trackedExplicit = true;
    delete item.catalogID;
    delete item.sourceURL;
    item.sourceMissing = true;
    return true;
  });
}

export function replaceUpdateSource(items, item, candidate) {
  if (!items.includes(item) || !candidate || !['github', 'source', 'website'].includes(candidate.kind)) return false;
  if (candidate.bundleId && item.bundleId && candidate.bundleId.toLowerCase() !== item.bundleId.toLowerCase()) return false;
  const key = item.key ?? item.repo;
  const bundleId = item.bundleId || candidate.bundleId;
  const identity = sourceVariant(bundleId, item.name || candidate.name);
  const duplicate = items.find(other => other !== item && (
    (candidate.kind === 'source' && (candidate.entry?.key === other.key ||
      other.sourceURL === candidate.url && sourceVariant(other.bundleId, other.name) === identity)) ||
    (candidate.kind === 'github' && candidate.repo === other.repo)
  ));
  if (duplicate?.bundleId && identity && sourceVariant(duplicate.bundleId, duplicate.name || candidate.name) !== identity) return false;
  if (duplicate) {
    if (!item.installed?.trim() && duplicate.installed?.trim()) {
      item.installed = duplicate.installed;
      item.installedBuild = duplicate.installedBuild;
      item.installedCommit = duplicate.installedCommit;
      item.installedRollingFingerprint = duplicate.installedRollingFingerprint;
    }
    item.installedTweak ||= duplicate.installedTweak;
    item.installedTweakBuild ||= duplicate.installedTweakBuild;
    item.installationConfirmed ||= duplicate.installationConfirmed;
    item.icon ??= duplicate.icon;
    item.notifiedReleases = [...new Set([...(item.notifiedReleases ?? []), item.lastNotified,
      ...(duplicate.notifiedReleases ?? []), duplicate.lastNotified].filter(Boolean))];
    items.splice(items.indexOf(duplicate), 1);
  }
  item.key = key;
  item.provider = candidate.kind;
  item.repo = candidate.repo || '';
  if (isRyukGramRepository(item.repo)) item.versionLayout = 'split';
  item.bundleId = bundleId;
  item.name ??= candidate.name;
  item.sourceURL = candidate.kind === 'github' ? undefined : candidate.url;
  item.websiteDirect = candidate.direct;
  item.catalogID = candidate.entry?.catalogID;
  item.catalogLabel = candidate.entry?.catalogLabel;
  item.sourceEntryName = candidate.entry?.name;
  item.latest = candidate.release ?? null;
  if (candidate.release?.rolling?.combinedVerified) item.preferredIPAName = 'LiveContainer+SideStore.ipa';
  item.feed = null;
  item.retry = false;
  item.iconURL ??= candidate.iconURL;
  item.developerName ??= candidate.developer;
  item.trackedExplicit = true;
  delete item.pendingRolling;
  delete item.pendingInstallation;
  delete item.websiteAsset;
  delete item.websiteChecked;
  delete item.sourceMissing;
  return true;
}

export function unlinkUpdateSource(item) {
  item.key ??= item.repo;
  item.provider = 'ipa';
  item.repo = '';
  item.trackedExplicit = true;
  item.sourceMissing = true;
  item.latest = item.feed = null;
  item.retry = false;
  for (const key of ['sourceURL', 'sourceEntryName', 'catalogID', 'catalogLabel', 'websiteDirect',
     'websiteAsset', 'websiteChecked', 'pendingRolling', 'pendingInstallation']) delete item[key];
}

export function normalizeInstalled(app) {
  const parsed = versionParts(app.installed);
  if (parsed) {
    app.installed = parsed.version;
    if (parsed.build && !buildNumber(app.installedBuild)) app.installedBuild = parsed.build;
  }
  if (isRyukGramRepository(app.repo) && !app.versionLayout) {
    app.installedTweak = app.installedTweak || app.installed;
    app.installedTweakBuild = app.installedTweakBuild || app.installedBuild;
    app.installed = '';
    app.installedBuild = null;
    app.versionLayout = 'split';
  }
  const tweak = versionParts(app.installedTweak);
  if (tweak) {
    app.installedTweak = tweak.version;
    if (tweak.build && !buildNumber(app.installedTweakBuild)) app.installedTweakBuild = tweak.build;
  }
}

export function tracksTweak(app, release = app.feed ?? app.latest) {
  return isRyukGramRepository(app.repo) || !!(app.installedTweak || release?.tweakVersion) ||
    (app.sourceURL && /^https:\/\/source\.ryuksign\.com(?:[/:?#]|$)/i.test(app.sourceURL) &&
      /^RyukGram(?:$|\s*\()/i.test(app.name ?? ''));
}

export const isITorrentRepository = repo => repo?.toLowerCase() === 'xitrix/itorrent';

export function verifyITorrentRelease(app, release, catalog) {
  const tag = /^v?(\d+(?:\.\d+)+)-(\d+)$/.exec(release.tag);
  const bundle = 'com.xitrix.itorrent2';
  if (!tag || !isITorrentRepository(app.repo) ||
      app.bundleId && app.bundleId.toLowerCase() !== bundle) return null;
  const expected = 'https://github.com/XITRIX/iTorrent/releases/download/';
  const asset = release.assets?.find(candidate => candidate.url === expected + 'v' + tag[1] + '-' + tag[2] + '/iTorrent.ipa');
  const record = catalog.apps?.find(item => item.bundleIdentifier?.toLowerCase() === bundle);
  const version = record?.versions?.find(entry => entry.downloadURL === asset?.url &&
    entry.version === tag[1] && buildNumber(entry.buildVersion) === tag[2]);
  if (!asset || !version) return null;
  return { ...release, baseVersion: tag[1], build: tag[2], verifiedITorrent: true };
}

export function releaseVersions(app, release) {
  return {
    base: versionParts(release.rolling?.version ?? release.baseVersion ?? (isRyukGramRepository(app.repo) ? null : release.tag)),
    tweak: versionParts(release.tweakVersion ?? (isRyukGramRepository(app.repo) ? release.tag : null))
  };
}

export function recordConfirmedInstallation(item, release) {
  const { base, tweak } = releaseVersions(item, release);
  if (!base && !tweak && !release.rolling?.commit && !release.rolling?.fingerprint) return false;
  if (base) {
    item.installed = base.version;
    item.installedBuild = release.rolling?.build ?? release.build ?? base.build;
  }
  item.installedCommit = release.rolling?.commit ?? null;
  item.installedRollingFingerprint = release.rolling?.fingerprint ?? null;
  if (tweak) {
    item.installedTweak = tweak.version;
    item.installedTweakBuild = release.tweakBuild ?? tweak.build;
  }
  item.installationConfirmed = true;
  delete item.pendingRolling;
  delete item.pendingInstallation;
  return true;
}

export function installationStatus(app, release) {
  if (isITorrentRepository(app.repo) && release.channel !== 'nightly' &&
      (!release.verifiedITorrent || app.bundleId && app.bundleId.toLowerCase() !== 'com.xitrix.itorrent2')) return 'unknown';
  if (isAppStoreURL(app.sourceURL)) {
    if (app.officialStoreInstallation !== true || app.importedVersion || app.importedBundleId || app.installedTweak || app.versionLayout === 'split') {
      return 'appStoreReference';
    }
    return status(app.installed, release.tag);
  }
  if (release.channel === 'nightly') {
    const rolling = release.rolling;
    if ((app.preferredIPAName === 'LiveContainer+SideStore.ipa' || /livecontainer.*sidestore/i.test(app.name ?? '') ||
        app.sourceURL?.endsWith('/apps_ss_lc.json')) && !rolling?.combinedVerified) return 'nightlyUnverified';
    if (!rolling) return 'nightlyUnverified';
    if (sameCommit(app.installedCommit, rolling.commit) ||
        (app.installedRollingFingerprint && app.installedRollingFingerprint === rolling.fingerprint)) return 'current';
    if (rolling.comparedFrom === commitHash(app.installedCommit) && rolling.relation) {
      return { ahead: 'update', behind: 'ahead', identical: 'current', diverged: 'nightlyUnverified' }[rolling.relation];
    }
    if (commitHash(app.installedCommit) && commitHash(rolling.commit)) return 'nightlyUnverified';
    const left = versionParts(rollingVersion(app.installed)), right = versionParts(rolling.version);
    if (!left || !right) return 'nightlyUnverified';
    const marketing = status(left.version, right.version);
    if (marketing !== 'current') return marketing;
    const installedBuild = buildNumber(app.installedBuild) ?? left.build;
    const latestBuild = buildNumber(rolling.build) ?? right.build;
    return installedBuild && latestBuild ? status(installedBuild, latestBuild) : 'nightlyUnverified';
  }
  const { base, tweak } = releaseVersions(app, release);
  const repoTweak = isRyukGramRepository(app.repo);
  const legacyTweak = repoTweak && !app.versionLayout;
  const installed = versionParts(app.installed);
  const installedTweak = versionParts(app.installedTweak || (legacyTweak ? app.installed : ''));
  const comparisons = [];
  const compare = (left, right, installedBuild, latestBuild) => {
    if (!left || !right) return 'unknown';
    const result = status(left.version, right.version);
    if (result !== 'current') return result;
    const a = buildNumber(installedBuild) ?? left.build;
    const b = buildNumber(latestBuild) ?? right.build;
    if (!b && /^\d+(?:\.\d+)+[a-z](?:\+.*)?$/i.test(right.version)) return 'current';
    return a && b ? status(a, b) : 'buildUnverified';
  };
  if (base || !repoTweak || (!legacyTweak && app.installed?.trim())) comparisons.push(compare(installed, base, app.installedBuild, release.build));
  if (tweak || tracksTweak(app, release)) comparisons.push(compare(installedTweak, tweak,
    legacyTweak ? app.installedBuild : app.installedTweakBuild, release.tweakBuild));
  return ['update', 'unknown', 'ahead', 'buildUnverified', 'current'].find(value => comparisons.includes(value)) ?? 'unknown';
}

export function readInventory(document) {
  const entries = document?.installedApps;
  if (!Array.isArray(entries) || !entries.length || entries.length > 500) throw new Error('inventoryInvalid');
  const records = new Map();
  for (const entry of entries) {
    const bundleId = (entry?.originalBundleIdentifier ?? entry?.bundleIdentifier)?.trim?.();
    if (!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundleId ?? '') ||
        typeof entry.bundleIdentifier !== 'string' || records.has(bundleId.toLowerCase())) throw new Error('inventoryInvalid');
    records.set(bundleId.toLowerCase(), { ...entry, bundleId });
  }
  return [...records.values()];
}

export function mergeInventory(items, document) {
  const entries = readInventory(document);
  for (const entry of entries) {
    const identity = entry.bundleId.toLowerCase();
    let app = installationMatch(items, entry.bundleId, typeof entry.name === 'string' ? entry.name : null) ??
      items.find(item => item.key === 'ipa:' + identity);
    if (!app) {
      app = { key: 'ipa:' + identity, provider: 'ipa', inventoryOnly: true, bundleId: entry.bundleId, installed: '', channel: 'stable' };
      if (typeof entry.name === 'string') app.name = entry.name;
      items.push(app);
    }
    app.installationConfirmed = true;
    if (typeof entry.installedVersion === 'string' && entry.installedVersion.trim()) {
      const version = entry.installedVersion.trim();
      const previousBuild = app.installed === version ? app.installedBuild : null;
      app.installed = version;
      app.installedBuild = buildNumber(entry.installedBuildVersion) ?? previousBuild;
    }
    if (typeof entry.installedTweakVersion === 'string' && entry.installedTweakVersion.trim()) {
      app.installedTweak = entry.installedTweakVersion.trim();
      app.installedTweakBuild = buildNumber(entry.installedTweakBuildVersion);
    }
    normalizeInstalled(app);
  }
  return entries.length;
}
