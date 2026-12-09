import { normalizeSource } from './imports.mjs';

// A full catalog is parsed on device, so keep the same bound the importer uses.
export const catalogLimit = 8 * 1024 * 1024;
export const catalogAppLimit = 500;

export class CatalogError extends Error {
  constructor(kind) {
    super(kind);
    this.name = 'CatalogError';
    this.kind = kind;
  }
}

export function catalogSummary(text, { url = null, filename = null } = {}) {
  let json;
  try { json = JSON.parse(text); } catch { throw new CatalogError('format'); }
  if (!json || typeof json !== 'object' || !Array.isArray(json.apps)) throw new CatalogError('format');
  if (json.apps.length > catalogAppLimit) throw new CatalogError('size');
  const name = typeof json.name === 'string' && json.name.trim() ? json.name.trim() :
    url ? new URL(url).hostname : filename || 'Catalog';
  return {
    name,
    count: json.apps.length,
    url,
    filename,
    identifier: typeof json.identifier === 'string' && json.identifier.trim() ? json.identifier.trim() : null
  };
}

export function catalogEntries(text, { url = null, filename = null } = {}) {
  let json;
  try { json = JSON.parse(text); } catch { throw new CatalogError('format'); }
  try { return normalizeSource(json, url ?? undefined, filename ?? undefined); }
  catch { throw new CatalogError('format'); }
}

async function readBody(response, limit) {
  if (!response.body?.getReader) {
    const text = await response.text();
    if (new TextEncoder().encode(text).length > limit) throw new CatalogError('size');
    return text;
  }
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let length = 0;
  let text = '';
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      length += value.length;
      if (length > limit) throw new CatalogError('size');
      text += decoder.decode(value, { stream: true });
    }
    return text + decoder.decode();
  } finally {
    await reader.cancel().catch(() => {});
  }
}

export async function readCatalog(url, { fetchImpl = fetch, limit = catalogLimit } = {}) {
  let response;
  try {
    response = await fetchImpl(url, { credentials: 'omit', signal: AbortSignal.timeout(15000) });
  } catch { throw new CatalogError('connection'); }
  if (!response.ok) throw new CatalogError('connection');
  const declared = Number(response.headers.get('content-length'));
  if (Number.isFinite(declared) && declared > limit) throw new CatalogError('size');
  let text;
  try { text = await readBody(response, limit); }
  catch (error) {
    if (error instanceof CatalogError) throw error;
    throw new CatalogError('connection');
  }
  const summary = catalogSummary(text, { url });
  return { summary, entries: catalogEntries(text, { url }) };
}

export async function readCatalogFile(file, { limit = catalogLimit } = {}) {
  if (!file || !Number.isFinite(file.size)) throw new CatalogError('format');
  if (file.size > limit) throw new CatalogError('size');
  let text;
  try { text = await file.text(); } catch { throw new CatalogError('format'); }
  const summary = catalogSummary(text, { filename: file.name });
  return { summary, entries: catalogEntries(text, { filename: file.name }) };
}

export function catalogSourceID(summary) {
  return summary.url ?? (summary.filename ? 'file:' + summary.filename.toLowerCase() : null);
}
