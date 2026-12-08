// Scramjet 2 service worker. It hands proxied requests to the page's Scramjet controller
// and lets everything else (the dashboard itself) go to the network as normal.
importScripts("/controller/controller.sw.js");

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
// A new id every time the browser starts this worker. After a Chromebook sleeps, the page
// fetches it: a different id means the worker was restarted and Scramjet must start fresh.
// (This uses a fetch, not a message, so it can never get mixed up with Scramjet's own messages.)
const BOOT = Date.now().toString(36) + Math.random().toString(36).slice(2);
self.addEventListener("message", () => {}); // keep-alive pings from the page
self.addEventListener("fetch", (event) => {
  if (new URL(event.request.url).pathname === "/__wiap/boot") {
    event.respondWith(new Response(BOOT, { headers: { "Cache-Control": "no-store" } }));
    return;
  }
  try {
    if (self.$scramjetController && self.$scramjetController.shouldRoute(event)) {
      // Proxied sites only ever load inside the proxy's own tabs (iframes). If a website
      // manages to open one as a real browser tab (a pop-up ad, a middle-click, a form),
      // don't load the site there: show the "pop-up blocked" page instead.
      if (event.request.mode === "navigate" && event.request.destination === "document") {
        event.respondWith(Response.redirect("/blocked.html?popup=1", 302));
        return;
      }
      event.respondWith(self.$scramjetController.route(event));
    }
  } catch (e) {
    console.warn("[wiap sw]", e);
  }
});
