// cockpit-phoenix service worker: notifications, and the pages already seen kept for offline reading.
// Pages: network first, the last good copy when offline. Assets (digested): cache first. Never caches a refusal or a
// redirect (Cloudflare Access login). No inline code anywhere: the CSP is script-src 'self'.
const PAGES = "cockpit-phoenix-pages-v1"
const ASSETS = "cockpit-phoenix-assets-v1"

self.addEventListener("install", () => self.skipWaiting())
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k.startsWith("cockpit-phoenix-") && ![PAGES, ASSETS].includes(k)).map(k => caches.delete(k))))
    .then(() => self.clients.claim()))
})

const cacheable = response => response && response.ok && !response.redirected && response.type === "basic"

async function networkFirst(request) {
  const cache = await caches.open(PAGES)
  try {
    const response = await fetch(request)
    if (cacheable(response)) cache.put(request, response.clone())
    return response
  } catch (_e) {
    const copy = await cache.match(request, {ignoreSearch: false})
    return copy || new Response("<!DOCTYPE html><meta charset=utf-8><title>Hors ligne</title><p>Hors ligne : cette page n'a pas encore été vue sur cet appareil.</p>",
      {status: 503, headers: {"content-type": "text/html; charset=utf-8"}})
  }
}

async function cacheFirst(request) {
  const cache = await caches.open(ASSETS)
  const copy = await cache.match(request)
  if (copy) return copy
  const response = await fetch(request)
  if (cacheable(response)) cache.put(request, response.clone())
  return response
}

self.addEventListener("fetch", event => {
  const request = event.request
  const url = new URL(request.url)
  if (request.method !== "GET" || url.origin !== self.location.origin || url.pathname.startsWith("/live")) return
  if (request.mode === "navigate") return event.respondWith(networkFirst(request))
  if (url.pathname.startsWith("/assets/") || url.pathname.startsWith("/icons/")) return event.respondWith(cacheFirst(request))
})

self.addEventListener("push", event => {
  let push = {title: "Cockpit", body: "", url: "/", tag: "cockpit"}
  try { push = Object.assign(push, event.data.json()) } catch (_e) {}
  event.waitUntil(self.registration.showNotification(push.title, {body: push.body, tag: push.tag, data: {url: push.url}, icon: "/icons/icon-192.png"}))
})

self.addEventListener("notificationclick", event => {
  event.notification.close()
  const url = (event.notification.data && event.notification.data.url) || "/"
  event.waitUntil(self.clients.matchAll({type: "window"}).then(list => {
    for (const client of list) { if ("focus" in client) { client.navigate(url); return client.focus() } }
    return self.clients.openWindow(url)
  }))
})
