export function repository(input) {
  let path = input.trim().replace(/\/$/, '');
  if (path.startsWith('https://github.com/')) path = path.slice(19);
  if (!/^[a-z\d][a-z\d-]*\/[a-z\d_.-]+$/i.test(path)) return null;
  path = path.replace(/\.git$/i, '');
  return /\/[^/]+$/.test(path) && !/\/\.{1,2}$/.test(path) ? path.toLowerCase() : null;
}

function parse(value) {
  const match = /^v?(\d+(?:\.\d+)*)(?:([a-z])(\d*))?(?:-([0-9a-z-]+(?:\.[0-9a-z-]+)*))?(?:\+[0-9a-z-]+(?:\.[0-9a-z-]+)*)?$/i.exec(value.trim());
  if (!match) return null;
  const letter = match[2]?.toLowerCase() ?? '';
  const preview = match[3] && (letter === 'a' || letter === 'b');
  return {
    numbers: match[1].split('.').map(BigInt),
    revision: preview ? '' : letter,
    serial: !preview && match[3] ? BigInt(match[3]) : 0n,
    pre: preview ? [letter === 'a' ? 'alpha' : 'beta', match[3], ...(match[4]?.split('.') ?? [])] : match[4]?.split('.')
  };
}

export function status(installed, latest) {
  if (!installed.trim()) return 'unknown';
  if (installed.trim() === latest.trim()) return 'current';
  const left = parse(installed), right = parse(latest);
  if (!left || !right) return 'unknown';
  const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  let order = 0;
  for (let i = 0; !order && i < Math.max(left.numbers.length, right.numbers.length); i++) {
    order = compare(left.numbers[i] ?? 0n, right.numbers[i] ?? 0n);
  }
  order ||= compare(left.revision, right.revision) || compare(left.serial, right.serial);
  const a = left.pre, b = right.pre;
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

export function githubURL(url) {
  try { return new URL(url).origin === 'https://github.com'; }
  catch { return false; }
}

export function versionParts(value) {
  const text = typeof value === 'string' ? value.trim().replace(/-release$/i, '') : '';
  if (/^(?:nightly|dev|canary|snapshot|experimental|preview|alpha|beta|rc|testflight)[-_.]/i.test(text)) return null;
  const buildTag = /^(?:[a-z][a-z0-9_.-]*-v?)(\d+(?:\.\d+)+)-(\d+(?:\.\d+)*)$/i.exec(text);
  if (buildTag) return { version: buildTag[1], build: buildTag[2] };
  const display = /^v?(\d+(?:\.\d+)+)\s+\((?:build\s+)?(\d+(?:\.\d+)*)\)$/i.exec(text);
  if (display) return { version: display[1], build: display[2] };
  const candidate = /^v?\d/i.test(text) ? text : text.replace(/^[a-z][a-z0-9_.-]*?-(?=v?\d+\.)/i, '');
  const normalized = candidate.replace(/^v(?=\d)/i, '');
  return parse(normalized) ? { version: normalized, build: null } : null;
}

export function isRyukGramRepository(repo) {
  return repo?.toLowerCase() === 'faroukbmiled/ryukgram';
}

export function ryukGramTweak(text) {
  return typeof text === 'string' ? /\bRyukGram\s+v(\d+(?:\.\d+)+)\b/i.exec(text)?.[1] ?? null : null;
}
