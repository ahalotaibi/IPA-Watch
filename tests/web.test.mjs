import assert from 'node:assert/strict';
import { readFile, access } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';
import { repository, status } from '../web/core.mjs';
import { rateLimit, ReleaseClient } from '../web/releases.mjs';

test('accepts canonical public repository inputs and rejects other paths', () => {
  for (const input of ['SideStore/SideStore', ' https://github.com/SideStore/SideStore.git/ ']) {
    assert.equal(repository(input), 'sidestore/sidestore');
  }
  for (const input of ['https://evil.example/a/b', 'a/..', 'a/.git', 'a/b/releases', 'a/b?x', 'a/b#x']) {
    assert.equal(repository(input), null);
  }
});

test('compares numeric versions, prereleases, and unknown tags', () => {
  const cases = [
    ['1.9', 'v1.10', 'update'], ['1.2', 'v1.2.0+build', 'current'], ['2.0', '1.9', 'ahead'],
    ['1.0-rc.2', '1.0-rc.10', 'update'], ['1.0-rc.10', '1.0', 'update'],
    ['1.0-alpha', '1.0-2', 'ahead'], ['', '1.0', 'unknown'],
    ['nightly-2', 'nightly-1', 'unknown'], ['nightly', 'nightly', 'current'],
    ['9007199254740992', '9007199254740993', 'update']
  ];
  for (const [installed, latest, expected] of cases) assert.equal(status(installed, latest), expected);
});

test('reads stable release and filters assets to GitHub IPA links', async () => {
  const client = new ReleaseClient(async url => {
    assert.equal(url, 'https://api.github.com/repos/owner/repo/releases/latest');
    return Response.json({
      tag_name: 'v2', html_url: 'https://github.com/owner/repo/releases/tag/v2',
      assets: [
        { name: 'App.IPA', browser_download_url: 'https://github.com/owner/repo/releases/download/v2/App.IPA' },
        { name: 'Readme.txt', browser_download_url: 'https://github.com/other' },
        { name: 'Other.ipa', browser_download_url: 'https://elsewhere.example/app.ipa' }
      ]
    });
  });
  const { release: result } = await client.check('owner/repo');
  assert.equal(result.tag, 'v2');
  assert.deepEqual(result.assets.map(asset => asset.name), ['App.IPA']);
  assert.ok(Number.isFinite(Date.parse(result.checked)));
});

test('reports GitHub release, rate limit, and service errors', async () => {
  for (const [code, headers, message] of [
    [404, {}, 'missing'], [403, { 'x-ratelimit-remaining': '0' }, 'limited'],
    [429, {}, 'limited'], [500, {}, 'failed'], [401, {}, 'unauthorized'], [403, {}, 'forbidden']
  ]) {
    const client = new ReleaseClient(async () => new Response('', { status: code, headers }));
    await assert.rejects(client.check('a/b'), { message });
  }
});

test('uses quota and retry headers, including secondary limits and successful exhaustion', () => {
  const now = Date.UTC(2026, 0, 1);
  const reset = now + 120_000;
  assert.deepEqual(rateLimit(new Headers({
    'x-ratelimit-remaining': '0', 'x-ratelimit-reset': String(reset / 1000), 'retry-after': '30'
  }), 200, '', now), { limited: false, retryAt: reset });
  assert.deepEqual(rateLimit(new Headers({
    'retry-after': new Date(reset).toUTCString(), 'x-ratelimit-remaining': '7'
  }), 403, '', now), { limited: true, retryAt: reset });
  assert.deepEqual(rateLimit(new Headers(), 403, 'secondary rate limit', now),
    { limited: true, retryAt: now + 60_000 });
});

test('shares concurrent requests, uses fresh data and revalidates with an ETag', async () => {
  let now = Date.UTC(2026, 0, 1), calls = 0;
  const client = new ReleaseClient(async (_url, options) => {
    calls++;
    assert.equal(options.headers.Authorization, 'Bearer test_token');
    assert.equal(options.redirect, 'error');
    if (calls === 1) return Response.json({
      tag_name: 'v2', html_url: 'https://github.com/a/b/releases/tag/v2', assets: []
    }, { headers: { etag: '"release-v2"' } });
    assert.equal(options.headers['If-None-Match'], '"release-v2"');
    return new Response(null, { status: 304 });
  }, () => now);
  client.setToken('test_token');
  const firstCheck = client.check('A/B');
  assert.equal(client.check('a/b'), firstCheck);
  const { release: cached } = await firstCheck;
  assert.equal((await client.check('a/b', cached)).release, cached);
  assert.equal(calls, 1);
  now += 901_000;
  const { release: revalidated } = await client.check('a/b', cached);
  assert.equal(calls, 2);
  assert.equal(revalidated.tag, cached.tag);
  assert.equal(Date.parse(revalidated.checked), now);
});

test('backs off across repos while public Atom requests omit the token', async () => {
  const now = Date.UTC(2026, 0, 1);
  const apiCalls = [], feedCalls = [];
  const client = new ReleaseClient(async (url, options) => {
    if (url.startsWith('https://api.github.com/')) {
      apiCalls.push(url);
      return new Response('', { status: 429, headers: { 'retry-after': '120' } });
    }
    feedCalls.push(url);
    assert.equal(options.headers, undefined);
    assert.equal(options.credentials, 'omit');
    return new Response('<feed/>');
  }, () => now, (_text, repo) => ({ tag: 'v2-rc', url: `https://github.com/${repo}/releases/tag/v2-rc`,
    checked: new Date(now).toISOString(), assets: [] }));
  client.setToken('test_token');
  const [one, two] = await Promise.all([client.check('a/b'), client.check('c/d')]);
  assert.equal(apiCalls.length, 1);
  assert.equal(feedCalls.length, 2);
  assert.equal(one.warning.retryAt, now + 120_000);
  assert.equal(two.feed.tag, 'v2-rc');
  assert.equal((await client.check('a/b', null, one.feed)).feed, one.feed);
  assert.equal(feedCalls.length, 2);
});

test('does not repeat a feed request blocked by browser CORS', async () => {
  const urls = [];
  const client = new ReleaseClient(async url => {
    urls.push(url);
    if (url.startsWith('https://github.com/')) throw new TypeError('Failed to fetch');
    return new Response('', { status: 429 });
  });
  await assert.rejects(client.check('a/b'), { message: 'limited' });
  await assert.rejects(client.check('c/d'), { message: 'limited' });
  assert.equal(urls.length, 2);
});

test('calls the browser fetch function with its global receiver', async () => {
  const original = globalThis.fetch;
  globalThis.fetch = function () {
    assert.equal(this, globalThis);
    return Promise.resolve(new Response('', { status: 404 }));
  };
  try {
    await assert.rejects(new ReleaseClient().check('a/b'), { message: 'missing' });
  } finally {
    globalThis.fetch = original;
  }
});

test('PWA precaches its local files and uses relative manifest paths', async () => {
  let install;
  const root = new URL('../web/', import.meta.url);
  vm.runInNewContext(await readFile(new URL('sw.js', root), 'utf8'), {
    self: {
      addEventListener: (name, callback) => { if (name === 'install') install = callback; },
      skipWaiting: async () => {}
    },
    caches: { open: async () => ({ addAll: files => Promise.all(files.map(file => access(new URL(file, root)))) }) }
  });
  let work;
  install({ waitUntil: promise => { work = promise; } });
  await work;
  const manifest = JSON.parse(await readFile(new URL('manifest.webmanifest', root), 'utf8'));
  assert.equal(manifest.scope, './');
  assert.equal(manifest.start_url, './');
  for (const icon of manifest.icons) {
    const png = await readFile(new URL(icon.src, root));
    assert.equal(png.readUInt32BE(16) + 'x' + png.readUInt32BE(20), icon.sizes);
  }
});
