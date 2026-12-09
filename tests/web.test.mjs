import assert from 'node:assert/strict';
import { readFile, access } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';
import { repository, status } from '../web/core.mjs';
import { matchesChannel, rateLimit, ReleaseClient } from '../web/releases.mjs';
import { bulkRepositories, bulkSourceURLs, isAppIPA, linkImportedRepository, normalizeSource } from '../web/imports.mjs';
import { inspectIPA } from '../web/ipa.mjs';
import { publishedMetadata, WebsiteClient, websitePage } from '../web/website.mjs';
import { applyFolderEdit, folderDuplicateNames, folderPickerApps, groupFolderApps, pruneFolderApps, removeFolder } from '../web/folders.mjs';
import { aboutWords, folderWords } from '../web/string-tables.mjs';
import { appVersionDisplay } from '../web/version.mjs';
import { CatalogError, catalogSummary, readCatalog, readCatalogFile } from '../web/catalogs.mjs';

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
    assert.equal(url, 'https://api.github.com/repos/owner/repo/releases?per_page=100');
    return Response.json([{
      tag_name: 'v2', html_url: 'https://github.com/owner/repo/releases/tag/v2',
      assets: [
        { name: 'App.IPA', browser_download_url: 'https://github.com/owner/repo/releases/download/v2/App.IPA' },
        { name: 'Readme.txt', browser_download_url: 'https://github.com/other' },
        { name: 'Other.ipa', browser_download_url: 'https://elsewhere.example/app.ipa' }
      ]
    }]);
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
    if (calls === 1) return Response.json([{
      tag_name: 'v2', html_url: 'https://github.com/a/b/releases/tag/v2', assets: []
    }], { headers: { etag: '"release-v2"' } });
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
  }, () => now, (_text, repo, _checked, channel) => ({ tag: 'v2', channel, url: `https://github.com/${repo}/releases/tag/v2`,
    checked: new Date(now).toISOString(), assets: [] }));
  client.setToken('test_token');
  const [one, two] = await Promise.all([client.check('a/b'), client.check('c/d')]);
  assert.equal(apiCalls.length, 1);
  assert.equal(feedCalls.length, 2);
  assert.equal(one.warning.retryAt, now + 120_000);
  assert.equal(two.feed.tag, 'v2');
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
  assert.equal(urls.length, 3);
});

test('selects a stable release from real SideStore and LiveContainer entries', async () => {
  const samples = JSON.parse(await readFile(new URL('./fixtures/release-channels.json', import.meta.url), 'utf8'));
  for (const { repo, stable, entries } of samples) {
    assert.equal(entries.find(item => matchesChannel(item.tag, 'stable', undefined, item.title))?.tag, stable);
    const client = new ReleaseClient(async () => Response.json(entries.filter(item => item.tag !== 'altstore-design-backup').map(item => ({
      tag_name: item.tag, name: item.title, html_url: item.url, draft: false,
      prerelease: ['nightly', 'alpha'].includes(item.tag), assets: []
    }))));
    assert.equal((await client.check(repo)).release.tag, stable);
    assert.equal((await client.check(repo, null, null, 'nightly')).release.tag, 'nightly');
    if (repo === 'sidestore/sidestore') {
      assert.equal((await client.check(repo, null, null, 'beta')).release.tag, '0.7.0-alpha');
    }
  }
  for (const tag of ['v2.0.0-beta.2', 'v2.0alpha2', '2.0.0-rc.1', '2.0rc1', 'nightly', '2.0.0-preview', '2.3.3b']) {
    assert.equal(matchesChannel(tag, 'stable', false), false, tag);
  }
  assert.ok(matchesChannel('v2.0.0+beta-builder', 'stable'));
  assert.equal(matchesChannel('2.0.0', 'stable', true), false);
});

test('validates stable redirect targets and skips them for other channels', async () => {
  let redirects = 0;
  const client = new ReleaseClient(async (url, options) => {
    if (url.startsWith('https://api.github.com/')) return new Response('', { status: 429 });
    if (url.endsWith('.atom')) return new Response('', { status: 404 });
    redirects++;
    assert.equal(options.method, 'HEAD');
    return { ok: true, redirected: true,
      url: url.replace('/releases/latest', url.includes('/side/') ? '/releases/tag/v2-alpha' : '/releases/tag/v2') };
  });
  await assert.rejects(client.check('side/app'), { message: 'limited' });
  assert.equal((await client.check('live/app')).feed.source, 'redirect');
  await assert.rejects(client.check('live/app', null, null, 'beta'), { message: 'limited' });
  assert.equal(redirects, 2);
});

test('retries after the cooldown and ignores an expired reset on success', async () => {
  let now = Date.UTC(2026, 0, 1), requests = 0;
  const client = new ReleaseClient(async url => {
    if (!url.startsWith('https://api.github.com/')) return new Response('', { status: 404 });
    requests++;
    if (requests === 1) return new Response('', { status: 429, headers: { 'retry-after': '1' } });
    return Response.json([{ tag_name: 'v2', html_url: 'https://github.com/a/b/releases/tag/v2', assets: [] }],
      { headers: { 'x-ratelimit-remaining': '0', 'x-ratelimit-reset': String((now - 1000) / 1000) } });
  }, () => now);
  await assert.rejects(client.check('a/b'), { message: 'limited' });
  await assert.rejects(client.check('a/b'), { message: 'limited' });
  assert.equal(requests, 1);
  now += 1000;
  assert.equal((await client.check('a/b')).release.tag, 'v2');
  assert.equal(requests, 2);
  assert.equal(client.blockedUntil, 0);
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

test('bulk imports canonical repositories and filters test packages', () => {
  assert.deepEqual(bulkRepositories('SideStore/SideStore\nhttps://github.com/LiveContainer/LiveContainer.git sideStore/SideStore;garbage'),
    ['sidestore/sidestore', 'livecontainer/livecontainer']);
  for (const name of ['iCTRLUITests-Runner.ipa', 'Runner.ipa', 'App-Tests.ipa', 'app.txt']) {
    assert.equal(isAppIPA(name), false, name);
  }
  assert.equal(isAppIPA('iCTRL.ipa'), true);
  assert.equal(isAppIPA('LiveContainer+SideStore.ipa'), true);
});

test('imports modern and legacy AltStore source apps without unsafe assets', () => {
  const apps = normalizeSource({ apps: [
    { name: 'Sample', bundleIdentifier: 'org.example.Modern', iconURL: '/icon.png',
      versions: [{ version: '3', downloadURL: '/UITests-Runner.ipa' }, { version: '2', downloadURL: '/Sample.ipa' }] },
    { name: 'Legacy', bundleIdentifier: 'org.example.legacy', version: '1.2', downloadURL: 'https://alt.example/app.ipa' },
    { name: 'Sample', bundleIdentifier: 'org.example.modern' },
    { name: 'Unsafe', bundleIdentifier: 'org.example.unsafe', version: '9', downloadURL: 'javascript:alert(1)' }
  ] }, 'https://alt.example/catalog.json');
  assert.equal(apps.length, 3);
  assert.equal(apps[0].latest.tag, '2');
  assert.equal(apps[0].latest.assets[0].url, 'https://alt.example/Sample.ipa');
  assert.equal(apps[0].iconURL, 'https://alt.example/icon.png');
  assert.equal(apps[1].latest.tag, '1.2');
  assert.equal(apps[2].latest, null);
});

test('reads an IPA binary plist and embedded icon without extracting files', async () => {
  const file = new Blob([await readFile(new URL('./fixtures/sample.ipa', import.meta.url))]);
  const info = await inspectIPA(file);
  assert.equal(info.name, 'Demo Watch');
  assert.equal(info.bundleId, 'org.example.watch');
  assert.equal(info.importedVersion, '2.3.4');
  assert.match(info.icon, /^data:image\/png;base64,/);
  await assert.rejects(inspectIPA(new Blob(['not a zip'])), { message: 'ipaInvalid' });
});

test('linking imported metadata preserves the existing tracked repository and installed version', () => {
  const existing = { repo: 'a/b', installed: '1.5', channel: 'beta', latest: { tag: '2.0' } };
  const imported = { key: 'ipa:org.example', provider: 'ipa', bundleId: 'org.example',
    name: 'Example', installed: '', importedVersion: '1.6' };
  const tracked = [existing, imported];
  assert.equal(linkImportedRepository(tracked, imported, 'a/b'), existing);
  assert.deepEqual(tracked, [{ repo: 'a/b', installed: '1.5', channel: 'beta',
    latest: { tag: '2.0' }, bundleId: 'org.example', name: 'Example', icon: undefined, importedVersion: '1.6' }]);
});

test('tracks ESign Reborn through its published update JSON', async () => {
  const data = JSON.parse(await readFile(new URL('./fixtures/esign-website.json', import.meta.url), 'utf8'));
  const requested = [];
  const client = new WebsiteClient(async url => {
    requested.push(url);
    return Response.json(data);
  });
  const release = await client.check('https://esignreborn.com/');
  assert.deepEqual(requested, ['https://esignreborn.com/source.json']);
  assert.equal(release.name, 'ESign Reborn');
  assert.equal(release.version, '7.1.4');
  assert.equal(release.bundleId, 'dev.esignreborn.app');
  assert.equal(release.asset.url, 'https://downloads.esignreborn.com/ESignReborn-7.1.4.ipa');
});

test('uses explicit website metadata and refuses filename and ambiguous link guesses', async () => {
  const page = websitePage('<title>My app</title><a href="/App-99.9.ipa">Download</a>', 'https://example.com/');
  assert.equal(page.version, null);
  assert.equal(page.asset.url, 'https://example.com/App-99.9.ipa');
  const ambiguous = websitePage('<a href="/a.ipa">A</a><a href="/b.ipa">B</a>', 'https://example.com/');
  assert.equal(ambiguous.asset, null);
  const result = websitePage('<script type="application/ld+json">{"@type":"SoftwareApplication","softwareVersion":"2.4.1","downloadUrl":"/release.ipa"}</script>',
    'https://example.com/');
  assert.equal(result.version, '2.4.1');
  assert.equal(result.asset.url, 'https://example.com/release.ipa');
  assert.equal(publishedMetadata({ apps: [{ name: 'A' }, { name: 'B' }] }, 'https://example.com/source.json'), null);
  const bad = new WebsiteClient(async () => { throw new TypeError('CORS'); });
  const unknown = await bad.check('https://example.com/App-99.9.ipa');
  assert.equal(unknown.version, undefined);
  assert.equal(unknown.asset.url, 'https://example.com/App-99.9.ipa');
});

test('website metadata for SysMetricMeasurement never invents a build', () => {
  const metadata = publishedMetadata({
    apps: [{
      name: 'SysMetricMeasurement',
      bundleIdentifier: 'com.example.sysmetricmeasurement',
      versions: [{
        version: '1.4.2',
        downloadURL: 'https://example.com/SysMetricMeasurement.ipa'
      }]
    }]
  }, 'https://sysmetricmeasurement.example/source.json', 'com.example.sysmetricmeasurement');
  assert.equal(metadata.version, '1.4.2');
  assert.equal(metadata.build, undefined);
});

test('reads a direct IPA version through validated byte ranges', async () => {
  const data = await readFile(new URL('./fixtures/sample.ipa', import.meta.url));
  const calls = [];
  const client = new WebsiteClient(async (url, options) => {
    calls.push({ url, options });
    if (options.method === 'HEAD') return new Response(null, { headers: { 'Content-Length': String(data.length) } });
    const [, first, last] = /^bytes=(\d+)-(\d+)$/.exec(options.headers.Range);
    return new Response(data.subarray(Number(first), Number(last) + 1), {
      status: 206, headers: { 'Content-Range': `bytes ${first}-${last}/${data.length}` }
    });
  });
  const release = await client.check('https://example.com/extensionless', true);
  assert.equal(release.name, 'Demo Watch');
  assert.equal(release.version, '2.3.4');
  assert.equal(release.asset.url, 'https://example.com/extensionless');
  assert.ok(calls.slice(1).every(call => call.options.headers.Range));
  assert.ok(calls.every(call => call.options.credentials === 'omit'));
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

test('iSH 1.3.2 build 494 requires explicit installation evidence', async () => {
  const { isInstalled, installationStatus, mergeInventory } = await import('../web/inventory.mjs');
  const catalog = { apps: [{ name: 'iSH', bundleIdentifier: 'app.ish.iSH', versions: [
    { version: '1.3.2', downloadURL: 'https://github.com/ish-app/ish/releases/download/builds/494/iSH.ipa' }
  ] }] };
  const items = normalizeSource(catalog);
  const app = items[0];
  assert.equal(app.latest.build, null);
  assert.equal(isInstalled(app), false);
  assert.throws(() => mergeInventory(items, catalog));
  mergeInventory(items, { installedApps: [{ bundleIdentifier: 'app.ish.iSH.resigned',
    originalBundleIdentifier: 'app.ish.iSH', installedVersion: '1.3.2', installedBuildVersion: '494' }] });
  assert.equal(items.length, 1);
  assert.equal(isInstalled(app), true);
  assert.equal(installationStatus(app, { ...app.latest, build: '494' }), 'current');
  assert.equal(installationStatus(app, { ...app.latest, build: '495' }), 'update');
  assert.equal(installationStatus(app, { tag: '1.3.3', build: '1' }), 'update');
  assert.equal(installationStatus({ ...app, installedBuild: null }, { ...app.latest, build: '495' }), 'buildUnverified');
  mergeInventory(items, { installedApps: [{ bundleIdentifier: 'com.example.unknown' }] });
  assert.equal(isInstalled(items[1]), true);
  assert.equal(installationStatus(items[1], app.latest), 'unknown');
});

test('Andarium tags normalize without turning numeric prereleases into builds', async () => {
  const { versionParts } = await import('../web/core.mjs');
  const { installationStatus, normalizeInstalled } = await import('../web/inventory.mjs');
  assert.deepEqual(versionParts('v1.2'), { version: '1.2', build: null });
  assert.deepEqual(versionParts('andarium-1.2'), { version: '1.2', build: null });
  assert.deepEqual(versionParts('andarium-1.2-19'), { version: '1.2', build: '19' });
  assert.deepEqual(versionParts('v1.2-19'), { version: '1.2-19', build: null });
  assert.equal(matchesChannel('andarium-1.2-19', 'stable'), true);
  assert.equal(matchesChannel('andarium-1.2-rc.2', 'stable'), false);
  const app = { installed: 'andarium-1.2-19' };
  normalizeInstalled(app);
  assert.deepEqual(app, { installed: '1.2', installedBuild: '19' });
  assert.equal(installationStatus(app, { tag: 'v1.3' }), 'update');
  assert.equal(installationStatus(app, { tag: 'andarium-1.2' }), 'buildUnverified');
  assert.equal(installationStatus(app, { tag: 'andarium-1.2-19' }), 'current');
  assert.equal(installationStatus(app, { tag: 'andarium-1.2-20' }), 'update');
  assert.equal(installationStatus({ installed: 'nightly' }, { tag: 'nightly' }), 'unknown');
});

test('RyukGram source and GitHub keep tweak, Instagram and build independent', async () => {
  const { installationStatus, normalizeInstalled, releaseVersions } = await import('../web/inventory.mjs');
  const source = { apps: [{
    name: 'RyukGram', bundleIdentifier: 'com.burbn.instagram', version: '456.0.0',
    subtitle: 'Instagram, supercharged with RyukGram · by @axryuk · RyukGram v1.6.0',
    versions: [{ version: '456.0.0', localizedDescription: '# [release] RyukGram v1.6.0',
      downloadURL: 'https://source.ryuksign.com/ipas/7df9c5576919b003ebdb.ipa' }]
  }] };
  const app = normalizeSource(source, 'https://source.ryuksign.com/')[0];
  assert.equal(app.latest.tweakVersion, '1.6.0');
  assert.equal(app.latest.tag, '456.0.0');
  assert.equal(installationStatus({ ...app, installed: '456.0.0', installedTweak: '1.5.0' }, app.latest), 'update');
  assert.equal(installationStatus({ ...app, installed: '456.0.0' }, app.latest), 'unknown');
  assert.equal(installationStatus({ ...app, installed: '456.0.0', installedTweak: '1.6.0' }, app.latest), 'buildUnverified');
  assert.equal(installationStatus({ ...app, installed: '456.0.0', installedBuild: '42',
    installedTweak: '1.6.0', installedTweakBuild: '9' }, { ...app.latest, build: '42', tweakBuild: '9' }), 'current');
  const github = { repo: 'faroukbmiled/ryukgram', installed: 'v1.5.0' };
  normalizeInstalled(github);
  assert.equal(github.installed, '');
  assert.equal(github.installedTweak, '1.5.0');
  assert.equal(installationStatus(github, { tag: 'v1.6.0', baseVersion: '456.0.0' }), 'update');
  assert.equal(releaseVersions(github, { tag: 'v1.6.0' }).base, null);
});

test('manual refresh revalidates a fresh release and the token test only returns quota', async () => {
  const now = Date.parse('2026-01-01T00:00:00Z');
  let calls = 0;
  const client = new ReleaseClient(async (url, options) => {
    calls++;
    if (url.endsWith('/rate_limit')) {
      assert.equal(options.headers.Authorization, 'Bearer fixture-value');
      assert.equal(options.redirect, 'error');
      return new Response(JSON.stringify({ resources: { core: { limit: 5000, remaining: 4921, reset: 1767229200 } } }));
    }
    assert.equal(options.headers['If-None-Match'], '"fixture"');
    return new Response(null, { status: 304 });
  }, () => now);
  client.setToken('fixture-value');
  assert.equal((await client.testToken()).remaining, 4921);
  const cached = { tag: 'v1.0', etag: '"fixture"', checked: new Date(now - 1000).toISOString(),
    channel: 'stable', assets: [], url: 'https://github.com/example/app/releases/tag/v1.0' };
  await client.check('example/app', cached, null, 'stable');
  assert.equal(calls, 1);
  const result = await client.check('example/app', cached, null, 'stable', true);
  assert.equal(calls, 2);
  assert.equal(result.release.checked, new Date(now).toISOString());
  const rejected = new ReleaseClient(async () => new Response(null, { status: 401 }));
  rejected.setToken('fixture-rejected');
  await assert.rejects(() => rejected.testToken(), /unauthorized/);
});

test('catalogs distinguish variants and keep tracked entries when removed', async () => {
  const { inMyApps, canTrack, catalogGroup, removeCatalog, installationMatch } = await import('../web/inventory.mjs');
  const catalog = { name: 'Publisher catalog', apps: [
    { name: 'Instagram', bundleIdentifier: 'com.burbn.instagram' },
    { name: 'RyukGram', bundleIdentifier: 'com.burbn.instagram' }
  ] };
  const items = normalizeSource(catalog, 'https://one.example/apps.json');
  const another = normalizeSource(catalog, 'https://two.example/apps.json');
  assert.equal(items.length, 2);
  assert.notEqual(catalogGroup(items[0]), catalogGroup(another[0]));
  assert.equal(items.some(inMyApps), false);
  assert.equal(installationMatch(items, 'com.burbn.instagram'), null);
  assert.equal(installationMatch(items, 'com.burbn.instagram', 'RyukGram'), items[1]);
  items[1].trackedExplicit = items[1].monitorUpdates = true;
  assert.equal(canTrack(another[1], items), false);
  assert.equal(canTrack(items[0], items), true);
  const kept = removeCatalog(items, catalogGroup(items[0]));
  assert.deepEqual(kept.map(item => item.name), ['RyukGram']);
  assert.equal(kept[0].sourceMissing, true);
  assert.equal(kept[0].sourceURL, undefined);
  assert.equal(inMyApps(kept[0]), true);
});

test('source discovery finds the VidGrab publisher, retains iSH, and rejects bundle-only matches', async () => {
  const { SourceDiscovery, sameDiscoveryApp, supportedRepository } = await import('../web/discovery.mjs');
  const official = 'https://iamjhe08.github.io/repo/vidgrab-source.json';
  const app = { name: 'VidGrab', bundleId: 'com.t4mag0.vidgrab', developerName: 'T4MAG0' };
  const catalog = normalizeSource({ name: 'VidGrab', apps: [{
    ...app, bundleIdentifier: app.bundleId, version: '1.3.6c', developerName: 'T4MAG0',
    iconURL: 'https://iamjhe08.github.io/repo/icons/com.t4mag0.vidgrab-512.png',
    downloadURL: 'https://github.com/iamjhe08/VidGrab/releases/download/1.3.6c/VidGrab-1.3.6c.ipa'
  }] }, official);
  let searches = 0;
  const discovery = new SourceDiscovery({
    catalogs: { read: async url => url === official ? catalog : [] },
    websites: { check: async () => ({ bundleId: app.bundleId, name: 'Unrelated', version: '99' }) },
    releases: { check: async repo => ({ release: { tag: repo === 'ish-app/ish' ? 'builds/494' : '1.3.6c' } }) },
    fetcher: async () => { searches++; return new Response(JSON.stringify({ items: [] })); }
  });
  const matches = await discovery.find(app, []);
  assert.equal(matches[0].url, official);
  assert.equal(matches[0].developer, 'T4MAG0');
  assert.equal(matches[0].release.tag, '1.3.6c');
  assert.equal(matches[1].repo, 'iamjhe08/vidgrab');
  assert.equal(searches, 0);
  const [ish] = await discovery.find({ name: 'iSH', bundleId: 'app.ish.iSH' }, []);
  assert.equal(ish.repo, 'ish-app/ish');
  assert.equal(sameDiscoveryApp(app, { ...app, name: 'VidGrab Plus' }), false);
  assert.equal(sameDiscoveryApp(app, { ...app, developerName: 'Other publisher' }), false);
  const unrelated = { name: 'VidGrab', full_name: 'whoever/vidgrab', html_url: 'https://github.com/whoever/vidgrab' };
  assert.equal(supportedRepository(app, unrelated), false);
  const modified = { ...app, name: 'VidGrab Plus' };
  assert.deepEqual(await discovery.find(modified, catalog), []);
  assert.deepEqual(await discovery.find(modified, catalog), []);
  assert.equal(searches, 1);
  assert.deepEqual(await discovery.find(app, [], 'https://example.com/metadata.json'), []);
});

test('Zeus discovery accepts the official catalog and app.reiko.zeus identity only', async () => {
  const { SourceDiscovery } = await import('../web/discovery.mjs');
  const url = 'https://repo.getzeus.app/';
  const app = { name: 'Zeus', bundleId: 'app.reiko.zeus' };
  const catalog = normalizeSource({ name: 'Zeus', apps: [{
    name: 'Zeus', bundleIdentifier: 'app.reiko.zeus', version: '1.0',
    downloadURL: 'https://repo.getzeus.app/Zeus.ipa'
  }, {
    name: 'Zeus', bundleIdentifier: 'co.spookysoft.zeus', version: '1.0',
    downloadURL: 'https://repo.getzeus.app/OtherZeus.ipa'
  }] }, url);
  const discovery = new SourceDiscovery({
    catalogs: { read: async address => address === url ? catalog : [] },
    websites: {}, releases: {},
    fetcher: async () => { throw new TypeError('no network'); }
  });
  const matches = await discovery.find(app, [], url);
  assert.ok(matches.length > 0);
  for (const candidate of matches) assert.equal(candidate.bundleId, 'app.reiko.zeus');
});

test('MovieBoxPro is suggested once and is not a verified discovery feed', async () => {
  const app = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const discovery = await readFile(new URL('../web/discovery.mjs', import.meta.url), 'utf8');
  const group = app.match(/\['suggested-entertainment', \[(.*?)\]\]/)?.[1] ?? '';
  assert.equal((group.match(/'MovieBoxPro'/g) ?? []).length, 1);
  assert.doesNotMatch(discovery, /moviebox/i);
});

test('LiveContainer Nightly selects the artifact commit and rejects a divergent build', async () => {
  const { installationStatus } = await import('../web/inventory.mjs');
  let releases = 0, plists = 0, compares = 0;
  const commit = 'f7965ef83fe281f008de180c2ac4a90f093451f9';
  const url = 'https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer.ipa';
  const client = new ReleaseClient(async address => {
    if (address.includes('/compare/')) {
      compares++;
      assert.match(address, /9d6ea09\.\.\.f7965ef/);
      return new Response(JSON.stringify({ status: 'diverged' }));
    }
    if (address.includes('raw.githubusercontent.com')) {
      plists++;
      assert.ok(address.includes(commit));
      return new Response('<plist><dict><key>CFBundleShortVersionString</key><string>3.8.14</string><key>CFBundleVersion</key><string>3.8.14</string></dict></plist>');
    }
    if (address.endsWith('.json')) return new Response(null, { status: 403 });
    if (address.endsWith('.ipa')) throw new Error('An IPA download should not be needed');
    releases++;
    return new Response(JSON.stringify([{ id: 284, tag_name: 'nightly', name: 'Nightly Release @ 20261127',
      target_commitish: 'fd2d2b92b15acc53ae92027ac778ceeab0aa2628', body: '**Commit:** [' + commit + '](https://github.com/LiveContainer/LiveContainer/commit/' + commit + ')',
      html_url: 'https://github.com/LiveContainer/LiveContainer/releases/tag/nightly',
      assets: [{ id: 799719806, name: 'apps_nightly.json', browser_download_url: url.replace('LiveContainer.ipa', 'apps_nightly.json') },
      { id: 799719807, name: 'LiveContainer.ipa', browser_download_url: url }] }]));
  });
  const app = { installed: '3.8.13-Release', installedCommit: '9d6ea09' };
  const repo = 'livecontainer/livecontainer';
  let result = await client.check(repo, null, null, 'nightly');
  assert.equal(result.release.rolling.version, '3.8.14');
  assert.equal(result.release.rolling.build, '3.8.14');
  result.release = await client.verifyRolling(repo, result.release, app.installedCommit);
  assert.equal(installationStatus(app, result.release), 'nightlyUnverified');
  assert.equal(installationStatus(app, { tag: 'nightly', channel: 'nightly' }), 'nightlyUnverified');
  assert.equal(installationStatus(app, { tag: '3.8.0', channel: 'stable' }), 'ahead');
  assert.equal(installationStatus({ ...app, installedCommit: 'f7965ef' }, result.release), 'current');
  await client.check(repo, result.release, null, 'nightly', true);
  assert.deepEqual([releases, plists, compares], [2, 1, 1]);
});

test('a rolling tag and changing asset identity cannot replace build ordering', async () => {
  const { installationStatus } = await import('../web/inventory.mjs');
  const { rollingRelease } = await import('../web/nightly.mjs');
  const release = { id: 2, tag_name: 'nightly', body: '**Version:** 1.2\n**Build:** 19' };
  const asset = { name: 'Test.ipa', assetID: 102, url: 'https://github.com/example/app/releases/download/nightly/Test.ipa' };
  const first = rollingRelease(release, 'example/app', [asset]);
  const replacement = rollingRelease(release, 'example/app', [{ ...asset, assetID: 104 }]);
  assert.notEqual(first.fingerprint, replacement.fingerprint);
  const installed = { installed: '1.2-Release', installedBuild: '19', installedRollingFingerprint: first.fingerprint };
  assert.equal(installationStatus(installed, { channel: 'nightly', rolling: replacement }), 'current');
  assert.equal(installationStatus(installed, { channel: 'nightly', rolling: { ...replacement, version: null, build: null } }), 'nightlyUnverified');
  assert.equal(installationStatus(installed, { channel: 'nightly', rolling: { ...replacement, build: '20' } }), 'update');
});

test('Stremio 2.1.3 (28) replaces its repo in place after validating the publisher manifest', async () => {
  const { SourceDiscovery } = await import('../web/discovery.mjs');
  const { installationStatus, replaceUpdateSource, unlinkUpdateSource } = await import('../web/inventory.mjs');
  const url = 'https://dl.strem.io/apple/altstore/source.json';
  const manifestURL = 'https://dl.strem.io/apple/altstore/stremio/2.1.3-28/manifest.json';
  const original = { repo: 'example/stremio', provider: 'github', name: 'Stremio', installed: '2.1.3',
    installedBuild: '28', icon: 'icon-data', notifiedReleases: ['2.1.2'], lastNotified: '2.1.2' };
  const catalog = normalizeSource({ apps: [{ name: 'Stremio', bundleIdentifier: 'com.stremio.pal',
    developerName: 'Stremio', versions: [{ version: '2.1.3', buildVersion: '28', downloadURL: manifestURL }] }] }, url);
  let manifestBuild = '27';
  const client = new SourceDiscovery({ catalogs: { read: async () => catalog }, websites: {}, releases: {},
    fetcher: async address => {
      assert.equal(address, manifestURL);
      return new Response(JSON.stringify({ bundleId: 'com.stremio.pal', shortVersionString: '2.1.3', bundleVersion: manifestBuild }));
    }
  });
  assert.deepEqual(await client.find(original, [], url), []);
  manifestBuild = '28';
  const [candidate] = await client.find(original, [], url);
  assert.equal(candidate.bundleId, 'com.stremio.pal');
  assert.deepEqual(candidate.release.assets, []);
  const browser = new SourceDiscovery({ catalogs: { read: async () => catalog }, websites: {}, releases: {},
    fetcher: async () => { throw new TypeError('CORS'); } });
  assert.equal((await browser.find(original, [], url))[0].release.build, '28');
  const apps = [original, ...catalog];
  assert.equal(replaceUpdateSource(apps, original, candidate), true);
  assert.equal(apps.length, 1);
  assert.equal(apps[0], original);
  assert.equal(original.key, 'example/stremio');
  assert.equal(original.repo, '');
  assert.equal(original.sourceURL, url);
  assert.equal(installationStatus(original, original.latest), 'current');
  assert.equal(original.icon, 'icon-data');
  assert.deepEqual(original.notifiedReleases, ['2.1.2']);
  unlinkUpdateSource(original);
  assert.equal(original.sourceMissing, true);
  assert.equal(original.latest, null);
  assert.equal(original.installedBuild, '28');
});

test('VidGrab compact letter versions order correctly without treating rolling tags as versions', async () => {
  const { status } = await import('../web/core.mjs');
  const { installationStatus, recordConfirmedInstallation } = await import('../web/inventory.mjs');
  assert.equal(status('1.3.5', '1.3.6c'), 'update');
  assert.equal(status('1.3.6a', '1.3.6b'), 'update');
  assert.equal(status('1.3.6b', '1.3.6c'), 'update');
  assert.equal(status('1.3.6c', '1.3.6b'), 'ahead');
  assert.equal(status('1.3.6b2', '1.3.6b10'), 'update');
  assert.equal(status('1.3.6b10', '1.3.6'), 'update');
  assert.equal(status('1.2-rc.2', '1.2'), 'update');
  assert.equal(matchesChannel('1.3.6c', 'stable'), true);
  const app = { installed: '1.3.5', provider: 'github' };
  const stable = { tag: '1.3.6c', channel: 'stable' };
  assert.equal(installationStatus(app, stable), 'update');
  app.pendingInstallation = { release: stable };
  assert.equal(app.installed, '1.3.5');
  assert.equal(recordConfirmedInstallation(app, stable), true);
  assert.equal(app.installed, '1.3.6c');
  assert.equal(installationStatus(app, stable), 'current');
  assert.equal(installationStatus(app, { ...stable, build: '28' }), 'buildUnverified');
  assert.equal(installationStatus(app, { tag: 'nightly', channel: 'nightly' }), 'nightlyUnverified');
});

test('APTV lookup selects the correct listing and keeps a modified IPA separate', async () => {
  const { installationStatus, replaceUpdateSource } = await import('../web/inventory.mjs');
  const url = 'https://apps.apple.com/kw/app/aptv/id1630403500';
  let requests = 0;
  const apple = new WebsiteClient(async href => {
    requests++;
    const request = new URL(href);
    assert.equal(request.origin + request.pathname, 'https://itunes.apple.com/lookup');
    assert.equal(request.searchParams.get('country'), 'kw');
    assert.equal(request.searchParams.get('id'), '1630403500');
    return Response.json({ results: [
      { kind: 'software', trackId: 9, version: '99', bundleId: 'com.example.other' },
      { kind: 'software', trackId: 1630403500, version: '1.5.14', bundleId: 'com.kimen.aptvpro', trackName: 'APTV' }
    ] });
  });
  const metadata = await apple.check(url);
  assert.equal((await apple.check(url)).version, '1.5.14');
  assert.equal(requests, 1);
  const app = { repo: 'kimentanm/aptv', name: 'APTV', bundleId: metadata.bundleId,
    installed: '1.5.13', importedVersion: '9.4.5', lastNotified: 'old-release' };
  const release = { tag: metadata.version, url, assets: [] };
  assert.equal(replaceUpdateSource([app], app, { kind: 'website', url, bundleId: metadata.bundleId, release }), true);
  assert.equal(app.installed, '1.5.13');
  assert.equal(app.importedVersion, '9.4.5');
  assert.equal(app.lastNotified, 'old-release');
  assert.equal(installationStatus(app, release), 'appStoreReference');
  assert.equal(installationStatus({ ...app, officialStoreInstallation: true }, release), 'appStoreReference');
  assert.equal(installationStatus({ ...app, importedVersion: null, officialStoreInstallation: true }, release), 'update');
});

test('MovieBox Pro import identity prefers the direct link and excludes a distinct variant', async () => {
  const { installationMatch, recordConfirmedInstallation } = await import('../web/inventory.mjs');
  const sourceURL = 'https://moviebox.example/MovieBoxPro.ipa';
  const release = { tag: '2.0', build: '21', url: sourceURL };
  const linked = { name: 'MovieBox Pro', bundleId: 'com.example.moviebox',
    provider: 'website', sourceURL, websiteDirect: true, channel: 'beta',
    installed: '1.0', monitorUpdates: true, notifiedReleases: ['1.0'] };
  const local = { name: 'MovieBoxPro', bundleId: linked.bundleId, provider: 'ipa', installed: '' };
  const match = installationMatch([local, linked], linked.bundleId, 'MovieBoxPro');
  assert.equal(match, linked);
  assert.equal(installationMatch([linked], linked.bundleId, 'MovieBox Plus'), null);
  assert.equal(recordConfirmedInstallation(match, release), true);
  const restarted = JSON.parse(JSON.stringify(match));
  assert.equal(restarted.installed, '2.0');
  assert.equal(restarted.installedBuild, '21');
  assert.equal(restarted.sourceURL, sourceURL);
  assert.equal(restarted.websiteDirect, true);
  assert.equal(restarted.channel, 'beta');
  assert.equal(restarted.monitorUpdates, true);
  assert.deepEqual(restarted.notifiedReleases, ['1.0']);
});

test('source discovery verifies the published IPA when GitHub maintainer information differs', async () => {
  const { SourceDiscovery } = await import('../web/discovery.mjs');
  const app = { name: 'Example Viewer', bundleId: 'com.example.viewer', developerName: 'Example Studio' };
  const repo = { name: 'viewer-ios', full_name: 'community/viewer-ios',
    html_url: 'https://github.com/community/viewer-ios', owner: { login: 'community' } };
  const matchedURL = repo.html_url + '/releases/download/v2/Viewer.ipa';
  const rejected = { name: 'Different App', bundleId: app.bundleId, version: '2' };
  for (const [metadata, expected] of [[rejected, 0], [{ ...app, version: '2' }, 1]]) {
    const discovery = new SourceDiscovery({
      catalogs: null, websites: { check: async (url, direct) => {
        assert.equal(url, matchedURL);
        assert.equal(direct, true);
        return metadata;
      }},
      releases: { check: async () => ({ release: { tag: '2', assets: [{ name: 'Viewer.ipa', url: matchedURL }] } }) },
      fetcher: async () => Response.json(repo)
    });
    const found = await discovery.find(app, [], repo.html_url);
    assert.equal(found.length, expected);
    if (expected) assert.equal(found[0].reliable, false);
  }
});

test('automatic source linking requires one verified release for the installed identity', async () => {
  const { verifiedAutomaticSource } = await import('../web/discovery.mjs');
  const app = { bundleId: 'com.ry0.ryP0' };
  const source = { url: 'https://github.com/Sami-Wali/ryP0', bundleId: 'com.ry0.ryp0', reliable: true, release: { tag: '2.3.2' } };
  assert.equal(verifiedAutomaticSource(app, [source]), source);
  for (const proposed of [{ ...source, reliable: false }, { ...source, release: null },
    { ...source, bundleId: 'com.example.different' }, { ...source, url: 'https://apps.apple.com/us/app/other/id1' }]) {
    assert.equal(verifiedAutomaticSource(app, [proposed]), null);
  }
  assert.equal(verifiedAutomaticSource(app, [source, { ...source, url: 'https://example.com/source.json' }]), null);
});
test('combined Nightly accepts an encoded official asset and rejects standalone metadata', async () => {
  const { verifyCombinedNightly } = await import('../web/nightly.mjs');
  const url = 'https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer%2BSideStore.ipa';
  const release = { channel: 'nightly', assets: [{ url, assetID: 37 }] };
  const metadata = { bundleId: 'com.kdt.livecontainer', importedVersion: '3.8.14',
    importedBuild: '3.8.14', importedCommit: 'f7965ef' };
  await assert.rejects(verifyCombinedNightly(release, async () => metadata), /combinedIdentityMismatch/);
  const checked = await verifyCombinedNightly(release, async () => ({
    ...metadata, preferredIPAName: 'LiveContainer+SideStore.ipa'
  }));
  assert.equal(checked.rolling.version, '3.8.14');
  assert.equal(checked.rolling.build, '3.8.14');
  assert.equal(checked.rolling.assetURL, url);
});
test('iTorrent matches the publisher package metadata, not the GitHub tag', async () => {
  const { installationStatus, verifyITorrentRelease } = await import('../web/inventory.mjs');
  const { matchesChannel } = await import('../web/releases.mjs');
  const repo = 'xitrix/itorrent';
  const bundleId = 'com.xitrix.iTorrent2';
  const url = 'https://github.com/XITRIX/iTorrent/releases/download/v2.3.0-1/iTorrent.ipa';
  const release = { tag: '2.3.0-1', channel: 'stable', assets: [{url}] };
  assert.equal(matchesChannel(release.tag, 'stable', false, '', repo), true);
  assert.equal(matchesChannel(release.tag, 'beta', false, '', repo), false);
  assert.equal(matchesChannel(release.tag, 'stable', true, '', repo), false);
  const catalog = { apps: [{ bundleIdentifier: bundleId,
    versions: [{ version: '2.3.0', buildVersion: '1', downloadURL: url }] }] };
  const installed = { repo, bundleId, installed: '2.3.0', installedBuild: '1' };
  assert.equal(installationStatus(installed, release), 'unknown');
  const verified = verifyITorrentRelease(installed, release, catalog);
  assert.equal(installationStatus(installed, verified), 'current');
  assert.equal(installationStatus({...installed, installed: '2.2.0'}, verified), 'update');
  assert.equal(verifyITorrentRelease({...installed, bundleId: 'ru.nonamedude.iTorrent'}, release, catalog), null);
  assert.equal(verifyITorrentRelease(installed, {...release, assets: [{url: url.replace('iTorrent.ipa','Other.ipa')}]}, catalog), null);
});

test('groups folder members into Add-page sections once and keeps leftovers last', () => {
  const items = [
    { key: 'side', name: 'SideStore' },
    { key: 'torrent', name: 'iTorrent' },
    { key: 'custom', name: 'Custom App' },
    { key: 'side-2', name: 'SideStore' }
  ];
  const groups = [
    ['Featured apps', ['SideStore']],
    ['Signing', ['SideStore']],
    ['Tools', ['iTorrent']],
    ['Empty', ['Not Installed']]
  ];
  const sections = groupFolderApps(items, groups, item => item.name, 'My Apps');
  assert.deepEqual(sections.map(([title, entries]) => [title, entries.map(entry => entry.key)]), [
    ['Featured apps', ['side', 'side-2']],
    ['Tools', ['torrent']],
    ['My Apps', ['custom']]
  ]);
});

test('folder edits keep each app in one folder and renaming preserves members', () => {
  const base = [
    { id: 'a', name: 'Tools', appKeys: ['one', 'two'] },
    { id: 'b', name: 'Fun', appKeys: ['three'] }
  ];
  const created = applyFolderEdit(base, { id: 'c' }, { name: 'New', appKeys: ['four'] });
  assert.deepEqual(created.map(folder => [folder.id, folder.name, folder.appKeys]), [
    ['a', 'Tools', ['one', 'two']],
    ['b', 'Fun', ['three']],
    ['c', 'New', ['four']]
  ]);

  const moved = applyFolderEdit(created, { id: 'c' }, { name: 'New', appKeys: ['four', 'one'] });
  assert.deepEqual(moved.find(folder => folder.id === 'a').appKeys, ['two']);
  assert.deepEqual(moved.find(folder => folder.id === 'c').appKeys, ['four', 'one']);

  const renamed = applyFolderEdit(moved, { id: 'a' }, { name: 'Utilities', renameOnly: true });
  assert.deepEqual(renamed.map(folder => [folder.id, folder.name, folder.appKeys]), [
    ['a', 'Utilities', ['two']],
    ['b', 'Fun', ['three']],
    ['c', 'New', ['four', 'one']]
  ]);
});

test('deleting a folder leaves its apps tracked and pruning only drops missing members', () => {
  const base = [
    { id: 'a', name: 'Tools', appKeys: ['one', 'gone'] },
    { id: 'b', name: 'Fun', appKeys: ['two'] }
  ];
  const without = removeFolder(base, 'a');
  assert.deepEqual(without, [{ id: 'b', name: 'Fun', appKeys: ['two'] }]);

  const pruned = pruneFolderApps(base, ['one', 'two']);
  assert.deepEqual(pruned, [
    { id: 'a', name: 'Tools', appKeys: ['one'] },
    { id: 'b', name: 'Fun', appKeys: ['two'] }
  ]);
});

test('folder picker hides apps in other folders and keeps the edited folder visible', () => {
  const folders = [
    { id: 'tools', name: 'Tools', appKeys: ['torrent', 'shared'] },
    { id: 'car', name: 'Car', appKeys: ['nav', 'shared'] }
  ];
  const items = [{ key: 'torrent' }, { key: 'nav' }, { key: 'shared' }, { key: 'free' }];

  // Creating a folder offers only apps that are not saved elsewhere.
  assert.deepEqual(folderPickerApps(folders, items, null).map(item => item.key), ['free']);
  // Editing Tools keeps its own members (including the duplicate) and still hides Car-only apps.
  assert.deepEqual(folderPickerApps(folders, items, 'tools').map(item => item.key), ['torrent', 'shared', 'free']);
  assert.deepEqual(folderDuplicateNames(folders, 'shared', 'tools'), ['Car']);
  assert.deepEqual(folderDuplicateNames(folders, 'nav', 'tools'), ['Car']);
  assert.deepEqual(folderDuplicateNames(folders, 'torrent', 'tools'), []);
});

test('saving an app in a folder makes it unavailable to other folders until released', () => {
  const folders = [
    { id: 'tools', name: 'Tools', appKeys: [] },
    { id: 'car', name: 'Car', appKeys: [] }
  ];
  const items = [{ key: 'torrent' }, { key: 'nav' }];
  const saved = applyFolderEdit(folders, { id: 'tools' }, { name: 'Tools', appKeys: ['torrent'] });
  assert.deepEqual(folderPickerApps(saved, items, 'car').map(item => item.key), ['nav']);
  assert.deepEqual(folderPickerApps(saved, items, 'tools').map(item => item.key), ['torrent', 'nav']);

  // Removing the app and saving returns it to the candidate list everywhere.
  const released = applyFolderEdit(saved, { id: 'tools' }, { name: 'Tools', appKeys: [] });
  assert.deepEqual(folderPickerApps(released, items, 'car').map(item => item.key), ['torrent', 'nav']);

  // Deleting the folder also frees its apps.
  assert.deepEqual(folderPickerApps(removeFolder(saved, 'tools'), items, 'car').map(item => item.key), ['torrent', 'nav']);
});

test('saving an edited folder does not silently resolve legacy duplicates', () => {
  const folders = [
    { id: 'tools', name: 'Tools', appKeys: ['shared'] },
    { id: 'car', name: 'Car', appKeys: ['shared', 'nav'] }
  ];
  // Keeping the existing member selected leaves the other folder untouched.
  const kept = applyFolderEdit(folders, { id: 'tools' }, { name: 'Tools', appKeys: ['shared', 'free'] });
  assert.deepEqual(kept.find(folder => folder.id === 'car').appKeys, ['shared', 'nav']);
  assert.deepEqual(folderDuplicateNames(kept, 'shared', 'tools'), ['Car']);
  assert.deepEqual(folderDuplicateNames(kept, 'shared', 'car'), ['Tools']);
  // Explicitly unchecking it in Car is what removes the duplicate membership.
  const released = applyFolderEdit(kept, { id: 'car' }, { name: 'Car', appKeys: ['nav'] });
  assert.deepEqual(released.find(folder => folder.id === 'tools').appKeys, ['shared', 'free']);
  assert.deepEqual(released.find(folder => folder.id === 'car').appKeys, ['nav']);
});


test('folder and About labels are translated and match the iOS strings', async () => {
  const languages = ['en', 'ar', 'es', 'fr', 'de', 'ja', 'ko', 'hi', 'ur'];
  const folderKeys = ['options', 'new', 'edit', 'empty', 'back', 'rename', 'name', 'delete', 'move', 'main', 'save', 'cancel',
    'search', 'searchEmpty', 'alsoIn',
    'suggested-featured', 'suggested-tools', 'suggested-signing', 'suggested-social', 'suggested-entertainment', 'suggested-car'];
  const iosKeys = { back: 'my-apps', save: 'save-source', cancel: 'cancel-source', main: 'folder-main-list',
    search: 'search-apps', searchEmpty: 'catalog-search-empty', alsoIn: 'folder-also-in' };
  for (const language of languages) {
    assert.deepEqual(Object.keys(folderWords[language]).sort(), [...folderKeys].sort(), language);
    for (const key of folderKeys) assert.ok(folderWords[language][key].trim(), language + ' ' + key);
    for (const key of ['heading', 'version']) assert.ok(aboutWords[language][key].trim(), language + ' ' + key);
  }
  for (const language of ['ar', 'ur']) {
    assert.notEqual(folderWords[language].new, folderWords.en.new, language);
    assert.notEqual(folderWords[language].save, folderWords.en.save, language);
  }
  for (const language of languages) {
    const text = await readFile(new URL('../ios/Sources/' + language + '.lproj/Localizable.strings', import.meta.url), 'utf8');
    const values = {};
    for (const line of text.split(/\r?\n/)) {
      const match = line.match(/^"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)";/);
      if (match) values[match[1]] = match[2];
    }
    for (const [key, value] of Object.entries(folderWords[language])) {
      const iosKey = iosKeys[key] ?? (key.startsWith('suggested-') ? key : 'folder-' + key);
      assert.equal(values[iosKey], value, language + ' ' + iosKey);
    }
    assert.equal(values['about-settings'], aboutWords[language].heading, language + ' about-settings');
    assert.equal(values['app-version'], aboutWords[language].version, language + ' app-version');
  }
});

test('web About version line matches the iOS marketing version and build', async () => {
  const project = await readFile(new URL('../ios/project.yml', import.meta.url), 'utf8');
  const version = project.match(/MARKETING_VERSION:\s*"([^"]+)"/)?.[1];
  const build = project.match(/CURRENT_PROJECT_VERSION:\s*(\d+)/)?.[1];
  assert.ok(version && build);
  assert.equal(appVersionDisplay, version + ' (' + build + ')');
  assert.equal(appVersionDisplay, '1.3.0 (53)');
});

test('the release page keeps bilingual calls to action and real screenshots', async () => {
  const html = await readFile(new URL('../web/landing.html', import.meta.url), 'utf8');
  assert.match(html, /<title>IPA Watch 1\.3\.0 \| Sideloaded App Update Tracker<\/title>/);
  assert.match(html, /id="lang-en"[^>]+checked>/);
  assert.match(html, /class="page-ar" lang="ar" dir="rtl"/);
  const header = html.match(/<header class="release-nav"[^>]*>[\s\S]*?<\/header>/)?.[0];
  assert.match(header, /release-brand[\s\S]*language-card[\s\S]*release-web/);
  const expected = 'https://github.com/ahalotaibi/IPA-Watch/releases/download/v1.3.0/IPA-Watch-1.3.0-build-53-unsigned.ipa';
  assert.deepEqual([...html.matchAll(/<a class="button primary" href="([^"]+)">/g)].map(m => m[1]), [expected, expected]);
  assert.match(header, /href="https:\/\/ahalotaibi\.github\.io\/IPA-Watch\/"/);
  assert.match(html, /Available now · Version 1\.3\.0/);
  assert.doesNotMatch(html, /not published yet|while 1\.3\.0 is being prepared/);
  for (const scheme of ['sidestore://source?url=', 'altstore-classic://source?url=', 'feather://source/']) {
    assert.equal(html.split('href="' + scheme).length - 1, 2, scheme);
  }
  const hero = html.match(/class="hero-art release-art">\s*<img src="([^"]+)"/g);
  assert.equal(hero?.length, 2);
  assert.ok(hero.every(image => image.includes('release-hero.jpg')));
  for (const name of ['release-hero.jpg', 'release-lighthouse.jpg', 'release-aurora.jpg', 'release-snow.jpg']) {
    const image = await readFile(new URL('../web/landing/' + name, import.meta.url));
    assert.ok(image.byteLength > 1000, name);
    assert.ok(html.includes('./landing/' + name), name);
  }
  const feed = JSON.parse(await readFile(new URL('../source.json', import.meta.url), 'utf8'));
  const latest = feed.apps.find(app => app.bundleIdentifier === 'org.ipawatch.app').versions[0];
  assert.deepEqual([latest.version, latest.buildVersion, latest.downloadURL], ['1.3.0', '53', expected]);
  assert.match(latest.sha256, /^[0-9a-f]{64}$/);
  assert.ok(latest.size > 1000);
  await readFile(new URL('../web/index.html', import.meta.url));
  await readFile(new URL('../web/googleeee9b14d7f9640cf.html', import.meta.url));
});

test('paste-many sources validates and dedupes each line independently', () => {
  const input = [
    'https://a.example/repo.json',
    'not a url',
    'https://a.example/repo.json',
    'http://insecure.example/repo.json',
    ' https://c.example/repo.json '
  ].join('\n');
  assert.deepEqual(bulkSourceURLs(input), ['https://a.example/repo.json', 'https://c.example/repo.json']);
  assert.deepEqual(bulkSourceURLs(''), []);
});

test('the web app route owns one Lighthouse video backdrop and landing does not', async () => {
  const html = await readFile(new URL('../web/index.html', import.meta.url), 'utf8');
  const app = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const landing = await readFile(new URL('../web/landing.html', import.meta.url), 'utf8');
  assert.match(html, /class="lighthouse-scene"/);
  assert.match(html, /class="lighthouse-fallback"/);
  assert.match(html, /class="lighthouse-video"/);
  assert.match(app, /lighthouse-loop\.mp4/);
  assert.match(app, /prefers-reduced-motion: reduce/);
  assert.match(app, /document\.hidden/);
  assert.doesNotMatch(landing, /lighthouse-scene|lighthouse-loop/);
});

test('retired themes are not offered while saved values migrate to Aurora', async () => {
  const html = await readFile(new URL('../web/index.html', import.meta.url), 'utf8');
  const app = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const css = await readFile(new URL('../web/style.css', import.meta.url), 'utf8');
  for (const theme of ['midnight-halo', 'neon-pulse', 'neon-horizon']) {
    assert.doesNotMatch(html, new RegExp('value="' + theme + '"'));
    assert.ok(!css.includes('[data-palette="' + theme + '"]'), theme);
  }
  assert.match(app, /retiredThemes = new Set\(\[[^\]]*'midnight-halo'[^\]]*'neon-pulse'[^\]]*'neon-horizon'/);
  assert.match(app, /localStorage\.getItem\('ipa-watch-palette'\)/);
  assert.match(app, /theme = normalizeTheme\(savedTheme\)/);
  assert.match(html, /value="snow"/);
  assert.match(html, /value="lighthouse"/);
});

test('landing navigation bypasses the PWA cache and update links keep the app shell', async () => {
  const { runInNewContext } = await import('node:vm');
  const sw = await readFile(new URL('../web/sw.js', import.meta.url), 'utf8');
  const listeners = {};
  const scope = 'https://ahalotaibi.github.io/IPA-Watch/';
  runInNewContext(sw, {
    URL,
    self: { registration: { scope }, addEventListener: (type, callback) => { listeners[type] = callback; } },
    caches: { open: async () => ({ match: async (key) => key === './index.html' ? 'app shell' : undefined }) },
    fetch: async () => 'network'
  });
  const navigate = (path) => {
    let response;
    listeners.fetch({
      request: { url: new URL(path, scope).href, method: 'GET', mode: 'navigate' },
      respondWith: (promise) => { response = promise; }
    });
    return response;
  };
  assert.equal(navigate('landing.html'), undefined);
  assert.equal(navigate('landing.html?from=x'), undefined);
  assert.equal(await navigate('./?update=abc'), 'app shell');
  assert.equal(await navigate('index.html'), 'app shell');
});

const catalogJSON = (name, count) => JSON.stringify({ name, apps: Array.from({ length: count }, (_, index) => ({
  name: 'App ' + index, bundleIdentifier: 'com.example.app' + index,
  versions: [{ version: '1.0', downloadURL: 'https://example.com/app' + index + '.ipa' }]
})) });

test('a catalog preview reads its display name and app count before saving', () => {
  const summary = catalogSummary(catalogJSON('Alan’s Gigantic Repo', 3), { url: 'https://fastsign.dev/repo.json' });
  assert.equal(summary.name, 'Alan’s Gigantic Repo');
  assert.equal(summary.count, 3);
  assert.equal(summary.url, 'https://fastsign.dev/repo.json');
  assert.equal(catalogSummary(catalogJSON('', 1), { filename: 'My Repo.json' }).name, 'My Repo.json');
});

test('catalog errors distinguish format, size and connection problems', async () => {
  const kind = async run => {
    try { await run(); return null; } catch (error) { assert.ok(error instanceof CatalogError); return error.kind; }
  };
  assert.equal(await kind(() => Promise.resolve(catalogSummary('not json'))), 'format');
  assert.equal(await kind(() => Promise.resolve(catalogSummary(JSON.stringify({ apps: 'no' })))), 'format');
  assert.equal(await kind(() => Promise.resolve(catalogSummary(catalogJSON('Big', 501)))), 'size');
  // fastsign.dev/repo.json is about 32.5 MB: rejected from its declared length
  // instead of being downloaded and misreported as a malformed catalog.
  assert.equal(await kind(() => readCatalog('https://fastsign.dev/repo.json', {
    fetchImpl: async () => new Response('{}', { headers: { 'content-length': '32502060' } })
  })), 'size');
  assert.equal(await kind(() => readCatalog('https://slow.example/repo.json', {
    fetchImpl: async () => { throw new Error('offline'); }
  })), 'connection');
  assert.equal(await kind(() => readCatalog('https://gone.example/repo.json', {
    fetchImpl: async () => new Response('missing', { status: 404 })
  })), 'connection');
  assert.equal(await kind(() => readCatalog('https://big.example/repo.json', {
    fetchImpl: async () => new Response('x'.repeat(64)), limit: 16
  })), 'size');
  assert.equal(await kind(() => readCatalog('https://html.example/repo.json', {
    fetchImpl: async () => new Response('<html>nope</html>')
  })), 'format');
});

test('a catalog file is bounded by size before it is parsed', async () => {
  const file = { name: 'source.json', size: 8 * 1024 * 1024 + 1, text: async () => '{}' };
  await assert.rejects(() => readCatalogFile(file), error => error instanceof CatalogError && error.kind === 'size');
  const good = { name: 'source.json', size: 32, text: async () => catalogJSON('File Repo', 2) };
  const { summary, entries } = await readCatalogFile(good);
  assert.equal(summary.name, 'File Repo');
  assert.equal(summary.count, 2);
  assert.equal(entries.length, 2);
  assert.equal(entries[0].catalogID, 'file:source.json');
});

test('web catalog groups place tool and featured apps in the intended folders with verified references', async () => {
  const app = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const group = key => app.split(/\r?\n/).find(line => line.trimStart().startsWith("['suggested-" + key + "', [")) ?? '';
  for (const name of ['GestaltX', 'iCTRL', 'Regitela', 'StikDebug', 'WQFiles', 'WQ Toolkit']) {
    assert.ok(group('tools').includes("'" + name + "'"));
    assert.ok(!group('featured').includes(name));
  }
  assert.match(group('featured'), /Andarium/);
  assert.equal((group('entertainment').match(/'MovieBoxPro'/g) ?? []).length, 1);
  assert.match(app, /\['MovieBoxPro', \['Website', 'https:\/\/www\.movieboxpro\.app\/ipa'\]\]/);
  for (const [name, id] of [['CastCar', '6834363699'], ['Carlizu', '6818243651'], ['CarScreen', '6824029240']]) {
    assert.ok(app.includes("['" + name + "', ['App Store', 'https://apps.apple.com/app/id" + id + "']]"));
  }
  assert.equal((group('car').match(/'CarScreen'/g) ?? []).length, 1);
  assert.doesNotMatch(group('car'), /CarScreen \(TestFlight\)/);
  assert.match(app, /name === 'CarScreen' \? \['TestFlight', 'https:\/\/testflight\.apple\.com\/join\/qhSC25jc'\]/);
  assert.match(app, /\['APTV', \['Website', 'https:\/\/aptv\.app\/'\]\]/);
  assert.match(app, /suggestedReferences\.get\(name\)/);
  const html = await readFile(new URL('../web/index.html', import.meta.url), 'utf8');
  assert.match(html, /id="suggested-references"/);
});
test('Zeus catalog discovery stays bound to the verified app identity', async () => {
  const { SourceDiscovery } = await import('../web/discovery.mjs');
  const { catalogEntries } = await import('../web/catalogs.mjs');
  const catalogs = {
    async read(url) {
      const version = (value, name) => ({ version: value, downloadURL: 'https://downloads.example/' + name + '.ipa' });
      const json = JSON.stringify({ name: 'Test catalog', apps: [
        { name: 'Zeus', bundleIdentifier: 'app.reiko.zeus', versions: [version('3.6.3', 'zeus')] },
        { name: 'Zeus', bundleIdentifier: 'com.other.app', versions: [version('9.9', 'other')] }
      ] });
      return catalogEntries(json, { url });
    }
  };
  const discovery = new SourceDiscovery({ catalogs, websites: { check: async () => ({}) }, releases: {}, storage: new Map() });
  const results = await discovery.find({ name: 'Zeus', bundleId: 'app.reiko.zeus' }, [], 'https://repo.getzeus.app/');
  assert.equal(results.length, 1);
  assert.equal(results[0].bundleId, 'app.reiko.zeus');
  assert.equal(results[0].url, 'https://repo.getzeus.app/');

  const wrong = await discovery.find({ name: 'Zeus', bundleId: 'com.other.app' }, [], 'https://repo.getzeus.app/');
  assert.deepEqual(wrong, []);
});

test('Mori and VidGrab are suggested only in Entertainment on iOS and web', async () => {
  for (const path of ['../ios/Sources/WatchView.swift', '../web/app.mjs']) {
    const source = await readFile(new URL(path, import.meta.url), 'utf8');
    const groupLine = (key) => source.split('\n').find((line) =>
      line.trimStart().startsWith('(\x22' + key + '\x22,') ||
      line.trimStart().startsWith('[\x27' + key + '\x27,')
    );
    const tools = groupLine('suggested-tools');
    const entertainment = groupLine('suggested-entertainment');
    assert.ok(tools && entertainment, path);
    for (const app of ['Mori', 'VidGrab']) {
      assert.ok(!tools.includes(app), path + ': not in Tools');
      assert.ok(entertainment.includes(app), path + ': in Entertainment');
    }
  }
});


test('Car and Entertainment are separate in both catalogs without changing reference types', async () => {
  const car = ['Carlizu', 'CastCar', 'CarScreen', 'APTV', 'CarCanvas'];
  const entertainment = ['Stremio', 'MovieBoxPro', 'Nuvio', 'Harbor', 'VidGrab', 'Mori'];
  for (const path of ['../ios/Sources/WatchView.swift', '../web/app.mjs']) {
    const source = await readFile(new URL(path, import.meta.url), 'utf8');
    for (const [key, expected] of [['car', car], ['entertainment', entertainment]]) {
      const line = source.split('\n').find(value => value.trimStart().startsWith(
        path.endsWith('.swift') ? '("suggested-' + key + '", [' : "['suggested-" + key + "', ["));
      assert.ok(line, path + ' ' + key);
      const names = [...line.slice(line.indexOf(', [') + 3).matchAll(/["']([^"']+)["']/g)].map(m => m[1]);
      assert.deepEqual(names, expected, path + ' ' + key);
    }
  }
});

test('Harbor is an Entertainment suggestion on web and iOS and resolves the published IPA', async () => {
  const repo = 'fslalhaitham-crypto/harbor-on-ios-';
  const source = 'https://github.com/' + repo;
  const ipa = source + '/releases/download/4/Harbor.ipa';
  const web = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const ios = await readFile(new URL('../ios/Sources/WatchView.swift', import.meta.url), 'utf8');
  assert.ok(web.split('\n').some(line => line.includes("'suggested-entertainment'") && line.includes("'Harbor'")));
  assert.ok(ios.split('\n').some(line => line.includes('"suggested-entertainment"') && line.includes('"Harbor"')));
  assert.ok(web.includes("['Harbor', ['GitHub', '" + source + "']]"));
  assert.ok(ios.includes('("Harbor", "", "' + source + '")'));
  assert.equal(repository(source), repo);
  const client = new ReleaseClient(async url => {
    assert.equal(url, 'https://api.github.com/repos/' + repo + '/releases?per_page=100');
    return Response.json([{ name: 'harbor 4.0', tag_name: '4', html_url: source + '/releases/tag/4',
      assets: [{ name: 'Harbor.ipa', browser_download_url: ipa }] }]);
  });
  const { release } = await client.check(repo);
  assert.equal(release.tag, '4');
  assert.equal(release.assets[0].url, ipa);
  assert.equal(status('4.0', release.tag), 'current');
});
test('TubeHaus suggestions keep GitHub and expose the iOS IPA separately', async () => {
  const source = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const start = source.indexOf('const folderGroupNames =');
  const end = source.indexOf('// One root-owned Lighthouse backdrop.', start);
  assert.ok(start >= 0 && end > start);
  const download = 'https://github.com/biolend83/tubehaus/releases/download/app-v2.7.0/TubeHaus-2.7.0-ipad.ipa';
  const makeNode = tag => ({
    tag, children: [], append(...nodes) { this.children.push(...nodes); },
    replaceChildren() { this.children = []; }
  });
  for (const [language, label] of [['en', 'Download IPA (2.7.0)'], ['ar', 'تحميل IPA (2.7.0)']]) {
    const list = makeNode('section');
    vm.runInNewContext(source.slice(start, end) + '\nrenderSuggestedReferences();', {
      language, folderWords, aboutWords, byId: () => list, document: { createElement: makeNode }
    });
    const rows = list.children.flatMap(group => group.children[1].children);
    const tubeHaus = rows.find(row => row.textContent === 'TubeHaus');
    const links = tubeHaus.children.filter(node => node.tag === 'a');
    assert.deepEqual(links.map(node => node.href), [
      'https://github.com/biolend83/tubehaus', download
    ]);
    assert.equal(links[1].textContent, label);
    assert.equal(rows.filter(row => row.children.some(node => node.href === download)).length, 1);
  }
  assert.match(source, /item\.provider === 'github' && item\.repo === tubeHausRepo/);
});

test('Mark as installed is a distinct accessible action and still asks for confirmation', async () => {
  const source = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const css = await readFile(new URL('../web/style.css', import.meta.url), 'utf8');
  const start = source.indexOf('    if (hasUpdate(item) || item.pendingInstallation || item.pendingRolling)');
  const end = source.indexOf('    const check = button(', start);
  assert.ok(start >= 0 && end > start);
  const item = { pendingInstallation: { release: { tag: '2.0' } } };
  const row = [];
  const calls = [];
  const makeButton = (label, onClick) => ({ label, onClick, classList: new Set() });
  vm.runInNewContext(source.slice(start, end), {
    item, hasUpdate: () => false, button: makeButton, row: { append: node => row.push(node) },
    confirmInstallation: (...args) => calls.push(args)
  });
  assert.equal(row.length, 1);
  assert.equal(row[0].label, 'markInstalled');
  assert.ok(row[0].classList.has('mark-installed-action'));
  assert.deepEqual(calls, []);
  row[0].onClick();
  assert.deepEqual(calls, [[item, item.pendingInstallation.release]]);
  assert.match(source, /if \(!window\.confirm\(appName\(item\)/);
  const style = css.match(/:root button\.mark-installed-action\s*\{([^}]+)\}/)?.[1];
  assert.ok(style);
  assert.match(style, /color: #fff;/);
  const hex = style.match(/background: #([a-f0-9]{6});/)?.[1];
  assert.ok(hex);
  const [r, g, b] = hex.match(/../g).map(value => {
    const c = parseInt(value, 16) / 255;
    return c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4;
  });
  assert.ok(1.05 / (.2126 * r + .7152 * g + .0722 * b + .05) >= 4.5);
});


test('About and landing use only the official IPA Watch links and preserve the creator credit', async () => {
  const html = await readFile(new URL('../web/index.html', import.meta.url), 'utf8');
  const landing = await readFile(new URL('../web/landing.html', import.meta.url), 'utf8');
  const app = await readFile(new URL('../web/app.mjs', import.meta.url), 'utf8');
  const about = html.match(/<section id="about"[\s\S]*?<\/section>/)?.[0];
  assert.ok(about);
  const repo = 'https://github.com/ahalotaibi/IPA-Watch';
  for (const id of ['about-star', 'about-share']) {
    assert.ok(about.includes('id="' + id + '" href="' + repo + '"'), id);
  }
  assert.ok(!about.includes('id="about-repository"'));
  assert.ok(about.includes('GitHub</span><br><span id="about-star-text">Give us a Star'));
  const link = '<a dir="ltr" href="https://github.com/ahalotaibi">@Ahalotaibi</a>';
  assert.ok(about.includes('Created by 3amer al3otaibi<br>' + link));
  assert.equal(landing.split(link).length - 1, 2);
  assert.match(app, /const url = byId\('about-share'\)\.href;/);
  assert.match(app, /navigator\.share\(\{ title: 'IPA Watch', url \}\)/);
});

test('native TubeHaus button downloads a validated IPA and only opens sharing', async () => {
  const source = await readFile(new URL('../ios/Sources/WatchView.swift', import.meta.url), 'utf8');
  const from = source.indexOf('private var tubeHausDownloadLink');
  const end = source.indexOf('    @Environment', from);
  assert.ok(from >= 0 && end > from);
  const flow = source.slice(from, end);
  assert.match(flow, /Button \{ downloadTubeHausForSharing\(\) \}/);
  assert.ok(flow.includes('try await downloadIPA(asset)'));
  assert.ok(flow.includes('try IPAMetadata.read(file)'));
  assert.ok(flow.includes('presentation = .shareIPA(file)'));
  assert.doesNotMatch(flow, /Link\(destination:|openURL\(|recordVerifiedInstallation/);
});
