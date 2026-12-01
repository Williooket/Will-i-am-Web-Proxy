// Scramjet 2 service worker. It hands proxied requests to the page's Scramjet controller
// and lets everything else (the dashboard itself) go to the network as normal.
importScripts("/controller/controller.sw.js");

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
self.addEventListener("message", () => {}); // keep-alive pings from the page
self.addEventListener("fetch", (event) => {
  try {
    if (self.$scramjetController && self.$scramjetController.shouldRoute(event)) {
      event.respondWith(self.$scramjetController.route(event));
    }
  } catch (e) {
    console.warn("[wiap sw]", e);
  }
});
