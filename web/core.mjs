export function repository(input) {
  let path = input.trim().replace(/\/$/, '');
  if (path.startsWith('https://github.com/')) path = path.slice(19);
  if (!/^[a-z\d][a-z\d-]*\/[a-z\d_.-]+$/i.test(path)) return null;
  path = path.replace(/\.git$/i, '');
  return /\/[^/]+$/.test(path) && !/\/\.{1,2}$/.test(path) ? path.toLowerCase() : null;
}

function parse(value) {
  const match = /^v?(\d+(?:\.\d+)*)(?:-([0-9a-z-]+(?:\.[0-9a-z-]+)*))?(?:\+[0-9a-z-]+(?:\.[0-9a-z-]+)*)?$/i.exec(value.trim());
  return match && [match[1].split('.').map(BigInt), match[2]?.split('.')];
}

export function status(installed, latest) {
  if (!installed.trim()) return 'unknown';
  if (installed.trim() === latest.trim()) return 'current';
  const left = parse(installed), right = parse(latest);
  if (!left || !right) return 'unknown';
  const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  let order = 0;
  for (let i = 0; !order && i < Math.max(left[0].length, right[0].length); i++) {
    order = compare(left[0][i] ?? 0n, right[0][i] ?? 0n);
  }
  const a = left[1], b = right[1];
  if (!order && Boolean(a) !== Boolean(b)) order = a ? -1 : 1;
  if (!order && a && b) {
    for (let i = 0; !order && i < Math.max(a.length, b.length); i++) {
      const x = a[i], y = b[i];
      if (x === undefined || y === undefined) { order = x === undefined ? -1 : 1; break; }
      const numericX = /^\d+$/.test(x), numericY = /^\d+$/.test(y);
      order = numericX && numericY ? compare(BigInt(x), BigInt(y)) :
        numericX !== numericY ? (numericX ? -1 : 1) : compare(x, y);
    }
  }
  return order < 0 ? 'update' : order > 0 ? 'ahead' : 'current';
}

export async function release(repo, fetcher = fetch) {
  const response = await fetcher(`https://api.github.com/repos/${repo}/releases/latest`, {
    headers: { Accept: 'application/vnd.github+json' }, cache: 'no-store',
    signal: AbortSignal.timeout(15000)
  });
  if (response.status === 404) throw new Error('missing');
  if (response.status === 429 || response.status === 403 && response.headers.get('x-ratelimit-remaining') === '0') throw new Error('limited');
  if (!response.ok) throw new Error('failed');
  const data = await response.json();
  if (!data.tag_name || !githubURL(data.html_url)) throw new Error('failed');
  return {
    tag: data.tag_name, url: data.html_url, checked: new Date().toISOString(),
    assets: (data.assets ?? []).filter(item => /\.ipa$/i.test(item.name) && githubURL(item.browser_download_url))
      .map(item => ({ name: item.name, url: item.browser_download_url }))
  };
}

export function githubURL(url) {
  try { return new URL(url).origin === 'https://github.com'; }
  catch { return false; }
}
