import { repository, status, release, githubURL } from './core.mjs';

const words = {
  en: { intro: 'Track stable GitHub releases for the iOS apps you sideload.', repo: 'GitHub repository',
    installed: 'Installed version', add: 'Track app', list: 'Tracked apps', refresh: 'Check all',
    check: 'Check', remove: 'Remove', empty: 'Add a public GitHub repository to get started.',
    invalid: 'Enter owner/repository or a GitHub repository URL.', duplicate: 'You already track this repository.',
    missing: 'No public stable release found.', limited: 'GitHub rate limit reached. Try again later.',
    failed: 'Could not reach GitHub. Try again.', storage: 'Local storage is unavailable. Changes may be lost.',
    update: 'Update available', current: 'Up to date', ahead: 'Installed version is newer',
    unknown: 'Version comparison unavailable', latest: 'Latest release', checking: 'Checking…',
    unchecked: 'Ready to check', checked: 'Last successful check', open: 'Open release', unset: 'Not entered' },
  ar: { intro: 'تابع إصدارات GitHub المستقرة لتطبيقات الآيفون التي تثبّتها من خارج المتجر.', repo: 'مستودع GitHub',
    installed: 'الإصدار المثبّت', add: 'تابع التطبيق', list: 'التطبيقات المتابَعة', refresh: 'افحص الكل',
    check: 'افحص', remove: 'إزالة', empty: 'أضف مستودع GitHub عاماً للبدء.',
    invalid: 'أدخل owner/repository أو رابط مستودع GitHub.', duplicate: 'أنت تتابع هذا المستودع بالفعل.',
    missing: 'لم يُعثر على إصدار مستقر عام.', limited: 'بلغت حد طلبات GitHub. جرّب لاحقاً.',
    failed: 'تعذّر الاتصال بـ GitHub. حاول مرة أخرى.', storage: 'التخزين المحلي غير متاح وقد تفقد التغييرات.',
    update: 'يتوفر تحديث', current: 'محدّث', ahead: 'الإصدار المثبّت أحدث',
    unknown: 'تعذّرت مقارنة الإصدارين', latest: 'آخر إصدار', checking: 'جارٍ الفحص…',
    unchecked: 'جاهز للفحص', checked: 'آخر فحص ناجح', open: 'افتح الإصدار', unset: 'غير مدخل' }
};

const byId = id => document.getElementById(id);
let language = 'en', items = [], notice = '', checkingAll = false;
const pending = new Set(), errors = new Map();
try {
  language = localStorage.getItem('ipa-watch-language') === 'ar' ? 'ar' : 'en';
  items = JSON.parse(localStorage.getItem('ipa-watch-v1') ?? '[]');
  if (!Array.isArray(items)) items = [];
} catch { notice = 'storage'; }

const t = key => words[language][key];
function save() {
  try {
    localStorage.setItem('ipa-watch-v1', JSON.stringify(items));
    localStorage.setItem('ipa-watch-language', language);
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
  document.documentElement.lang = language;
  document.documentElement.dir = language === 'ar' ? 'rtl' : 'ltr';
  byId('language').textContent = language === 'en' ? 'العربية' : 'English';
  byId('language').lang = language === 'en' ? 'ar' : 'en';
  for (const [id, key] of Object.entries({
    intro: 'intro', 'repo-label': 'repo', 'version-label': 'installed', 'add-label': 'add',
    tracked: 'list', refresh: 'refresh'
  })) byId(id).textContent = t(key);
  byId('notice').textContent = notice ? t(notice) : '';
  byId('empty').textContent = items.length ? '' : t('empty');
  byId('refresh').disabled = checkingAll || !items.some(item => !pending.has(item));
  byId('list').replaceChildren(...items.map(item => {
    const row = element('li');
    const title = element('h3', item.repo);
    title.dir = 'ltr';
    const version = element('input');
    version.dir = 'ltr';
    version.maxLength = 100;
    version.value = item.installed;
    const label = element('label', t('installed'));
    label.append(version);
    const result = element('p');
    result.setAttribute('role', 'status');
    const updateStatus = () => {
      const key = item.latest ? status(item.installed, item.latest.tag) : 'unchecked';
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
    row.append(title, label, result);
    if (item.latest) {
      const releaseTag = element('bdi', item.latest.tag);
      const latest = element('p', t('latest') + ' ');
      latest.append(releaseTag, ' · ', link(t('open'), item.latest.url));
      row.append(latest, element('small', t('checked') + ' ' +
        new Date(item.latest.checked).toLocaleString(language)));
      const assets = element('div');
      assets.className = 'actions';
      for (const asset of item.latest.assets) assets.append(link(asset.name, asset.url));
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
}

async function checkItem(item) {
  if (pending.has(item) || !items.includes(item)) return;
  pending.add(item);
  errors.delete(item);
  render();
  try {
    const latest = await release(item.repo);
    if (items.includes(item)) { item.latest = latest; save(); }
  } catch (error) {
    if (items.includes(item)) errors.set(item, ['limited', 'missing'].includes(error.message) ? error.message : 'failed');
  } finally {
    pending.delete(item);
    render();
  }
}

byId('language').onclick = () => { language = language === 'en' ? 'ar' : 'en'; save(); render(); };
byId('refresh').onclick = async () => {
  checkingAll = true;
  try {
    for (const item of [...items]) await checkItem(item);
  } finally {
    checkingAll = false;
    render();
  }
};
byId('add').onsubmit = event => {
  event.preventDefault();
  const repo = repository(byId('repo').value);
  if (!repo || items.some(item => item.repo === repo)) {
    notice = repo ? 'duplicate' : 'invalid';
    render();
    return;
  }
  const item = { repo, installed: byId('version').value.trim(), latest: null };
  items.push(item);
  notice = '';
  event.target.reset();
  save();
  checkItem(item);
};

render();
if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(console.warn);
