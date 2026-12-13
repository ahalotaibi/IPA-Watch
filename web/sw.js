const cacheName = 'ipa-watch-shell-v57';
const files = ['./', './index.html', './style.css', './core.mjs', './app.mjs', './folders.mjs', './string-tables.mjs', './version.mjs',
  './releases.mjs', './inventory.mjs', './imports.mjs', './catalogs.mjs', './discovery.mjs', './nightly.mjs', './ipa.mjs', './website.mjs', './translations.mjs', './manifest.webmanifest', './icon-192.png', './icon-512.png', './icons/itorrent.png',
  './landing.html', './landing.css', './lighthouse-loop.mp4', './lighthouse-background.jpg'];
const isAppPage = url => {
  const scope = new URL(self.registration.scope);
  return url.origin === scope.origin &&
    (url.pathname === scope.pathname || url.pathname === new URL('./index.html', scope).pathname);
};
self.addEventListener('install', event => {
  event.waitUntil(caches.open(cacheName).then(cache => cache.addAll(files)).then(() => self.skipWaiting()));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = new URL(self.registration.scope);
  const key = event.notification.data?.appKey;
  if (typeof key === 'string') url.searchParams.set('update', key);
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const current = windows.find(client => isAppPage(new URL(client.url)));
    if (current) {
      if (typeof key === 'string') current.postMessage({ type: 'openUpdate', key });
      return current.focus();
    }
    return self.clients.openWindow(url.href);
  })());
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys
    .filter(key => key.startsWith('ipa-watch-shell-') && key !== cacheName)
    .map(key => caches.delete(key)))));
});
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || !url.href.startsWith(self.registration.scope)) return;
  // Marketing and other pages must load as requested, not as the app shell.
  if (event.request.mode === 'navigate' && !isAppPage(url)) return;
  event.respondWith(caches.open(cacheName).then(async cache => {
    if (event.request.mode === 'navigate') {
      return await cache.match(event.request) ?? await cache.match('./index.html') ?? fetch(event.request);
    }
    return await cache.match(event.request) ?? fetch(event.request);
  }));
});
