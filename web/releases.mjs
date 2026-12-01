import { githubURL, repository } from './core.mjs';

const apiTTL = 15 * 60_000;
const feedTTL = 5 * 60_000;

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
  return { limited, retryAt: until || now + 60_000 };
}

function atomRelease(xml, repo, now) {
  const document = new DOMParser().parseFromString(xml, 'application/xml');
  const namespace = 'http://www.w3.org/2005/Atom';
  if (document.documentElement.localName !== 'feed' ||
      document.documentElement.namespaceURI !== namespace) throw releaseError('failed');
  for (const entry of document.documentElement.children) {
    if (entry.localName !== 'entry' || entry.namespaceURI !== namespace) continue;
    for (const link of entry.children) {
      if (link.localName !== 'link' || link.namespaceURI !== namespace) continue;
      const rel = link.getAttribute('rel');
      const url = link.getAttribute('href');
      if (rel && rel !== 'alternate' || !githubURL(url)) continue;
      const path = new URL(url).pathname;
      const marker = '/releases/tag/';
      const index = path.indexOf(marker);
      if (index < 0 || path.slice(0, index).toLowerCase() !== '/' + repo) continue;
      const tag = decodeURIComponent(path.slice(index + marker.length));
      if (tag) return { tag, url, assets: [], checked: new Date(now).toISOString() };
    }
  }
  throw releaseError('missing');
}

export class ReleaseClient {
  #token = '';
  #queue = Promise.resolve();
  #pending = new Map();
  #feedUnavailable = false;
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

  check(repo, cached, feed) {
    const key = repository(repo);
    if (!key) return Promise.reject(releaseError('missing'));
    if (this.#pending.has(key)) return this.#pending.get(key);
    const work = this.#queue.then(() => this.#check(key, cached, feed));
    this.#queue = work.catch(() => {});
    const tracked = work.finally(() => this.#pending.delete(key));
    this.#pending.set(key, tracked);
    return tracked;
  }

  async #check(repo, cached, feed) {
    const now = this.clock();
    if (fresh(cached, now, apiTTL)) return { release: cached };
    let warning;
    try {
      if (this.blockedUntil > now) throw releaseError('limited', this.blockedUntil);
      return { release: await this.#request(repo, cached) };
    } catch (error) {
      warning = ['limited', 'missing', 'unauthorized', 'forbidden'].includes(error.message)
        ? error : releaseError('failed');
      if (['unauthorized', 'forbidden', 'missing'].includes(warning.message)) throw warning;
    }

    if (fresh(feed, now, feedTTL)) return { feed, warning };
    if (this.#feedUnavailable) throw warning;
    try {
      const response = await this.fetcher(`https://github.com/${repo}/releases.atom`, {
        credentials: 'omit', signal: AbortSignal.timeout(5000)
      });
      if (!response.ok) throw warning;
      return { feed: this.parseAtom(await response.text(), repo, this.clock()), warning };
    } catch (error) {
      // A browser usually reports CORS denial as a network TypeError. Avoid repeating it for every repo.
      if (error instanceof TypeError) this.#feedUnavailable = true;
      throw warning;
    }
  }

  async #request(repo, cached) {
    const headers = { Accept: 'application/vnd.github+json' };
    if (this.#token) headers.Authorization = `Bearer ${this.#token}`;
    if (cached?.etag) headers['If-None-Match'] = cached.etag;
    const response = await this.fetcher(`https://api.github.com/repos/${repo}/releases/latest`, {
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
    const data = await response.json();
    if (typeof data.tag_name !== 'string' || !data.tag_name || !githubURL(data.html_url)) throw releaseError('failed');
    return {
      tag: data.tag_name, url: data.html_url, checked: new Date(now).toISOString(),
      etag: response.headers.get('etag'),
      assets: (data.assets ?? []).filter(item => /\.ipa$/i.test(item.name) && githubURL(item.browser_download_url))
        .map(item => ({ name: item.name, url: item.browser_download_url }))
    };
  }
}
