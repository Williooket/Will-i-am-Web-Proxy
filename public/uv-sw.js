// Ultraviolet service worker (backup engine), scoped to /service/.
importScripts("/uv/uv.bundle.js");
importScripts("/uv-config.js");
importScripts(__uv$config.sw);

const uv = new UVServiceWorker();
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
self.addEventListener("fetch", (event) => {
  if (event.request.url.startsWith(location.origin + __uv$config.prefix)) event.respondWith(uv.fetch(event));
});
