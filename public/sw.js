// Scramjet 2 service worker. It hands proxied requests to the page's Scramjet controller
// and lets everything else (the dashboard itself) go to the network as normal.
importScripts("/controller/controller.sw.js");

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
// A new id every time the browser starts this worker. After a Chromebook sleeps, the page
// asks for it: a different id means the worker was restarted and Scramjet must start fresh.
const BOOT = Date.now().toString(36) + Math.random().toString(36).slice(2);
self.addEventListener("message", (event) => {
  if (event.data === "wiap:ping" && event.ports && event.ports[0]) event.ports[0].postMessage(BOOT);
});
self.addEventListener("fetch", (event) => {
  try {
    if (self.$scramjetController && self.$scramjetController.shouldRoute(event)) {
      event.respondWith(self.$scramjetController.route(event));
    }
  } catch (e) {
    console.warn("[wiap sw]", e);
  }
});
