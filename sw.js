// Minimal service worker: makes the app installable. Always uses the network (live data), falls back to cached page shell only when offline.
const CACHE = "mwc-accounts-v31";
const SHELL = ["./", "./index.html", "./weekly/", "./manifest.webmanifest", "./icon-192.png", "./icon-512.png"];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const u = new URL(e.request.url);
  if (e.request.method !== "GET" || u.origin !== location.origin || u.pathname.endsWith("/version.json")) return; // never touch database calls or the version check
  e.respondWith(fetch(e.request).then(r => { const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); return r; })
    .catch(() => caches.match(e.request).then(r => r || caches.match(new URL("./index.html", self.registration.scope).href))));
});

/* ---------- Push reminders: Do it now / Snooze 1 hr / Tomorrow ---------- */
const SB_URL = "https://dafgtxkjlayabmoikccw.supabase.co";
const SB_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRhZmd0eGtqbGF5YWJtb2lrY2N3Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc3NjMwNjIsImV4cCI6MjExMzMzOTA2Mn0.83jQ80tpbD8Zj4hcWiDqzzBta20OSVrvkiGckWOvmMA";
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { title: "Lekha", body: e.data ? e.data.text() : "" }; }
  const max = (self.Notification && Notification.maxActions) || 2;
  const all = [{ action: "do", title: "✅ Do it now" }, { action: "snooze", title: "⏰ Snooze 1 hr" }, { action: "tomorrow", title: "📅 Tomorrow" }];
  // most phones show 2 buttons: then tapping the message itself is "Do it now"
  const actions = String(d.key || "").startsWith("test:") ? [] : (max >= 3 ? all : all.slice(1));
  const body = (d.body || "") + (max < 3 && actions.length ? "\nTap to do it now." : "");
  e.waitUntil(self.registration.showNotification(d.title || "Lekha", {
    body, icon: "icon-192.png", badge: "icon-192.png", tag: d.tag || d.key || "lekha", renotify: true,
    requireInteraction: /^(dt:.*:-1|dt:.*:0|hod:)/.test(d.key || ""), vibrate: [120, 60, 120],
    data: d, actions
  }));
});
self.addEventListener("notificationclick", e => {
  const n = e.notification, d = n.data || {};
  n.close();
  if ((e.action === "snooze" || e.action === "tomorrow") && d.tok) {
    const msg = { title: String(d.title || "").replace(/^🔁\s*/, ""), body: d.body || "", url: d.url || "./" };
    e.waitUntil(fetch(SB_URL + "/rest/v1/rpc/push_action", {
      method: "POST", headers: { "Content-Type": "application/json", apikey: SB_KEY, Authorization: "Bearer " + SB_KEY },
      body: JSON.stringify({ p_token: d.tok, p_key: String(d.key || "").replace(/:s\d+$/, ""), p_action: e.action, p_msg: msg })
    }).catch(() => {}));
    return;
  }
  const url = new URL(d.url || "./", self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(cs => {
    const c = cs.find(x => x.url.startsWith(self.registration.scope));
    if (c) { c.postMessage({ type: "lk-go", url }); return c.focus(); }
    return self.clients.openWindow(url);
  }));
});
