import { githubURL, repository } from './core.mjs';
import { isAppIPA, publicURL } from './imports.mjs';

const verified = new Map([
  ['com.t4mag0.vidgrab', { name: 'vidgrab', repo: 'iamjhe08/vidgrab',
    catalog: 'https://iamjhe08.github.io/repo/vidgrab-source.json' }],
  ['com.husk.app', { name: 'husk', catalog: 'https://itslevii.dev/repo.json' }],
  ['com.mori.downloader', { name: 'mori', repo: 'coflyn/mori' }],
  ['app.stremioorigin.ios', { name: 'stremioorigin', repo: 'stremio-origin/ios' }],
  ['com.carcanvas.wq', { name: 'carcanvas', catalog: 'https://linkpass888.github.io/Sideload/source.json' }],
  ['com.ry0.ryp0', { name: 'ryp0', repo: 'sami-wali/ryp0' }],
  ['com.kuschqin.madeira.steamui', { name: 'ideck', repo: 'kuscholar/ideck' }],
  ['app.ish.ish', { name: 'ish', repo: 'ish-app/ish' }],
  ['app.reiko.zeus', { name: 'zeus', catalog: 'https://repo.getzeus.app/' }],
  ['com.stremio.pal', { name: 'stremio', catalog: 'https://dl.strem.io/apple/altstore/source.json' }]
]);
const identity = name => typeof name === 'string' ? name.normalize('NFC').toLowerCase().replace(/[\s_.-]+/g, '') : '';

export function sameDiscoveryApp(app, candidate) {
  return !!app.bundleId && app.bundleId.toLowerCase() === candidate.bundleId?.toLowerCase() &&
    !!identity(app.name) && identity(app.name) === identity(candidate.name) &&
    (!identity(app.developerName) || !identity(candidate.developerName) ||
      identity(app.developerName) === identity(candidate.developerName));
}

export function supportedRepository(app, candidate) {
  const repo = repository(candidate?.full_name ?? '');
  if (!repo || candidate.private || candidate.archived || !githubURL(candidate.html_url) ||
      repository(candidate.html_url) !== repo || identity(candidate.name) !== identity(app.name)) return false;
  const known = verified.get(app.bundleId?.toLowerCase());
  if (known?.name === identity(app.name) && known.repo) return repo === known.repo;
  if (candidate.fork) return false;
  const owner = identity(candidate.owner?.login);
  const vendor = identity(app.bundleId?.split('.')?.at(-2));
  const developer = identity(app.developerName);
  const description = (candidate.description ?? '').toLowerCase().split(/[^a-z0-9_.-]+/);
  return description.includes(app.bundleId?.toLowerCase()) ||
    !!owner && (owner === developer || vendor.length >= 4 && owner === vendor);
}

export function verifiedAutomaticSource(app, candidates) {
  const id = app.bundleId?.toLowerCase();
  if (!id) return null;
  const verified = candidates.filter(candidate => candidate.reliable && candidate.release &&
    candidate.bundleId?.toLowerCase() === id && new URL(candidate.url).hostname !== 'apps.apple.com');
  return verified.length === 1 ? verified[0] : null;
}

export class SourceDiscovery {
  #cache = new Map();
  #pending = new Map();
  #releaseCache = new Map();
  #nextSearch = 0;
  #blockedUntil = 0;

  constructor({ catalogs, websites, releases, fetcher = globalThis.fetch.bind(globalThis), storage, clock = Date.now }) {
    Object.assign(this, { catalogs, websites, releases, fetcher, storage, clock });
    try { this.#cache = new Map(JSON.parse(storage?.getItem('ipa-watch-source-discovery-v1') ?? '[]')); } catch {}
  }

  async #github(path) {
    const entry = this.#cache.get(path);
    if (entry?.expires > this.clock()) return entry.value;
    if (this.#pending.has(path)) return this.#pending.get(path);
    if (this.#blockedUntil > this.clock()) return [];
    const start = Math.max(this.#nextSearch, this.clock());
    this.#nextSearch = start + 6200;
    const task = (async () => {
      try {
        const delay = start - this.clock();
        if (delay > 0) await new Promise(resolve => setTimeout(resolve, delay));
        if (this.#blockedUntil > this.clock()) return [];
        const response = await this.fetcher('https://api.github.com/' + path, {
          headers: { Accept: 'application/vnd.github+json' }, credentials: 'omit',
          redirect: 'error', signal: AbortSignal.timeout(6500)
        });
        if (response.status === 429 || response.status === 403) {
          const reset = Number(response.headers.get('x-ratelimit-reset')) * 1000;
          const retry = Number(response.headers.get('retry-after')) * 1000;
          this.#blockedUntil = Math.max(this.clock() + (retry || 60_000), reset || 0);
        }
        if (!response.ok) return [];
        const data = await response.json();
        const value = (Array.isArray(data.items) ? data.items : [data]).slice(0, 12).map(repo => ({
          name: repo.name, full_name: repo.full_name, html_url: repo.html_url, homepage: repo.homepage,
          description: repo.description, fork: repo.fork, private: repo.private, archived: repo.archived,
          owner: { login: repo.owner?.login, avatar_url: repo.owner?.avatar_url }
        }));
        this.#cache.set(path, { value, expires: this.clock() + (value.length ? 43_200_000 : 1_200_000) });
        try { this.storage?.setItem('ipa-watch-source-discovery-v1', JSON.stringify([...this.#cache].slice(-64))); } catch {}
        return value;
      } catch { return []; }
      finally { this.#pending.delete(path); }
    })();
    this.#pending.set(path, task);
    return task;
  }

  #catalogCandidate(app, entry) {
    const named = app.name || app.repo?.split('/').at(-1);
    const knownStremio = (!app.bundleId || app.bundleId.toLowerCase() === 'com.stremio.pal') &&
      identity(named) === 'stremio' && entry.bundleId === 'com.stremio.pal' &&
      identity(entry.name) === 'stremio' && entry.sourceURL === verified.get('com.stremio.pal').catalog;
    if ((!knownStremio && !sameDiscoveryApp({ ...app, name: named }, entry)) ||
        !entry.latest || !publicURL(entry.sourceURL)) return null;
    return { kind: 'source', url: entry.sourceURL, name: entry.name, developer: entry.developerName,
      iconURL: entry.iconURL, release: entry.latest, entry, bundleId: entry.bundleId, reliable: true };
  }

  async #inspectURL(app, url) {
    const direct = /\.ipa(?:$|[?#])/i.test(url);
    try {
      const entries = direct ? [] : await this.catalogs.read(url);
      const matches = entries.map(entry => this.#catalogCandidate(app, entry)).filter(Boolean);
      if (url === verified.get('com.stremio.pal').catalog) {
        return (await Promise.all(matches.map(async candidate => {
          const { tag, build, manifestURL: href } = candidate.release;
          if (!/^\d+(?:\.\d+)+$/.test(tag) || !/^\d+$/.test(build ?? '') ||
              href !== 'https://dl.strem.io/apple/altstore/stremio/' + tag + '-' + build + '/manifest.json') return null;
          try {
            const response = await this.fetcher(href, {
              credentials: 'omit', redirect: 'error', signal: AbortSignal.timeout(7000)
            });
            if (!response.ok) return null;
            const manifest = await response.json();
            return manifest.bundleId === candidate.bundleId && manifest.shortVersionString === candidate.release.tag &&
              String(manifest.bundleVersion) === candidate.release.build ? candidate : null;
          } catch (error) {
            // The public catalog is CORS-enabled. PAL distribution manifests may be inaccessible to browsers.
            return error instanceof TypeError ? candidate : null;
          }
        }))).filter(Boolean);
      }
      if (matches.length || /\.json(?:$|[?#])/i.test(url)) return matches;
    } catch { if (/\.json(?:$|[?#])/i.test(url)) return []; }
    try {
      const site = await this.websites.check(url, direct);
      if (site.version && (sameDiscoveryApp(app, site) || new URL(url).hostname === "apps.apple.com" &&
        (app.bundleId ? app.bundleId.toLowerCase() === site.bundleId?.toLowerCase() : identity(app.name || app.repo?.split("/").at(-1)) === identity(site.name)))) return [{ kind: 'website', url, name: site.name,
        developer: site.developerName ?? app.developerName, iconURL: site.iconURL, direct, reliable: true,
        bundleId: site.bundleId,
        release: { tag: site.version, url, checked: site.checked, assets: site.asset ? [site.asset] : [] } }];
    } catch {}
    return [];
  }

  async find(app, items, manual = '') {
    const result = [];
    const appName = app.name || app.repo?.split('/').at(-1);
    const known = verified.get(app.bundleId?.toLowerCase()) ??
      (!app.bundleId && identity(appName) === 'stremio' ? verified.get('com.stremio.pal') : null);
    const authoritative = known?.name === identity(appName) ? known : null;
    const manualRepo = manual && (repository(manual.trim()) ?? repository(publicURL(manual.trim())?.match(/^https:\/\/github\.com\/([^/]+\/[^/]+)\/releases(?:\/tag\/[^/?#]+)?\/?(?:[?#].*)?$/i)?.[1] ?? ''));
    const developerRepo = !manual && /^https:\/\/(?:www\.)?github\.com\//i.test(app.developerURL ?? '') && repository(app.developerURL);
    const manualURL = manual && publicURL(manual.trim());
    if (isCombinedLiveContainer(app) && manualRepo === 'sidestore/sidestore') {
      throw new Error('combinedIdentityMismatch');
    }
    if (isCombinedNightlyIPA(manualURL) || isCombinedLiveContainer(app) &&
        (manualRepo === 'livecontainer/livecontainer' || !manual && app.channel === 'nightly')) {
      if (app.bundleId !== 'com.kdt.livecontainer' && !(isCombinedLiveContainer(app) && !app.bundleId)) {
        throw new Error('combinedIdentityMismatch');
      }
      const repo = 'livecontainer/livecontainer';
      const checked = await this.releases.check(repo, null, null, 'nightly');
      const release = await verifyCombinedNightly(checked.release, url => this.websites.readPackage(url), app.combinedPackage);
      return [{ kind: 'github', url: 'https://github.com/LiveContainer/LiveContainer', repo,
        name: 'LiveContainer + SideStore', bundleId: 'com.kdt.livecontainer', release, reliable: true }];
    }
    if (manual && !manualRepo) {
      if (!manualURL) return [];
      const found = await this.#inspectURL(app, manualURL);
      return new URL(manualURL).hostname === 'repo.getzeus.app'
        ? found.filter(candidate => candidate.bundleId?.toLowerCase() === 'app.reiko.zeus') : found;
    }
    if (!manual) {
      result.push(...items.map(item => this.#catalogCandidate(app, item))
        .filter(candidate => candidate && candidate.url !== verified.get('com.stremio.pal').catalog));
      const urls = new Set([authoritative?.catalog, authoritative?.website, publicURL(app.developerURL)].filter(Boolean));
      for (const url of urls) if (!developerRepo || repository(url) !== developerRepo) result.push(...await this.#inspectURL(app, url));
    }
    let repositories = [];
    if (authoritative?.repo && (!manualRepo || manualRepo === authoritative.repo)) {
      repositories = [{ full_name: authoritative.repo, html_url: 'https://github.com/' + authoritative.repo,
        name: app.name, owner: { login: authoritative.repo.split('/')[0] } }];
    } else {
      const term = String(app.name ?? '').replace(/[^\p{L}\p{N} -]/gu, '').trim().slice(0, 60);
      if (manualRepo || developerRepo) repositories = await this.#github('repos/' + (manualRepo || developerRepo));
      else if (!result.length && term.length >= 2) {
        repositories = await this.#github('search/repositories?' + new URLSearchParams({ q: '"' + term + '" in:name', per_page: '12' }));
      }
    }
    const eligible = candidate => {
      const canonical = repository(candidate.full_name ?? '');
      return canonical && !candidate.private && !candidate.archived && githubURL(candidate.html_url) &&
        repository(candidate.html_url) === canonical && (supportedRepository(app, candidate) ||
          !!app.bundleId && (canonical === manualRepo || canonical === developerRepo || identity(candidate.name) === identity(appName)));
    };
    for (const repo of repositories.filter(eligible).sort((a, b) =>
      Number(supportedRepository(app, b)) - Number(supportedRepository(app, a))).slice(0, 2)) {
      const canonical = repository(repo.full_name);
      let release;
      try {
        const channel = app.channel ?? 'stable';
        const key = canonical + ':' + channel;
        const cached = this.#releaseCache.get(key);
        const update = await this.releases.check(canonical, cached?.release, cached?.feed, channel);
        this.#releaseCache.set(key, update);
        release = update.release ?? update.feed;
      } catch {}
      let packageMatched = false;
      if (release && (!supportedRepository(app, repo) || canonical === developerRepo)) {
        for (const asset of (release.assets ?? []).filter(asset => isAppIPA(asset.name) && publicURL(asset.url)).slice(0, 2)) {
          try {
            const metadata = await this.websites.check(asset.url, true);
            if (sameDiscoveryApp({ ...app, name: appName }, metadata)) { packageMatched = true; break; }
          } catch {}
        }
      }
      if (supportedRepository(app, repo) && (release || !manual && authoritative?.repo === canonical) || packageMatched) result.push({ kind: 'github', url: repo.html_url, repo: canonical, name: app.name,
        developer: repo.owner?.login, iconURL: publicURL(repo.owner?.avatar_url), release,
        reliable: authoritative?.repo === canonical || (packageMatched && canonical === developerRepo && repo.fork !== true),
        bundleId: authoritative?.repo === canonical || packageMatched ? app.bundleId : undefined });
      if (!manual && publicURL(repo.homepage)) result.push(...await this.#inspectURL(app, repo.homepage));
    }
    return [...new Map(result.map(candidate => [candidate.url, candidate])).values()];
  }
}
import { isCombinedLiveContainer, isCombinedNightlyIPA, verifyCombinedNightly } from './nightly.mjs';
