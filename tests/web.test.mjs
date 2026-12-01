import assert from 'node:assert/strict';
import { readFile, access } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';
import { repository, status, release } from '../web/core.mjs';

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
  const result = await release('owner/repo', async url => {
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
  assert.equal(result.tag, 'v2');
  assert.deepEqual(result.assets.map(asset => asset.name), ['App.IPA']);
  assert.ok(Number.isFinite(Date.parse(result.checked)));
});

test('reports GitHub release, rate limit, and service errors', async () => {
  for (const [code, headers, message] of [
    [404, {}, 'missing'], [403, { 'x-ratelimit-remaining': '0' }, 'limited'],
    [429, {}, 'limited'], [500, {}, 'failed']
  ]) {
    await assert.rejects(release('a/b', async () => new Response('', { status: code, headers })), { message });
  }
});

test('PWA precaches its local files and uses relative manifest paths', async () => {
  let install;
  const root = new URL('../web/', import.meta.url);
  vm.runInNewContext(await readFile(new URL('sw.js', root), 'utf8'), {
    self: { addEventListener: (name, callback) => { if (name === 'install') install = callback; } },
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
