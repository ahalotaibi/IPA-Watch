import { githubURL } from './core.mjs';
import { remoteIPAMetadata, readBounded } from './website.mjs';

export function commitHash(value) {
  const text = typeof value === 'string' ? value.trim().toLowerCase() : '';
  return /^[a-f0-9]{7,40}$/.test(text) ? text : null;
}

export function sameCommit(left, right) {
  const a = commitHash(left), b = commitHash(right);
  return !!a && !!b && (a.startsWith(b) || b.startsWith(a));
}

export function rollingVersion(value) {
  return typeof value === 'string' ? value.trim().replace(/-(?:release|nightly)$/i, '') : '';
}

export function isCombinedLiveContainer(app) {
  return app.preferredIPAName === 'LiveContainer+SideStore.ipa' ||
    /livecontainer.*sidestore/i.test(app.name ?? '') || app.sourceURL?.endsWith('/apps_ss_lc.json');
}

export function isCombinedNightlyIPA(value) {
  try {
    const url = new URL(value);
    return url.origin === 'https://github.com' && !url.search && !url.hash &&
      decodeURIComponent(url.pathname) === '/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer+SideStore.ipa';
  } catch { return false; }
}

export async function verifyCombinedNightly(release, readPackage, localPackage = null) {
  const asset = release?.assets?.find(candidate => isCombinedNightlyIPA(candidate.url));
  if (!asset) throw new Error('combinedAssetMissing');
  const expectedDigest = asset.digest;
  const metadata = localPackage?.digest === expectedDigest && /^sha256:[a-f0-9]{64}$/i.test(expectedDigest ?? '')
    ? localPackage : await readPackage(asset.url);
  if (metadata?.bundleId !== 'com.kdt.livecontainer' || metadata.preferredIPAName !== 'LiveContainer+SideStore.ipa') {
    throw new Error('combinedIdentityMismatch');
  }
  if (!metadata.importedVersion || !metadata.importedBuild) throw new Error('combinedMetadataMissing');
  return { ...release, assets: [asset], rolling: {
    combinedVerified: true, assetURL: asset.url, fingerprint: expectedDigest ?? String(asset.assetID ?? ''),
    commit: metadata.importedCommit, version: metadata.importedVersion, build: metadata.importedBuild
  } };
  if (!metadata.importedVersion || !metadata.importedBuild) throw new Error('combinedVersionMissing');
  return { ...release, channel: 'nightly', assets: [asset], combinedVerified: true, rolling: {
    assetURL: asset.url, fingerprint: asset.digest || String(asset.assetID ?? '') || null,
    version: metadata.importedVersion, build: metadata.importedBuild, commit: metadata.importedCommit
  } };
}

function field(notes, key, pattern) {
  const lines = (notes ?? '').split(/\r?\n/);
  for (const line of lines) {
    const normalized = line.replace(/[*_\x60]/g, '').trim();
    if (!normalized.toLowerCase().startsWith(key.toLowerCase() + ':')) continue;
    const match = pattern.exec(normalized.slice(key.length + 1).trim());
    if (match) return match[1];
  }
  return null;
}

export function rollingRelease(data, repo, assets) {
  const asset = assets.length === 1 ? assets[0] : repo === 'livecontainer/livecontainer' ?
    assets.find(value => value.name.toLowerCase() === 'livecontainer.ipa') : null;
  const manifest = repo === 'livecontainer/livecontainer' ?
    (data.assets ?? []).find(value => value.name === 'apps_nightly.json' && githubURL(value.browser_download_url)) : null;
  const commit = field(data.body, 'Commit', /^\[?([0-9a-f]{7,40})\]?(?:\(|\s|$)/i) ??
    commitHash(data.target_commitish);
  const identity = [data.id, asset?.assetID, asset?.digest, asset?.updatedAt, manifest?.id, data.published_at, commit]
    .filter(Boolean).join('|');
  return {
    fingerprint: identity || null, commit: commitHash(commit),
    version: field(data.body, 'Version', /^(v?\d+(?:\.\d+)+)(?:\s|$)/i),
    build: field(data.body, 'Build', /^(\d+(?:\.\d+)*)(?:\s|$)/),
    assetURL: asset?.url, manifestURL: manifest?.browser_download_url,
    plistURL: repo === 'livecontainer/livecontainer' && /^[a-f0-9]{40}$/i.test(commit ?? '') ?
      'https://raw.githubusercontent.com/LiveContainer/LiveContainer/' + commit + '/LiveContainer/Info.plist' : null
  };
}

export async function enrichRolling(rolling, fetcher) {
  const request = (url, options = {}) => fetcher(url, {
    ...options, credentials: 'omit', signal: AbortSignal.timeout(5000)
  });
  if (rolling.manifestURL) {
    try {
      const response = await request(rolling.manifestURL);
      if (!response.ok) throw Error('manifest');
      const raw = await readBounded(response, 256_000);
      const catalog = JSON.parse(new TextDecoder().decode(raw));
      const app = catalog.apps?.find(item => item.bundleIdentifier === 'com.kdt.livecontainer');
      const match = app?.versions?.find(item => item.downloadURL === rolling.assetURL &&
        (!rolling.commit || sameCommit(rolling.commit, item.commit)));
      if (match) {
        rolling.version ||= rollingVersion(match.version);
        rolling.build ||= match.buildVersion == null ? null : String(match.buildVersion);
        rolling.commit ||= commitHash(match.commit);
      }
    } catch {}
  }
  if (rolling.plistURL && (!rolling.version || !rolling.build)) {
    try {
      const response = await request(rolling.plistURL);
      if (!response.ok) throw Error('plist');
      const plist = new TextDecoder().decode(await readBounded(response, 256_000));
      const version = /<key>CFBundleShortVersionString<\/key>\s*<string>([\d.]+)<\/string>/.exec(plist)?.[1];
      const build = /<key>CFBundleVersion<\/key>\s*<string>([\d.]+)<\/string>/.exec(plist)?.[1];
      rolling.version ||= version;
      rolling.build ||= build;
    } catch {}
  }
  if (rolling.assetURL && (!rolling.version || !rolling.build)) {
    try {
      const metadata = await remoteIPAMetadata(rolling.assetURL, request);
      rolling.version ||= rollingVersion(metadata.importedVersion);
      rolling.build ||= metadata.importedBuild;
      rolling.commit ||= commitHash(metadata.importedCommit);
    } catch {}
  }
  return rolling;
}
