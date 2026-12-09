import { githubURL, repository, versionParts, isRyukGramRepository } from './core.mjs';
import { isAppIPA } from './imports.mjs';
import { commitHash, sameCommit, rollingRelease, enrichRolling } from './nightly.mjs';

const apiTTL = 15 * 60_000;
const feedTTL = 5 * 60_000;
export const channels = ['stable', 'beta', 'nightly'];

export function matchesChannel(tag, channel, prerelease, title = '', repo = '') {
  if (typeof tag !== 'string' || !tag.trim()) return false;
  if (/\b(?:do not use|withdrawn|recalled|yanked)\b/i.test(title)) return false;
  // Build metadata does not change a version's release channel.
  const iTorrentVersion = repo.toLowerCase() === 'xitrix/itorrent' && /^v?(\d+(?:\.\d+)+)-\d+$/.exec(tag)?.[1];
  const version = (iTorrentVersion || versionParts(tag)?.version || tag).split('+', 1)[0];
  const development = /(?:^|[^a-z])(?:nightly|dev|canary|snapshot|experimental)(?=$|[^a-z])/i;
  const preview = /(?:^|[^a-z])(?:pre[-_. ]?release|preview|alpha|beta|rc|release[-_. ]?candidate|testflight)(?=$|[^a-z])/i;
  const isNightly = development.test(tag.split('+', 1)[0]) || development.test(title);
  if (isNightly) return channel === 'nightly';
  const isBeta = prerelease === true || preview.test(tag.split('+', 1)[0]) || preview.test(title) ||
    /^v?\d+(?:\.\d+)*-/i.test(version) || /^v?\d+(?:[._]\d+)*[ab]\d*$/i.test(version);
  if (isBeta) return channel === 'beta';
  // Public fallbacks don't provide GitHub's prerelease flag. Accept a clear version tag there.
  return channel === 'stable' && (prerelease === false || /^v?\d+(?:[._]\d+)*(?:[a-z]\d*)?$/i.test(version));
}

function fresh(release, now, ttl) {
  const age = now - Date.parse(release?.checked);
  return age >= 0 && age < ttl;
}

function releaseError(key, retryAt = 0) {
  return Object.assign(new Error(key), { retryAt });
}

export function rateLimit(headers, status, message, now) {
  const exhausted = headers.get('x-ratelimit-remaining')?.trim() === '0';
  const retryAfter = headers.get('retry-after')?.trim();
  const limited = status === 429 || status === 403 &&
    (exhausted || Boolean(retryAfter) || /rate limit/i.test(message));
  if (!limited && !exhausted) return null;
  const epochSeconds = headers.get('x-ratelimit-reset')?.trim();
  const reset = exhausted && /^\d+$/.test(epochSeconds ?? '') ? Number(epochSeconds) * 1000 : 0;
  const retry = !retryAfter ? 0 : /^\d+$/.test(retryAfter)
    ? now + Number(retryAfter) * 1000 : Date.parse(retryAfter);
  const until = Math.max(...[reset, retry].filter(value => Number.isFinite(value) && value > now), 0);
  if (!until && !limited && reset > 0 && reset <= now) return null;
  return { limited, retryAt: until || now + 60_000 };
}

export function releaseTag(url, repo) {
  if (!githubURL(url)) return null;
  const path = new URL(url).pathname;
  const marker = '/releases/tag/';
  const index = path.indexOf(marker);
  if (index < 0 || path.slice(0, index).toLowerCase() !== '/' + repo) return null;
  try { return decodeURIComponent(path.slice(index + marker.length)) || null; }
  catch { return null; }
}

export function atomRelease(xml, repo, now, channel) {
  const document = new DOMParser().parseFromString(xml, 'application/xml');
  const namespace = 'http://www.w3.org/2005/Atom';
  if (document.documentElement.localName !== 'feed' ||
      document.documentElement.namespaceURI !== namespace) throw releaseError('failed');
  for (const entry of document.documentElement.children) {
    if (entry.localName !== 'entry' || entry.namespaceURI !== namespace) continue;
    const title = [...entry.children].find(child => child.localName === 'title' &&
      child.namespaceURI === namespace)?.textContent ?? '';
    for (const link of entry.children) {
      if (link.localName !== 'link' || link.namespaceURI !== namespace) continue;
      const rel = link.getAttribute('rel');
      const url = link.getAttribute('href');
      if (rel && rel !== 'alternate') continue;
      const tag = releaseTag(url, repo);
      if (matchesChannel(tag, channel, undefined, title, repo)) {
        return { tag, url, channel, source: 'atom', assets: [], checked: new Date(now).toISOString() };
      }
    }
  }
  throw releaseError('missing');
}

export class ReleaseClient {
  #token = '';
  #queue = Promise.resolve();
  #pending = new Map();
  #feedUnavailable = false;
  #redirectUnavailable = false;
  #comparisons = new Map();
  blockedUntil = 0;

  constructor(fetcher = globalThis.fetch.bind(globalThis), clock = Date.now, parseAtom = atomRelease) {
    this.fetcher = fetcher;
    this.clock = clock;
    this.parseAtom = parseAtom;
  }

  get hasToken() { return this.#token !== ''; }

  setToken(token) {
    this.#token = token;
    this.blockedUntil = 0;
  }

  async testToken() {
    if (!this.#token) throw releaseError('unauthorized');
    const response = await this.fetcher('https://api.github.com/rate_limit', {
      headers: { Accept: 'application/vnd.github+json', Authorization: 'Bearer ' + this.#token },
      cache: 'no-store', credentials: 'omit', redirect: 'error', signal: AbortSignal.timeout(10000)
    });
    if (response.status === 401) throw releaseError('unauthorized');
    if (response.status === 429 || response.status === 403 && response.headers.get('x-ratelimit-remaining') === '0') {
      throw releaseError('limited');
    }
    if (response.status === 403) throw releaseError('forbidden');
    if (!response.ok) throw releaseError('failed');
    const quota = (await response.json()).resources?.core;
    if (!quota || ![quota.limit, quota.remaining, quota.reset].every(Number.isFinite)) throw releaseError('failed');
    return quota;
  }

  check(repo, cached, feed, channel = 'stable', refresh = false) {
    const canonical = repository(repo);
    if (!canonical || !channels.includes(channel)) return Promise.reject(releaseError('missing'));
    const key = canonical + ':' + channel;
    if (this.#pending.has(key)) return this.#pending.get(key);
    const work = this.#queue.then(() => this.#check(canonical, cached, feed, channel, refresh));
    this.#queue = work.catch(() => {});
    const tracked = work.finally(() => this.#pending.delete(key));
    this.#pending.set(key, tracked);
    return tracked;
  }

  async #check(repo, cached, feed, channel, refresh) {
    const now = this.clock();
    if (this.blockedUntil <= now) this.blockedUntil = 0;
    const current = cached?.channel === channel ? cached : undefined;
    if (!refresh && fresh(current, now, apiTTL)) return { release: current };
    let warning;
    try {
      if (this.blockedUntil > now) throw releaseError('limited', this.blockedUntil);
      return { release: await this.#request(repo, current, channel) };
    } catch (error) {
      warning = ['limited', 'missing', 'unauthorized', 'forbidden'].includes(error.message)
        ? error : releaseError('failed');
      if (['unauthorized', 'forbidden'].includes(warning.message)) throw warning;
    }

    if (feed?.channel === channel && fresh(feed, now, feedTTL)) return { feed, warning };
    if (!this.#feedUnavailable && warning.message !== 'missing') {
      try {
        const response = await this.fetcher(`https://github.com/${repo}/releases.atom`, {
          credentials: 'omit', signal: AbortSignal.timeout(5000)
        });
        if (response.ok) return { feed: this.parseAtom(await response.text(), repo, this.clock(), channel), warning };
      } catch (error) {
        // A browser usually reports CORS denial as a network TypeError.
        if (error instanceof TypeError) this.#feedUnavailable = true;
      }
    }
    if (channel === 'stable' && !this.#redirectUnavailable && warning.message !== 'missing') {
      try {
        const response = await this.fetcher(`https://github.com/${repo}/releases/latest`, {
          method: 'HEAD', credentials: 'omit', signal: AbortSignal.timeout(5000)
        });
        const tag = response.redirected && response.ok ? releaseTag(response.url, repo) : null;
        if (matchesChannel(tag, channel, undefined, '', repo)) {
          return { feed: { tag, url: response.url, assets: [], channel, source: 'redirect',
            checked: new Date(this.clock()).toISOString() }, warning };
        }
      } catch (error) {
        if (error instanceof TypeError) this.#redirectUnavailable = true;
      }
    }
    throw warning;
  }

  async verifyRolling(repo, release, value) {
    const base = commitHash(value);
    const head = commitHash(release?.rolling?.commit);
    if (!base || !head || sameCommit(base, head) || !repository(repo)) return release;
    const key = repo + ':' + base + ':' + head;
    if (release.rolling.comparedFrom === base && release.rolling.relation) return release;
    if (this.blockedUntil > this.clock()) return release;
    let relation = this.#comparisons.get(key);
    if (!relation) {
      try {
        const headers = { Accept: 'application/vnd.github+json' };
        if (this.#token) headers.Authorization = 'Bearer ' + this.#token;
        const response = await this.fetcher('https://api.github.com/repos/' + repo + '/compare/' + base + '...' + head + '?per_page=1',
          { headers, credentials: 'omit', redirect: 'error', signal: AbortSignal.timeout(6500) });
        const rate = rateLimit(response.headers, response.status, '', this.clock());
        if (rate) this.blockedUntil = rate.retryAt;
        if (!response.ok) return release;
        const data = await response.json();
        if (['ahead', 'behind', 'diverged', 'identical'].includes(data.status)) {
          relation = data.status;
          this.#comparisons.set(key, relation);
        }
      } catch {}
    }
    return relation ? { ...release, rolling: { ...release.rolling, comparedFrom: base, relation } } : release;
  }

  async #request(repo, cached, channel) {
    const headers = { Accept: 'application/vnd.github+json' };
    if (this.#token) headers.Authorization = `Bearer ${this.#token}`;
    if (cached?.etag) headers['If-None-Match'] = cached.etag;
    const response = await this.fetcher(`https://api.github.com/repos/${repo}/releases?per_page=100`, {
      headers, cache: 'no-store', credentials: 'omit', redirect: this.#token ? 'error' : 'follow',
      signal: AbortSignal.timeout(10000)
    });
    const message = response.status === 403
      ? (await response.json().catch(() => ({})))?.message : '';
    const now = this.clock();
    const rate = rateLimit(response.headers, response.status, message ?? '', now);
    if (rate) this.blockedUntil = rate.retryAt;
    if (rate?.limited) throw releaseError('limited', rate.retryAt);
    if (response.status === 304 && cached) {
      return { ...cached, checked: new Date(now).toISOString() };
    }
    if (response.status === 401) throw releaseError('unauthorized');
    if (response.status === 403) throw releaseError('forbidden');
    if (response.status === 404) throw releaseError('missing');
    if (!response.ok) throw releaseError('failed');
    const releases = await response.json();
    if (!Array.isArray(releases)) throw releaseError('failed');
    const data = releases.find(item => !item.draft && githubURL(item.html_url) &&
      matchesChannel(item.tag_name, channel, item.prerelease === true, item.name ?? '', repo));
    if (!data) throw releaseError('missing');
    let baseVersion;
    if (isRyukGramRepository(repo)) {
      const versions = new Set((data.assets ?? []).filter(asset => githubURL(asset.browser_download_url))
        .map(asset => /^RyukGram_(\d+(?:\.\d+)+)_IG(\d+(?:\.\d+)+)_(?:rootful|roothide|rootless)\.deb$/i.exec(asset.name))
        .filter(match => match && match[1] === versionParts(data.tag_name)?.version)
        .map(match => match[2]));
      if (versions.size === 1) [baseVersion] = versions;
    }
    const assets = (data.assets ?? []).filter(item => isAppIPA(item.name) && githubURL(item.browser_download_url))
      .map(item => ({ name: item.name, url: item.browser_download_url,
        ...(item.id ? { assetID: item.id } : {}), ...(item.digest ? { digest: item.digest } : {}),
        ...(item.updated_at ? { updatedAt: item.updated_at } : {}) }));
    let rolling;
    if (channel === 'nightly') {
      rolling = rollingRelease(data, repo, assets);
      const previous = cached?.rolling;
      if (rolling.fingerprint && previous?.fingerprint === rolling.fingerprint &&
          ((previous.version && previous.build) || now - (previous.metadataChecked ?? 0) < 1_800_000)) {
        rolling = previous;
      } else {
        rolling = await enrichRolling(rolling, this.fetcher);
        rolling.metadataChecked = now;
      }
    }
    return {
      ...(baseVersion ? { baseVersion } : {}), ...(rolling ? { rolling } : {}),
      tag: data.tag_name, url: data.html_url, checked: new Date(now).toISOString(),
      etag: response.headers.get('etag'), channel, assets
    };
  }
}
