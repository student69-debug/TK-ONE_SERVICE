/* THK-Repair service worker (scope /THK-Repair/): shows Web Push notifications and opens the right page when one is tapped.
   It caches no pages and no data: only stamped program files (below) and the badge number (shared 'sa-badge' cache with Student Life, same origin).
   The push pipe is Student Life's: a device registered here also receives Student Life notices of the same person,
   so a tap on a non-repair notice opens Student Life. */
const V = '20261216b';
const ICON = 'img/icon-192.png?v=' + V;
const SL = '../Student-Affairs---Thk/';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));

async function badgeAdd(d) {
  try {
    const c = await caches.open('sa-badge');
    const r = await c.match('/n');
    const n = Math.max(0, (r ? Number(await r.text()) || 0 : 0) + d);
    await c.put('/n', new Response(String(n)));
    if (self.navigator.setAppBadge) await (n ? self.navigator.setAppBadge(n) : self.navigator.clearAppBadge());
  } catch (e) { /* no badge support */ }
}
async function badgeSet(n) {
  try {
    const c = await caches.open('sa-badge');
    await c.put('/n', new Response(String(n)));
    if (self.navigator.setAppBadge) await (n ? self.navigator.setAppBadge(n) : self.navigator.clearAppBadge());
  } catch (e) { /* */ }
}

self.addEventListener('push', (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { title: e.data ? e.data.text() : '' }; }
  let title = String(d.title || 'TK ONE SERVICES'), body = String(d.body || '');
  if (d.tag === 'test') { title = 'TK ONE SERVICES'; body = 'การแจ้งเตือนของ TK ONE SERVICES ใช้งานได้แล้วบนเครื่องนี้'; }
  e.waitUntil(Promise.all([
    self.registration.showNotification(title, { body, icon: ICON, badge: ICON, tag: d.tag || undefined, renotify: !!d.tag, data: { url: d.url || '#/' } }),
    badgeAdd(1),
  ]));
});

self.addEventListener('message', (e) => { if (e.data && typeof e.data.badge === 'number') e.waitUntil(badgeSet(e.data.badge)); });

// '#/repair/r/<id>' → '#/r/<id>', '#/repair/inv?…' → '#/inv?…', '#/repair' → '#/'; other '#/…' links belong to Student Life
function target(url) {
  const u = typeof url === 'string' && /^#\//.test(url) ? url : '#/';
  const m = u.match(/^#\/repair(\/.*|\?.*)?$/);
  if (m) return { mine: true, hash: '#' + ((m[1] || '/').replace(/^\?/, '/?') || '/') };
  if (u === '#/') return { mine: true, hash: '#/' };
  return { mine: false, hash: u };
}

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const t = target(e.notification.data && e.notification.data.url);
  e.waitUntil((async () => {
    const scope = self.registration.scope;
    const base = t.mine ? scope : new URL(SL, scope).href;
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const open = all.find((c) => c.url.startsWith(base));
    if (open) { await open.focus(); open.postMessage({ go: t.hash }); return; }
    await self.clients.openWindow(base + t.hash);
  })());
});

/* Program files (round 25e, 16 Dec 2026, owner item 3 "speed up loading"): js / css / pictures WITH a ?v= stamp are kept on the device
   (cache 'tk-static', cache-first) — a stamp changes with every deploy, so a new version is always downloaded once and the older copy of
   that file is deleted. Pages (index.html), Supabase, CDNs and unstamped files are never touched; no personal data is ever cached.
   Skipped on localhost (files change there without a new stamp). Cache name differs from Student Life's 'sa-static' (same origin). */
const STATIC = 'tk-static';
self.addEventListener('fetch', (e) => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  if (u.origin !== self.location.origin || /^(localhost|127\.0\.0\.1)$/.test(u.hostname)) return;
  if (!u.pathname.startsWith(new URL(self.registration.scope).pathname)) return;
  if (!u.searchParams.get('v') || !/\.(js|css|png|webp|jpe?g|svg|ico|ttf|webmanifest)$/i.test(u.pathname)) return;
  if (!self.caches) return;
  e.respondWith((async () => {
    const c = await caches.open(STATIC);
    const hit = await c.match(r);
    if (hit) return hit;
    const res = await fetch(r);
    if (res.ok && res.type === 'basic') {
      const copy = res.clone();
      e.waitUntil((async () => {
        for (const k of await c.keys()) { const ku = new URL(k.url); if (ku.pathname === u.pathname && ku.search !== u.search) await c.delete(k); }
        await c.put(r, copy);
      })());
    }
    return res;
  })());
});
