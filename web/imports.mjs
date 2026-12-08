import { ryukGramTweak, isRyukGramRepository } from './core.mjs';
import { buildNumber, sourceVariant } from './inventory.mjs';
import { repository } from './core.mjs';

export function publicURL(value, base) {
  if (typeof value !== 'string' || !value.trim()) return null;
  try {
    const url = new URL(value, base);
    if (url.protocol === 'https:' && !url.username && !url.password) return url.href;
  } catch {}
  return null;
}

export function isAppIPA(name) {
  if (typeof name !== 'string' || !/\.ipa$/i.test(name)) return false;
  const stem = name.slice(0, -4);
  return !/(?:ui[-_. ]?tests?|unit[-_. ]?tests?|test[-_. ]?runner|xctest)/i.test(stem) &&
    !/(?:^|[-_. ])(?:runner|tests?)(?=$|[-_. ])/i.test(stem) &&
    !/Tests(?:Runner)?$/.test(stem);
}

export function bulkRepositories(text) {
  return [...new Set(text.split(/[\s,;]+/).map(repository).filter(Boolean))];
}

// One catalog URL per line, deduplicated after normalization. Each URL is
// still imported independently so one bad line cannot block the rest.
export function bulkSourceURLs(text) {
  const seen = new Set();
  return String(text ?? '').split(/\r?\n+/).map(line => publicURL(line.trim())).filter(url => {
    if (!url || seen.has(url)) return false;
    seen.add(url);
    return true;
  });
}

export function appKey(app) { return app.key ?? app.repo; }

export function appName(app) {
  return app.name || app.repo?.split('/').at(-1)?.replace(/[-_]+/g, ' ') || app.bundleId;
}

export function linkImportedRepository(apps, imported, repo) {
  const existing = apps.find(item => item !== imported && item.repo === repo);
  if (!existing) {
    imported.repo = repo;
    imported.provider = 'github';
    if (isRyukGramRepository(repo)) imported.versionLayout = 'split';
    return imported;
  }
  if (existing.bundleId && existing.bundleId.toLowerCase() !== imported.bundleId?.toLowerCase()) return null;
  existing.bundleId = imported.bundleId;
  existing.name = imported.name ?? existing.name;
  existing.icon = imported.icon ?? existing.icon;
  existing.importedVersion = imported.importedVersion ?? existing.importedVersion;
  if (!existing.installed.trim()) {
    existing.installed = imported.installed;
    existing.installedBuild = imported.installedBuild;
    existing.installationConfirmed ||= imported.installationConfirmed;
  }
  if (imported.installedTweak && !existing.installedTweak) {
    existing.installedTweak = imported.installedTweak;
    existing.installedTweakBuild = imported.installedTweakBuild;
  }
  if (imported.importedBuild != null) existing.importedBuild = imported.importedBuild;
  apps.splice(apps.indexOf(imported), 1);
  return existing;
}

export function normalizeSource(source, sourceURL, filename) {
  if (!Array.isArray(source?.apps) || source.apps.length > 500) throw new Error('sourceInvalid');
  const items = new Map();
  const catalogID = sourceURL ?? (filename ? 'file:' + filename.toLowerCase() : 'legacy-local-catalog');
  const catalogLabel = typeof source.name === 'string' && source.name.trim() ? source.name.trim() :
    sourceURL ? new URL(sourceURL).host : filename;
  for (const app of source.apps) {
    if (typeof app?.bundleIdentifier !== 'string' || typeof app.name !== 'string' ||
        !app.bundleIdentifier.trim() || !app.name.trim()) continue;
    const bundleId = app.bundleIdentifier.trim();
    const identity = sourceVariant(bundleId, app.name);
    if (items.has(identity)) continue;
    const versions = Array.isArray(app.versions) ? [...app.versions, app] : [app];
    let release = null;
    for (const version of versions) {
      const download = publicURL(version?.downloadURL, sourceURL);
      if (typeof version?.version !== 'string' || !version.version.trim() || !download || version.hidden === true) continue;
      let filename;
      try { filename = decodeURIComponent(new URL(download).pathname.split('/').at(-1)); }
      catch { continue; }
      if (/\.ipa$/i.test(filename) && !isAppIPA(filename)) continue;
      const manifest = /\.(?:json|plist|xml)$/i.test(filename);
      if (!manifest && !/\.ipa$/i.test(filename)) filename = app.name.replace(/[^\p{L}\p{N}._ -]/gu, '') + '.ipa';
      const landing = publicURL(app.website, sourceURL);
      const officialRyuk = sourceURL && new URL(sourceURL).hostname === 'source.ryuksign.com' &&
        /^RyukGram(?:$|\s*\()/i.test(app.name);
      const tweakVersion = typeof version.tweakVersion === 'string' ? version.tweakVersion :
        officialRyuk ? ryukGramTweak(version.localizedDescription ?? version.versionDescription) ??
          (version.version === app.version ? ryukGramTweak(app.subtitle) : null) : null;
      release = {
        tweakVersion, baseVersion: typeof version.baseVersion === 'string' ? version.baseVersion : null,
        tweakBuild: buildNumber(version.tweakBuildVersion),
        tag: version.version.trim(), url: landing ?? sourceURL ?? download,
        build: buildNumber(version.buildVersion), ...(manifest ? { manifestURL: download } : {}), checked: new Date().toISOString(), source: 'source', assets: manifest ? [] : [{ name: filename, url: download }]
      };
      break;
    }
    items.set(identity, {
      key: 'source:' + catalogID + '|' + identity, provider: 'source', bundleId, name: app.name.trim(),
      catalogID, catalogLabel,
      developerName: typeof app.developerName === 'string' ? app.developerName : null,
      developerURL: publicURL(app.website, sourceURL),
      iconURL: publicURL(app.iconURL, sourceURL), sourceURL, installed: '', latest: release, channel: 'stable'
    });
  }
  return [...items.values()];
}

export class SourceClient {
  #cache = new Map();

  read(url, refresh = false) {
    const prior = this.#cache.get(url);
    if (prior && (prior.until === Infinity || !refresh && prior.until > Date.now())) return prior.promise;
    const entry = { until: Infinity, promise: null };
    entry.promise = this.#download(url).then(items => {
      entry.until = Date.now() + 15 * 60_000;
      return items;
    }).catch(error => {
      this.#cache.delete(url);
      throw error;
    });
    this.#cache.set(url, entry);
    return entry.promise;
  }

  async #download(url) {
    if (!publicURL(url)) throw new Error('sourceFormat');
    let response;
    try { response = await fetch(url, { credentials: 'omit', signal: AbortSignal.timeout(15000) }); }
    catch { throw new Error('sourceUnavailable'); }
    if (!response.ok || !publicURL(response.url)) throw new Error('sourceUnavailable');
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let length = 0, json = '';
    try {
      while (true) {
        const { value, done } = await reader.read();
        if (done) break;
        length += value.length;
        if (length > 8 * 1024 * 1024) throw new Error('sourceTooLarge');
        json += decoder.decode(value, { stream: true });
      }
      let parsed;
      try { parsed = JSON.parse(json + decoder.decode()); }
      catch { throw new Error('sourceFormat'); }
      if (Array.isArray(parsed?.apps) && parsed.apps.length > 500) throw new Error('sourceTooLarge');
      try { return normalizeSource(parsed, url); }
      catch { throw new Error('sourceFormat'); }
    } finally {
      await reader.cancel().catch(() => {});
    }
  }
}
