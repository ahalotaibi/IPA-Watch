import { repository, status, githubURL } from './core.mjs';
import { channels, matchesChannel, ReleaseClient } from './releases.mjs';

const words = {
  en: { intro: 'Track stable GitHub releases for the iOS apps you sideload.', repo: 'GitHub repository',
    installed: 'Installed version', add: 'Track app', list: 'Tracked apps', refresh: 'Check all',
    check: 'Check', remove: 'Remove', empty: 'Add a public GitHub repository to get started.',
    invalid: 'Enter owner/repository or a GitHub repository URL.', duplicate: 'You already track this repository.',
    missing: 'No public release found for this channel.', limited: 'GitHub rate limit reached. Affected checks will retry after the reset.',
    failed: 'Could not reach GitHub. Try again.', storage: 'Local storage is unavailable. Changes may be lost.',
    update: 'Update available', current: 'Up to date', ahead: 'Installed version is newer',
    unknown: 'Version comparison unavailable', latest: 'Latest release', checking: 'Checking…',
    unchecked: 'Ready to check', checked: 'Last successful check', open: 'Open release',
    settings: 'GitHub settings', token: 'Personal access token (optional)', tokenSave: 'Use token', tokenRemove: 'Clear token',
    tokenHelp: 'Use a read-only GitHub token. It stays in this page’s memory until you close or reload it.',
    tokenSet: 'Using a GitHub token.', tokenUnset: 'Using GitHub without a token.',
    tokenHTTPS: 'A secure HTTPS connection is required to use a token.',
    rate: 'GitHub API requests paused until', unauthorized: 'GitHub rejected the token. Replace or clear it in Settings.',
    forbidden: 'GitHub denied access to this repository.',
    feed: 'From GitHub’s Atom feed.', redirect: 'From GitHub’s latest-release redirect.',
    edit: 'Edit installed version', done: 'Done', channel: 'Release channel',
    stable: 'Stable', beta: 'Beta', nightly: 'Nightly' },
  ar: { intro: 'تابع إصدارات GitHub المستقرة لتطبيقات الآيفون التي تثبّتها من خارج المتجر.', repo: 'مستودع GitHub',
    installed: 'الإصدار المثبّت', add: 'تابع التطبيق', list: 'التطبيقات المتابَعة', refresh: 'افحص الكل',
    check: 'افحص', remove: 'إزالة', empty: 'أضف مستودع GitHub عاماً للبدء.',
    invalid: 'أدخل owner/repository أو رابط مستودع GitHub.', duplicate: 'أنت تتابع هذا المستودع بالفعل.',
    missing: 'لم يُعثر على إصدار عام لهذه القناة.', limited: 'بلغت حد طلبات GitHub. سيُعاد الفحص بعد إعادة الضبط.',
    failed: 'تعذّر الاتصال بـ GitHub. حاول مرة أخرى.', storage: 'التخزين المحلي غير متاح وقد تفقد التغييرات.',
    update: 'يتوفر تحديث', current: 'محدّث', ahead: 'الإصدار المثبّت أحدث',
    unknown: 'تعذّرت مقارنة الإصدارين', latest: 'آخر إصدار', checking: 'جارٍ الفحص…',
    unchecked: 'جاهز للفحص', checked: 'آخر فحص ناجح', open: 'افتح الإصدار',
    settings: 'إعدادات GitHub', token: 'رمز الوصول الشخصي (اختياري)', tokenSave: 'استخدم الرمز', tokenRemove: 'امسح الرمز',
    tokenHelp: 'استخدم رمز GitHub للقراءة فقط. يبقى الرمز في ذاكرة الصفحة حتى تغلقها أو تعيد تحميلها.',
    tokenSet: 'يُستخدم رمز وصول GitHub.', tokenUnset: 'يُستخدم GitHub بدون رمز وصول.',
    tokenHTTPS: 'استخدام رمز الوصول يتطلب اتصال HTTPS آمناً.',
    rate: 'طلبات GitHub متوقفة مؤقتاً حتى', unauthorized: 'رفض GitHub الرمز. استبدله أو امسحه من الإعدادات.',
    forbidden: 'رفض GitHub الوصول إلى هذا المستودع.',
    feed: 'من موجز Atom في GitHub.', redirect: 'من رابط أحدث إصدار في GitHub.',
    edit: 'عدّل الإصدار المثبّت', done: 'تم', channel: 'قناة الإصدار',
    stable: 'مستقر', beta: 'تجريبي', nightly: 'ليلي' }
};

const byId = id => document.getElementById(id);
let language = 'en', items = [], notice = '', checkingAll = false;
const pending = new Set(), errors = new Map();
const client = new ReleaseClient();
const tokenAllowed = window.isSecureContext && window.location.protocol === 'https:';
let anonymousReset = 0;
let resetTimer;
try {
  language = localStorage.getItem('ipa-watch-language') === 'ar' ? 'ar' : 'en';
  items = JSON.parse(localStorage.getItem('ipa-watch-v1') ?? '[]');
  if (!Array.isArray(items)) items = [];
  for (const item of items) {
    const legacy = !channels.includes(item.channel);
    if (legacy) item.channel = 'stable';
    if (item.latest?.channel !== item.channel &&
        !matchesChannel(item.latest?.tag, item.channel)) item.latest = null;
    if (item.feed?.channel !== item.channel) item.feed = null;
    if (legacy && !item.latest) item.retry = true;
  }
  const reset = Number(localStorage.getItem('ipa-watch-anonymous-reset'));
  if (Number.isFinite(reset) && reset > Date.now()) anonymousReset = reset;
  client.blockedUntil = anonymousReset;
} catch { notice = 'storage'; }

const t = key => words[language][key];
function save() {
  try {
    localStorage.setItem('ipa-watch-v1', JSON.stringify(items));
    localStorage.setItem('ipa-watch-language', language);
    localStorage.setItem('ipa-watch-anonymous-reset', String(anonymousReset));
  } catch { notice = 'storage'; }
}
function element(tag, value) {
  const node = document.createElement(tag);
  if (value) node.textContent = value;
  return node;
}
function button(label, action) {
  const node = element('button', t(label));
  node.type = 'button';
  node.onclick = action;
  return node;
}
function link(label, url) {
  const node = element('a', label);
  if (githubURL(url)) node.href = url;
  return node;
}

function render() {
  const active = document.activeElement;
  const editing = active?.dataset.installedRepo;
  const selection = editing ? [active.selectionStart, active.selectionEnd] : null;
  let editor;
  document.documentElement.lang = language;
  document.documentElement.dir = language === 'ar' ? 'rtl' : 'ltr';
  byId('language').textContent = language === 'en' ? 'العربية' : 'English';
  byId('language').lang = language === 'en' ? 'ar' : 'en';
  for (const [id, key] of Object.entries({
    intro: 'intro', 'repo-label': 'repo', 'version-label': 'installed', 'add-label': 'add', 'channel-label': 'channel',
    tracked: 'list', refresh: 'refresh', settings: 'settings', 'token-label': 'token',
    'token-save': 'tokenSave', 'token-remove': 'tokenRemove'
  })) byId(id).textContent = t(key);
  for (const option of byId('channel').options) option.textContent = t(option.value);
  byId('token-help').textContent = t(tokenAllowed ? 'tokenHelp' : 'tokenHTTPS');
  byId('token-state').textContent = t(client.hasToken ? 'tokenSet' : 'tokenUnset');
  byId('token').disabled = byId('token-save').disabled = !tokenAllowed || checkingAll || pending.size > 0;
  byId('token-remove').disabled = !client.hasToken || checkingAll || pending.size > 0;
  const remaining = client.blockedUntil - Date.now();
  byId('rate').textContent = remaining > 0
    ? t('rate') + ' ' + new Date(client.blockedUntil).toLocaleString(language) : '';
  clearTimeout(resetTimer);
  if (remaining > 0 || items.some(item => item.retry)) {
    const delay = remaining > 0 ? remaining + 10 : checkingAll || pending.size ? 250 : 0;
    resetTimer = setTimeout(onCooldownTimer, Math.min(delay, 2_147_483_647));
  }
  byId('notice').textContent = notice ? t(notice) : '';
  byId('empty').textContent = items.length ? '' : t('empty');
  byId('refresh').disabled = checkingAll || !items.some(item => !pending.has(item));
  byId('list').replaceChildren(...items.map(item => {
    const row = element('li');
    const title = element('h3', item.repo);
    title.dir = 'ltr';
    const version = element('input');
    version.dir = 'ltr';
    version.enterKeyHint = 'done';
    version.maxLength = 100;
    version.value = item.installed;
    version.dataset.installedRepo = item.repo;
    if (editing === item.repo) editor = version;
    const label = element('label', t('edit'));
    label.append(version);
    const edit = element('form');
    const done = element('button', t('done'));
    edit.className = 'installed-editor';
    edit.append(label, done);
    edit.onsubmit = event => {
      event.preventDefault();
      document.activeElement?.blur();
      version.blur();
    };
    const channel = element('select');
    channel.disabled = pending.has(item);
    for (const value of channels) {
      const option = element('option', t(value));
      option.value = value;
      channel.append(option);
    }
    channel.value = item.channel;
    const channelLabel = element('label', t('channel'));
    channelLabel.append(channel);
    channel.onchange = () => {
      item.channel = channel.value;
      item.latest = item.feed = null;
      item.retry = false;
      save();
      checkItem(item);
    };
    const result = element('p');
    result.setAttribute('role', 'status');
    const release = item.feed ?? item.latest;
    const updateStatus = () => {
      const key = release ? status(item.installed, release.tag) : 'unchecked';
      result.textContent = t(key);
      result.className = key;
    };
    updateStatus();
    version.oninput = () => {
      item.installed = version.value;
      save();
      updateStatus();
      byId('notice').textContent = notice ? t(notice) : '';
    };
    row.append(title, channelLabel, edit, result);
    if (release) {
      const releaseTag = element('bdi', release.tag);
      const latest = element('p', t('latest') + ' ');
      latest.append(releaseTag, ' · ', link(t('open'), release.url));
      row.append(latest, element('small', t('checked') + ' ' +
        new Date(release.checked).toLocaleString(language)));
      if (item.feed) row.append(element('p', t(item.feed.source === 'redirect' ? 'redirect' : 'feed')));
      const assets = element('div');
      assets.className = 'actions';
      const assetSource = item.feed?.tag === item.latest?.tag ? item.latest : release;
      for (const asset of assetSource?.assets ?? []) assets.append(link(asset.name, asset.url));
      row.append(assets);
    }
    const alert = pending.has(item) ? 'checking' : errors.get(item);
    if (alert) {
      const message = element('p', t(alert));
      message.setAttribute('role', 'status');
      row.append(message);
    }
    const actions = element('div');
    actions.className = 'actions';
    const check = button('check', () => checkItem(item));
    check.disabled = pending.has(item);
    actions.append(check, button('remove', () => {
      items = items.filter(other => other !== item);
      errors.delete(item);
      save();
      render();
    }));
    row.append(actions);
    return row;
  }));
  if (editor && selection) {
    editor.focus({ preventScroll: true });
    editor.setSelectionRange(...selection);
  }
}

async function checkItem(item) {
  if (pending.has(item) || !items.includes(item)) return;
  pending.add(item);
  item.retry = false;
  errors.delete(item);
  render();
  try {
    const result = await client.check(item.repo, item.latest, item.feed, item.channel);
    if (items.includes(item)) {
      if (result.release) { item.latest = result.release; item.feed = null; }
      if (result.feed) item.feed = result.feed;
      if (result.warning) {
        errors.set(item, result.warning.message);
        item.retry = result.warning.message === 'limited';
      }
    }
  } catch (error) {
    if (items.includes(item)) {
      errors.set(item, Object.hasOwn(words[language], error.message) ? error.message : 'failed');
      item.retry = error.message === 'limited';
    }
  } finally {
    if (!client.hasToken) anonymousReset = client.blockedUntil;
    save();
    pending.delete(item);
    render();
  }
}

async function checkBatch(batch) {
  if (checkingAll) return;
  checkingAll = true;
  render();
  try {
    for (const item of batch) await checkItem(item);
  } finally {
    checkingAll = false;
    render();
  }
}

function onCooldownTimer() {
  if (client.blockedUntil > Date.now() || checkingAll || pending.size) {
    render();
    return;
  }
  client.blockedUntil = 0;
  if (!client.hasToken && anonymousReset) {
    anonymousReset = 0;
    save();
  }
  const retries = items.filter(item => item.retry);
  if (retries.length) void checkBatch(retries);
  else render();
}

byId('github-settings').onsubmit = event => {
  event.preventDefault();
  if (!tokenAllowed || pending.size || checkingAll) return;
  const token = byId('token').value.trim();
  byId('token').value = '';
  if (!token || /\s/.test(token)) return;
  client.setToken(token);
  errors.clear();
  render();
};
byId('token-remove').onclick = () => {
  client.setToken('');
  client.blockedUntil = anonymousReset;
  errors.clear();
  render();
};
byId('language').onclick = () => { language = language === 'en' ? 'ar' : 'en'; save(); render(); };
byId('refresh').onclick = () => checkBatch([...items]);
byId('add').onsubmit = event => {
  event.preventDefault();
  const repo = repository(byId('repo').value);
  if (!repo || items.some(item => item.repo === repo)) {
    notice = repo ? 'duplicate' : 'invalid';
    render();
    return;
  }
  const item = { repo, installed: byId('version').value.trim(), channel: byId('channel').value, latest: null };
  items.push(item);
  notice = '';
  document.activeElement?.blur();
  event.target.reset();
  save();
  checkItem(item);
};

render();
window.addEventListener('pageshow', render);
document.addEventListener('visibilitychange', () => { if (!document.hidden) render(); });
if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(console.warn);
