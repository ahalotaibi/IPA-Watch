import { buildNumber } from './inventory.mjs';
const maxPlist = 2 * 1024 * 1024;
const maxIcon = 4 * 1024 * 1024;
const text = new TextDecoder();

function view(bytes) { return new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); }

async function zipEntries(file) {
  const suffixStart = Math.max(0, file.size - 65557);
  const suffix = view(new Uint8Array(await file.slice(suffixStart).arrayBuffer()));
  let end = suffix.byteLength - 22;
  while (end >= 0) {
    if (suffix.getUint32(end, true) === 0x06054b50 && end + 22 + suffix.getUint16(end + 20, true) === suffix.byteLength) break;
    end--;
  }
  if (end < 0 || suffix.getUint16(end + 4, true) || suffix.getUint16(end + 6, true)) throw new Error('ipaInvalid');
  const count = suffix.getUint16(end + 10, true);
  const directorySize = suffix.getUint32(end + 12, true);
  const directoryOffset = suffix.getUint32(end + 16, true);
  if (count > 30000 || directorySize > 16 * 1024 * 1024 || directoryOffset + directorySize > suffixStart + end) {
    throw new Error('ipaInvalid');
  }
  const directory = new Uint8Array(await file.slice(directoryOffset, directoryOffset + directorySize).arrayBuffer());
  const central = view(directory);
  const entries = new Map();
  let cursor = 0;
  for (let i = 0; i < count; i++) {
    if (cursor + 46 > directory.length || central.getUint32(cursor, true) !== 0x02014b50) throw new Error('ipaInvalid');
    const length = central.getUint16(cursor + 28, true);
    const name = text.decode(directory.subarray(cursor + 46, cursor + 46 + length));
    entries.set(name, {
      offset: central.getUint32(cursor + 42, true), method: central.getUint16(cursor + 10, true),
      compressed: central.getUint32(cursor + 20, true), size: central.getUint32(cursor + 24, true),
      encrypted: Boolean(central.getUint16(cursor + 8, true) & 1)
    });
    cursor += 46 + length + central.getUint16(cursor + 30, true) + central.getUint16(cursor + 32, true);
  }
  return entries;
}

async function extract(file, entry, limit) {
  if (!entry || entry.encrypted || entry.size > limit || entry.compressed > limit + 65536 ||
      ![0, 8].includes(entry.method)) throw new Error('ipaInvalid');
  const header = view(new Uint8Array(await file.slice(entry.offset, entry.offset + 30).arrayBuffer()));
  if (header.byteLength !== 30 || header.getUint32(0, true) !== 0x04034b50) throw new Error('ipaInvalid');
  const offset = entry.offset + 30 + header.getUint16(26, true) + header.getUint16(28, true);
  const part = file.slice(offset, offset + entry.compressed);
  if (part.size !== entry.compressed) throw new Error('ipaInvalid');
  if (entry.method === 0) {
    if (entry.size !== part.size) throw new Error('ipaInvalid');
    return new Uint8Array(await part.arrayBuffer());
  }
  const reader = new Blob([await part.arrayBuffer()]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
  const data = new Uint8Array(entry.size);
  let cursor = 0;
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      if (cursor + value.length > data.length) throw new Error('ipaInvalid');
      data.set(value, cursor);
      cursor += value.length;
    }
  } finally { await reader.cancel().catch(() => {}); }
  if (cursor !== data.length) throw new Error('ipaInvalid');
  return data;
}

function binaryPlist(data) {
  const length = data.length;
  const invalid = () => { throw new Error('ipaInvalid'); };
  function unsigned(offset, bytes) {
    if (bytes < 1 || bytes > 8 || offset < 0 || offset + bytes > length) invalid();
    let result = 0;
    for (let i = 0; i < bytes; i++) result = result * 256 + data[offset + i];
    if (!Number.isSafeInteger(result)) invalid();
    return result;
  }
  if (length < 40) invalid();
  const trailer = length - 32;
  const offsetsSize = data[trailer + 6];
  const refSize = data[trailer + 7];
  const count = unsigned(trailer + 8, 8);
  const root = unsigned(trailer + 16, 8);
  const table = unsigned(trailer + 24, 8);
  if (!count || count > 30000 || table < 8 || table + count * offsetsSize > trailer) invalid();
  const memo = new Map(), pending = new Set();
  function object(index, depth = 0) {
    if (index >= count || pending.has(index) || depth > 60) invalid();
    if (memo.has(index)) return memo.get(index);
    pending.add(index);
    let start = unsigned(table + index * offsetsSize, offsetsSize);
    if (start < 8 || start >= table) invalid();
    const marker = data[start++];
    const type = marker >>> 4;
    let size = marker & 15;
    if (type >= 4 && size === 15) {
      const lengthMarker = data[start++];
      if (lengthMarker >>> 4 !== 1) invalid();
      const width = 2 ** (lengthMarker & 15);
      size = unsigned(start, width);
      start += width;
    }
    let value = null;
    if (type === 1 && size <= 3) {
      // Large integer properties outside the IPA metadata need not be represented exactly.
      try { value = unsigned(start, 2 ** size); } catch {}
    } else if (type === 5 || type === 6 || type === 7) {
      const width = type === 6 ? size * 2 : size;
      if (start + width > table) invalid();
      value = (type === 6 ? new TextDecoder('utf-16be') : text).decode(data.subarray(start, start + width));
    } else if (type === 10 || type === 13) {
      if (size > count || !refSize || start + size * refSize * (type === 13 ? 2 : 1) > table) invalid();
      value = type === 10 ? [] : Object.create(null);
      for (let i = 0; i < size; i++) {
        const child = object(unsigned(start + i * refSize, refSize), depth + 1);
        if (type === 10) value.push(child);
        else if (typeof child === 'string') value[child] = object(unsigned(start + (i + size) * refSize, refSize), depth + 1);
      }
    }
    pending.delete(index);
    memo.set(index, value);
    return value;
  }
  return object(root);
}

function xmlPlist(data) {
  const document = new DOMParser().parseFromString(text.decode(data), 'application/xml');
  if (document.documentElement.localName !== 'plist') throw new Error('ipaInvalid');
  function read(node, depth = 0) {
    if (!node || depth > 60) return null;
    if (node.localName === 'string' || node.localName === 'integer') return node.textContent;
    if (node.localName === 'array') return [...node.children].map(child => read(child, depth + 1));
    if (node.localName !== 'dict') return null;
    const value = Object.create(null);
    for (let i = 0; i + 1 < node.children.length; i += 2) {
      if (node.children[i].localName === 'key') value[node.children[i].textContent] = read(node.children[i + 1], depth + 1);
    }
    return value;
  }
  return read(document.documentElement.firstElementChild);
}

async function thumbnail(data) {
  if (data.length < 8 || ![137, 80, 78, 71, 13, 10, 26, 10].every((byte, i) => data[i] === byte)) return null;
  if (typeof createImageBitmap === 'function' && typeof document === 'object') {
    try {
      const image = await createImageBitmap(new Blob([data], { type: 'image/png' }));
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 96;
      canvas.getContext('2d').drawImage(image, 0, 0, 96, 96);
      image.close();
      return canvas.toDataURL('image/png');
    } catch {}
  }
  if (data.length > 120000) return null;
  let bytes = '';
  for (let i = 0; i < data.length; i += 8192) bytes += String.fromCharCode(...data.subarray(i, i + 8192));
  return 'data:image/png;base64,' + btoa(bytes);
}

export async function inspectIPA(file, { includeIcon = true, requireMarketingVersion = false } = {}) {
  const entries = await zipEntries(file);
  const info = [...entries.keys()].find(name => /^Payload\/[^/]+\.app\/Info\.plist$/i.test(name));
  if (!info) throw new Error('ipaInvalid');
  const plist = await extract(file, entries.get(info), maxPlist);
  const data = text.decode(plist.subarray(0, 8)) === 'bplist00' ? binaryPlist(plist) : xmlPlist(plist);
  const bundleId = data?.CFBundleIdentifier;
  const version = String(data?.CFBundleShortVersionString ?? '').trim();
  const build = buildNumber(data?.CFBundleVersion);
  if (typeof bundleId !== 'string' || !bundleId.trim() || (!version && (requireMarketingVersion || !build))) throw new Error('ipaInvalid');
  const name = data.CFBundleDisplayName || data.CFBundleName || info.split('/')[1].slice(0, -4);
  const developerName = [data.CFBundleDeveloperName, data.DeveloperName].find(value => typeof value === 'string');
  const developerURL = [data.DeveloperWebsite, data.Homepage].find(value => typeof value === 'string' && /^https:\/\//i.test(value));
  const metadata = { bundleId: bundleId.trim(), name: String(name), importedVersion: version || null, importedBuild: build };
  const folder = info.slice(0, -'Info.plist'.length);
  const sideStore = entries.get(folder + 'Frameworks/SideStoreApp.framework/Info.plist');
  if (metadata.bundleId === 'com.kdt.livecontainer' && sideStore) {
    const nested = await extract(file, sideStore, maxPlist);
    const framework = text.decode(nested.subarray(0, 8)) === 'bplist00' ? binaryPlist(nested) : xmlPlist(nested);
    if (framework?.CFBundleIdentifier === 'com.SideStore.SideStore') metadata.preferredIPAName = 'LiveContainer+SideStore.ipa';
  }
  const commit = [data.LCCommit, data.GitCommit, data.GIT_COMMIT, data.CommitHash, data.CFBundleVersion]
    .find(value => typeof value === 'string' && /^[a-f0-9]{7,40}$/i.test(value) && /[a-f]/i.test(value));
  const liveCommit = typeof data.LCVersionInfo === 'string' ?
    /\/([a-f0-9]{7,40})\)/i.exec(data.LCVersionInfo)?.[1] : null;
  if (liveCommit || commit) metadata.importedCommit = (liveCommit || commit).toLowerCase();
  if (developerName) metadata.developerName = developerName.slice(0, 170);
  if (developerURL) metadata.developerURL = developerURL.slice(0, 500);
  if (!includeIcon) return { ...metadata, icon: null };
  const primary = data.CFBundleIcons?.CFBundlePrimaryIcon;
  const tablet = data['CFBundleIcons~ipad']?.CFBundlePrimaryIcon;
  const iconNames = [primary?.CFBundleIconFiles, tablet?.CFBundleIconFiles, data.CFBundleIconFiles,
    primary?.CFBundleIconName, data.CFBundleIconName, data.CFBundleIconFile]
    .flat().filter(value => typeof value === 'string')
    .map(value => value.toLowerCase().replace(/\.png$/, '').replace(/@[123]x(?:~(?:iphone|ipad))?$/, ''));
  const candidates = [...entries].filter(([path]) => {
    if (!path.startsWith(folder)) return false;
    const basename = path.slice(folder.length).toLowerCase();
    if (basename.includes('/') || !basename.endsWith('.png')) return false;
    const stem = basename.slice(0, -4).replace(/@[123]x(?:~(?:iphone|ipad))?$/, '');
    return iconNames.some(name => stem === name || stem.startsWith(name + '-')) || /^appicon/.test(stem);
  }).sort((a, b) => b[1].size - a[1].size);
  let icon = null;
  for (const [, entry] of candidates.slice(0, 8)) {
    try { icon = await thumbnail(await extract(file, entry, maxIcon)); }
    catch {}
    if (icon) break;
  }
  return { ...metadata, icon };
}
