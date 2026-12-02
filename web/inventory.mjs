import { status } from './core.mjs';

export function buildNumber(value) {
  const text = typeof value === 'string' || Number.isSafeInteger(value) ? String(value).trim() : '';
  return text.length <= 64 && /^[0-9]+(?:\.[0-9]+)*$/.test(text) ? text : null;
}

export function isInstalled(app) {
  return app.installationConfirmed === true || !!app.installed?.trim();
}

export function installationStatus(app, release) {
  const result = status(app.installed ?? '', release.tag);
  return result === 'current' && release.build ? status(app.installedBuild ?? '', release.build) : result;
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
  }
  return records.size;
}
