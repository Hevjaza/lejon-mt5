// Lejon Trader service worker:
// - cache-first for the app shell (versioned cache)
// - network-first for same-origin documents if you want a fresh shell, but
//   cache-first keeps the UI instant offline; APIs are cross-origin and
//   are left to the network (never cached here).
const CACHE = 'lejon-trader-v3';
const SHELL = [
  './',
  './index.html',
  './style.css?v=2',
  './app.js?v=3',
  './manifest.json',
  './icon-192.png',
  './icon-512.png',
  './apple-touch-icon.png'
];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  const url = new URL(e.request.url);
  if (url.origin !== location.origin) return; // APIs: network only, do not intercept

  // cache-first for the versioned shell
  e.respondWith(
    caches.match(e.request, { ignoreSearch: true }).then(cached => {
      if (cached) return cached;
      return fetch(e.request).then(r => {
        if (r.ok) {
          const copy = r.clone();
          caches.open(CACHE).then(c => c.put(e.request, copy));
        }
        return r;
      });
    })
  );
});
