import { status, versionParts, isRyukGramRepository } from './core.mjs';

export function buildNumber(value) {
  const text = typeof value === 'string' || Number.isSafeInteger(value) ? String(value).trim() : '';
  return text.length <= 64 && /^[0-9]+(?:\.[0-9]+)*$/.test(text) ? text : null;
}

export function isInstalled(app) {
  return app.installationConfirmed === true || !!app.installed?.trim() || !!app.installedTweak?.trim();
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

export function releaseVersions(app, release) {
  return {
    base: versionParts(release.baseVersion ?? (isRyukGramRepository(app.repo) ? null : release.tag)),
    tweak: versionParts(release.tweakVersion ?? (isRyukGramRepository(app.repo) ? release.tag : null))
  };
}

export function installationStatus(app, release) {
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
    return a && b ? status(a, b) : 'buildUnverified';
  };
  if (base || !repoTweak || (!legacyTweak && app.installed?.trim())) comparisons.push(compare(installed, base, app.installedBuild, release.build));
  if (tweak || tracksTweak(app, release)) comparisons.push(compare(installedTweak, tweak,
    legacyTweak ? app.installedBuild : app.installedTweakBuild, release.tweakBuild));
  return ['update', 'unknown', 'ahead', 'buildUnverified', 'current'].find(value => comparisons.includes(value)) ?? 'unknown';
}

export function mergeInventory(items, document) {
  const entries = document?.installedApps;
  if (!Array.isArray(entries) || !entries.length || entries.length > 500) throw new Error('inventoryInvalid');
  const records = new Map();
  for (const entry of entries) {
    const bundleId = (entry?.originalBundleIdentifier ?? entry?.bundleIdentifier)?.trim?.();
    if (!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundleId ?? '') ||
        typeof entry.bundleIdentifier !== 'string' || records.has(bundleId.toLowerCase())) throw new Error('inventoryInvalid');
    records.set(bundleId.toLowerCase(), { ...entry, bundleId });
  }
  for (const [identity, entry] of records) {
    let app = items.find(item => item.bundleId?.toLowerCase() === identity);
    if (!app) {
      app = { key: 'ipa:' + identity, provider: 'ipa', inventoryOnly: true, bundleId: entry.bundleId, installed: '', channel: 'stable' };
      if (typeof entry.name === 'string') app.name = entry.name;
      items.push(app);
    }
    app.installationConfirmed = true;
    if (typeof entry.installedVersion === 'string' && entry.installedVersion.trim()) {
      app.installed = entry.installedVersion.trim();
      app.installedBuild = buildNumber(entry.installedBuildVersion);
    }
    if (typeof entry.installedTweakVersion === 'string' && entry.installedTweakVersion.trim()) {
      app.installedTweak = entry.installedTweakVersion.trim();
      app.installedTweakBuild = buildNumber(entry.installedTweakBuildVersion);
    }
    normalizeInstalled(app);
  }
  return records.size;
}
