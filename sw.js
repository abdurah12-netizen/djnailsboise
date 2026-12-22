// DJ Nails dashboard service worker. Registered only by admin.html.
//
// What it does:
//   - shows push notifications (new booking requests, new reviews) and opens the right dashboard tab on tap;
//   - shows a tiny "No signal" page if the dashboard is opened with no connection.
// What it never does: cache data. It does not touch Supabase or any other request; the only thing
// it stores is offline.html. The public site (index.html) is never intercepted.
'use strict';

const SHELL = 'dj-shell-v2'; // v2: rose-copper offline page
const OFFLINE = '/offline.html';
const DASHBOARD = '/admin.html';

self.addEventListener('install', event => {
  event.waitUntil(caches.open(SHELL).then(c => c.add(new Request(OFFLINE, { cache: 'reload' }))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k !== SHELL).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

// Only page loads of the dashboard itself, and only as a fallback when the network fails.
self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.mode !== 'navigate' || req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || (url.pathname !== DASHBOARD && url.pathname !== '/admin')) return;
  event.respondWith(fetch(req).catch(() => caches.match(OFFLINE)));
});

// Only same-site dashboard links, so a push can never send the phone somewhere else.
function safeUrl(u) {
  try {
    const url = new URL(u || DASHBOARD + '#requests', self.location.origin);
    if (url.origin === self.location.origin && url.pathname === DASHBOARD) return url.pathname + url.search + url.hash;
  } catch (e) { /* fall through */ }
  return DASHBOARD + '#requests';
}

self.addEventListener('push', event => {
  let msg = {};
  try { msg = event.data ? event.data.json() : {}; } catch (e) { msg = { body: event.data ? event.data.text() : '' }; }
  const title = String(msg.title || 'DJ Nails').slice(0, 80);
  const options = {
    body: String(msg.body || 'Something new is waiting in your dashboard.').slice(0, 200),
    icon: '/icons/icon-192.png',
    badge: '/icons/badge-96.png',
    tag: msg.tag ? String(msg.tag).slice(0, 64) : undefined,
    renotify: !!msg.tag,
    data: { url: safeUrl(msg.url) }
  };
  event.waitUntil(Promise.all([
    self.registration.showNotification(title, options),
    // An open dashboard refreshes its lists.
    self.clients.matchAll({ type: 'window', includeUncontrolled: true })
      .then(list => list.forEach(c => c.postMessage({ type: 'dj-refresh' })))
  ]));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const target = safeUrl(event.notification.data && event.notification.data.url);
  const hash = new URL(target, self.location.origin).hash.slice(1) || 'requests';
  event.waitUntil((async () => {
    const list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const open = list.find(c => { const p = new URL(c.url).pathname; return p === DASHBOARD || p === '/admin'; });
    if (open) {
      await open.focus();
      open.postMessage({ type: 'dj-open', tab: hash });
      return;
    }
    await self.clients.openWindow(target);
  })());
});
