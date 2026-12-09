import { isAppIPA, publicURL } from './imports.mjs';
import { inspectIPA } from './ipa.mjs';

const officialFeeds = new Map([
  ['esignreborn.com', 'https://esignreborn.com/source.json'],
  ['www.esignreborn.com', 'https://esignreborn.com/source.json']
]);
const metadataLimit = 2 * 1024 * 1024;
const text = value => typeof value === 'string' && value.trim() ? value.trim().slice(0, 240) : null;
const version = value => /^[vV]?\d+(?:\.\d+)*(?:[-+][0-9a-zA-Z.-]+)*$/.test(text(value) ?? '') ? text(value) : null;

export function isIPAURL(url) {
  try { return /\.ipa$/i.test(decodeURIComponent(new URL(url).pathname)); }
  catch { return false; }
}

function assetFor(value, base, label) {
  const url = publicURL(value, base);
  if (!url) return null;
  let filename;
  try { filename = decodeURIComponent(new URL(url).pathname.split('/').at(-1)); }
  catch { return null; }
  if (/\.ipa$/i.test(filename) && !isAppIPA(filename)) return null;
  if (!/\.ipa$/i.test(filename)) filename = (label?.replace(/[^\p{L}\p{N}._ -]/gu, '') || 'App') + '.ipa';
  return { name: filename, url };
}

function metadataFor(item, root, base) {
  const latest = [item.latest, item.release, item.latestRelease, item].find(value =>
    value && typeof value === 'object') ?? item;
  const name = text(item.name) ?? text(root.name);
  const candidate = latest.ipaURL ?? latest.ipaUrl ?? latest.ipa ?? latest.downloadURL ?? latest.downloadUrl ??
    item.downloadURL ?? item.downloadUrl;
  return {
    name, version: version(latest.softwareVersion ?? latest.version ?? latest.latestVersion),
    asset: assetFor(candidate, base, name),
    iconURL: publicURL(item.iconURL ?? item.image, base), bundleId: text(item.bundleIdentifier)
  };
}

export function publishedMetadata(value, url, bundleId) {
  if (!value || typeof value !== 'object') return null;
  if (Array.isArray(value.apps)) {
    const app = bundleId ? value.apps.find(item => item?.bundleIdentifier === bundleId)
      : value.apps.length === 1 ? value.apps[0] : null;
    if (!app || typeof app !== 'object') return null;
    const declared = Array.isArray(app.versions) ? app.versions.find(item => item && item.hidden !== true) : null;
    return metadataFor({ ...app, latest: declared ?? app }, value, url);
  }
  const graph = Array.isArray(value) ? value : Array.isArray(value['@graph']) ? value['@graph'] : null;
  if (!graph) return metadataFor(value, value, url);
  const apps = graph.filter(item => [item?.['@type']].flat().some(type =>
    ['SoftwareApplication', 'MobileApplication', 'https://schema.org/SoftwareApplication', 'https://schema.org/MobileApplication'].includes(type)));
  return apps.length === 1 ? metadataFor(apps[0], apps[0], url) : null;
}

function entities(string) {
  return string.replace(/&(?:amp|quot|apos|lt|gt|#39);/g, entity => ({
    '&amp;': '&', '&quot;': '"', '&apos;': "'", '&#39;': "'", '&lt;': '<', '&gt;': '>'
  })[entity]);
}

function attributes(string) {
  return Object.fromEntries([...string.matchAll(/([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/g)]
    .map(match => [match[1].toLowerCase(), entities(match[2] ?? match[3] ?? match[4])]));
}

export function websitePage(html, url) {
  const scripts = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script\s*>/gi)];
  const structured = scripts.flatMap(([, attrs, body]) => {
    if (attributes(attrs).type?.toLowerCase() !== 'application/ld+json') return [];
    try {
      const parsed = JSON.parse(body);
      const metadata = publishedMetadata(Array.isArray(parsed) || parsed['@graph'] ? parsed : [parsed], url);
      return metadata ? [metadata] : [];
    } catch { return []; }
  });
  const anchorURLs = [...html.matchAll(/<(?:a|link)\b([^>]*)>/gi)]
    .map(match => attributes(match[1]));
  const manifestURLs = anchorURLs.filter(link => /\b(?:update|updates|app-update)\b/i.test(link.rel ?? '') ||
    /(?:^|\/)(?:source|updates?|releases?)\.json(?:[?#]|$)/i.test(link.href ?? ''))
    .map(link => publicURL(link.href, url)).filter(link => link && new URL(link).origin === new URL(url).origin);
  const ipaURLs = [...new Set(anchorURLs.map(link => publicURL(link.href, url)).filter(isIPAURL))];
  const app = structured.length === 1 ? structured[0] : null;
  const globalTitle = text(entities(/<title\b[^>]*>([^<]*)<\/title\s*>/i.exec(html)?.[1] ?? ''));
  return {
    name: app?.name ?? globalTitle,
    version: app?.version ?? null,
    iconURL: app?.iconURL ?? null,
    asset: app?.asset ?? (structured.length < 2 && ipaURLs.length === 1 ? assetFor(ipaURLs[0], url, app?.name) : null),
    manifest: manifestURLs[0]
  };
}

export async function readBounded(response, limit) {
  const reader = response.body?.getReader();
  if (!reader) throw new Error('websiteUnavailable');
  const chunks = [];
  let size = 0;
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > limit) throw new Error('websiteUnavailable');
      chunks.push(value);
    }
  } finally { await reader.cancel().catch(() => {}); }
  return await new Blob(chunks).arrayBuffer();
}

export async function remoteIPAMetadata(url, request) {
  const headers = await request(url, { method: 'HEAD' });
  const size = Number(headers.headers.get('content-length'));
  if (!headers.ok || !Number.isSafeInteger(size) || size < 22) throw new Error('websiteUnavailable');
  const stableETag = headers.headers.get('etag');
  const remote = {
    size,
    slice(start = 0, end = size) {
      const last = Math.min(end, size);
      const length = Math.max(0, last - start);
      return {
        size: length,
        async arrayBuffer() {
          if (!length) return new ArrayBuffer(0);
          const response = await request(url, { headers: { Range: `bytes=${start}-${last - 1}` } });
          const range = response.headers.get('content-range');
          const etag = response.headers.get('etag');
          if (response.status !== 206 || range && range !== `bytes ${start}-${last - 1}/${size}` ||
              stableETag && etag && etag !== stableETag) {
            await response.body?.cancel().catch(() => {});
            throw new Error('websiteUnavailable');
          }
          return readBounded(response, length);
        }
      };
    }
  };
  return inspectIPA(remote, { includeIcon: false, requireMarketingVersion: true });
}

export class WebsiteClient {
  #cache = new Map();

  constructor(fetcher = globalThis.fetch.bind(globalThis)) { this.fetcher = fetcher; }

  check(url, direct = false, refresh = false) {
    const entry = this.#cache.get(url);
    if (entry && (entry.until === Infinity || !refresh && entry.until > Date.now())) return entry.promise;
    const next = { until: Infinity, promise: null };
    next.promise = this.#check(url, direct).then(result => {
      next.until = Date.now() + (result.version ? 15 : 5) * 60_000;
      return result;
    }).catch(error => {
      this.#cache.delete(url);
      throw error;
    });
    this.#cache.set(url, next);
    return next.promise;
  }

  async #request(url, options = {}) {
    const response = await this.fetcher(url, {
      ...options, credentials: 'omit', signal: AbortSignal.timeout(12000)
    });
    if (!publicURL(response.url || url)) {
      await response.body?.cancel().catch(() => {});
      throw new Error('websiteUnavailable');
    }
    return response;
  }

  async readPackage(url) {
    try { return await remoteIPAMetadata(url, (target, options) => this.#request(target, options)); }
    catch (error) {
      if (error instanceof TypeError) throw new Error('combinedBrowserBlocked');
      throw error;
    }
  }

  async #metadata(url, bundleId) {
    const response = await this.#request(url);
    if (!response.ok) throw new Error('websiteUnavailable');
    const raw = new TextDecoder().decode(await readBounded(response, metadataLimit));
    return publishedMetadata(JSON.parse(raw), response.url || url, bundleId);
  }

  async #check(url, direct) {
    if (!publicURL(url)) throw new Error('websiteInvalid');
    const origin = new URL(url);
    if (isAppStoreURL(url)) {
      const match = origin.pathname.match(/(?:^|\/)id(\d{1,18})(?:\/|$)/);
      if (!match) throw new Error('appStoreUnavailable');
      const id = match[1];
      const country = origin.pathname.match(/^\/([a-z]{2})\/app\//i)?.[1] ?? 'us';
      const lookup = new URL('https://itunes.apple.com/lookup');
      lookup.search = new URLSearchParams({ id, country, entity: 'software' });
      const response = await this.#request(lookup.href);
      if (!response.ok) throw new Error('appStoreUnavailable');
      const payload = JSON.parse(new TextDecoder().decode(await readBounded(response, metadataLimit)));
      const entry = Array.isArray(payload.results) && payload.results.find(app => String(app.trackId) === id && app.kind === 'software');
      if (!entry?.bundleId || !version(entry.version)) throw new Error('appStoreUnavailable');
      return { name: entry.trackName, bundleId: entry.bundleId, version: version(entry.version),
        developerName: entry.artistName, checked: new Date().toISOString() };
    }
    let details = null;
    if (direct || isIPAURL(url)) {
      details = { asset: assetFor(url, url, null) };
    } else {
      const official = officialFeeds.get(origin.hostname);
      if (official && !origin.port) {
        try { details = await this.#metadata(official, 'dev.esignreborn.app'); }
        catch {}
      }
      if (!details) {
        const response = await this.#request(url);
        if (!response.ok) throw new Error('websiteUnavailable');
        const base = response.url || url;
        if (isIPAURL(base)) {
          await response.body?.cancel().catch(() => {});
          details = { asset: assetFor(base, url, null) };
        } else {
          const raw = new TextDecoder().decode(await readBounded(response, metadataLimit));
          if (raw.trimStart().startsWith('{') || raw.trimStart().startsWith('[')) {
            details = publishedMetadata(JSON.parse(raw), base);
          } else {
            const page = websitePage(raw, base);
            details = page;
            if (page.manifest) {
              try {
                const declared = await this.#metadata(page.manifest);
                if (declared) details = { name: declared.name ?? page.name, iconURL: declared.iconURL ?? page.iconURL,
                  version: declared.version ?? page.version, asset: declared.asset ?? page.asset, bundleId: declared.bundleId };
              } catch {}
            }
          }
        }
      }
    }
    details ??= {};
    if ((!details.version || !details.bundleId) && details.asset) {
      try {
        const ipa = await remoteIPAMetadata(details.asset.url, (target, options) => this.#request(target, options));
        const packageVersion = version(ipa.importedVersion);
        const detectedVersion = details.version ?? packageVersion;
        details = { ...details, name: details.name ?? ipa.name, bundleId: details.bundleId ?? ipa.bundleId,
          version: detectedVersion, build: detectedVersion === packageVersion ? ipa.importedBuild : null };
      } catch {}
    }
    return { ...details, checked: new Date().toISOString() };
  }
}

export function isAppStoreURL(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && !url.port && !url.username && !url.password && url.hostname === 'apps.apple.com';
  } catch { return false; }
}
