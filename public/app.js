"use strict";
// Will i am proxy: dashboard, tabs and proxy engines (Scramjet 2 with Ultraviolet as backup).

const $ = (id) => document.getElementById(id);
const DEFAULT_NAME = "Will i am proxy";
const ORIGIN = location.origin;
const wispUrl = (location.protocol === "https:" ? "wss" : "ws") + "://" + location.host + "/wisp/";
const SEARCH = {
  // SafeSearch is always on, so adult results don't show up in searches.
  google: { name: "Google", url: "https://www.google.com/search?safe=active&q=%s" },
  bing: { name: "Bing", url: "https://www.bing.com/search?adlt=strict&q=%s" },
  duckduckgo: { name: "DuckDuckGo", url: "https://duckduckgo.com/?kp=1&q=%s" },
  brave: { name: "Brave", url: "https://search.brave.com/search?safesearch=strict&q=%s" },
};
const TRANSPORT_NAMES = { libcurl: "libcurl", epoxy: "Epoxy" };
const SWATCHES = ["#ff8a1f", "#3b82ff", "#22c55e", "#ec4899", "#8b5cf6", "#0ea5e9", "#facc15"];
const DEFAULT_SHORTCUTS = [
  { name: "YouTube", url: "https://www.youtube.com/" },
  { name: "TikTok", url: "https://www.tiktok.com/" },
  { name: "Discord", url: "https://discord.com/app" },
  { name: "Reddit", url: "https://www.reddit.com/" },
  { name: "Wikipedia", url: "https://www.wikipedia.org/" },
  { name: "GitHub", url: "https://github.com/" },
];

/* ================= storage ================= */
const store = {
  get(k, d) { try { const v = localStorage.getItem("wiap:" + k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem("wiap:" + k, JSON.stringify(v)); } catch {} },
  keys() { try { return Object.keys(localStorage).filter((k) => k.startsWith("wiap:")); } catch { return []; } },
  clear() { this.keys().forEach((k) => { try { localStorage.removeItem(k); } catch {} }); },
};
if (store.get("design", 0) < 4) {
  // New dark dashboard: everyone starts on dark once. Light is still one click away in Settings.
  try { ["accent", "mode", "collapsed"].forEach((k) => localStorage.removeItem("wiap:" + k)); } catch {}
  document.documentElement.dataset.theme = "dark";
  document.documentElement.style.removeProperty("--accent");
  store.set("design", 4);
}
const isHex = (v) => typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v);
const isHttp = (v) => typeof v === "string" && /^https?:\/\//i.test(v);
const pick = (v, ok, d) => (ok(v) ? v : d);

const settings = {
  transport: pick(store.get("transport", "libcurl"), (v) => !!TRANSPORT_NAMES[v], "libcurl"),
  search: pick(store.get("search", store.get("engineSearch", "duckduckgo")), (v) => !!SEARCH[v], "duckduckgo"),
  accent: pick(store.get("accent", SWATCHES[0]), isHex, SWATCHES[0]),
  mode: store.get("mode", "dark") === "light" ? "light" : "dark",
  clock: store.get("clock", "24") === "12" ? "12" : "24",
};
const clean = (list, ok) => (Array.isArray(list) ? list.filter(ok) : []);
let shortcuts = clean(store.get("shortcuts2", DEFAULT_SHORTCUTS), (s) => s && typeof s.name === "string" && isHttp(s.url));
let visits = clean(store.get("history", []), (h) => h && isHttp(h.url)).slice(0, 100);

function randomId() {
  const a = new Uint8Array(14);
  crypto.getRandomValues(a);
  return Array.from(a, (b) => (b % 36).toString(36)).join("");
}
let uid = store.get("uid", "");
if (typeof uid !== "string" || !/^[a-z0-9]{8,40}$/.test(uid)) { uid = randomId(); store.set("uid", uid); }

/* ================= helpers ================= */
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
/* ---------- blocked sites ---------- */
// The server already refuses to connect to these. This shows a clear message instead of a broken page.
const blocked = { sites: [], words: [] };
fetch("/blocked.json", { cache: "no-store" }).then((r) => r.json()).then((b) => {
  blocked.sites = Array.isArray(b.sites) ? b.sites.map((h) => String(h).toLowerCase()) : [];
  blocked.words = Array.isArray(b.words) ? b.words.map((w) => String(w).toLowerCase()) : [];
}).catch(() => {});
function isBlocked(url) {
  let h;
  try { h = new URL(url).hostname.toLowerCase(); } catch { return false; }
  return blocked.sites.some((s) => h === s || h.endsWith("." + s)) || blocked.words.some((w) => h.includes(w));
}
function showBlocked(f, url) { f.src = "/blocked.html?site=" + encodeURIComponent(hostOf(url)); }

function hostOf(url) { try { return new URL(url).hostname.replace(/^www\./, ""); } catch { return url; } }
function toUrl(input) {
  const v = String(input || "").trim();
  if (!v) return null;
  try { const u = new URL(v); if (/^https?:$/.test(u.protocol)) return u.href; } catch {}
  if (/^[^\s/]+\.[^\s/]{2,}(\/.*)?$/.test(v) || /^localhost(:\d+)?(\/.*)?$/.test(v)) { try { return new URL("https://" + v).href; } catch {} }
  return SEARCH[settings.search].url.replace("%s", encodeURIComponent(v));
}
function hueOf(s) { let h = 0; for (const c of String(s)) h = (h * 31 + c.charCodeAt(0)) % 360; return h; }
function gradientFor(s) { const h = hueOf(s); return `hsl(${h} 62% 46%)`; }
function toast(text) {
  const t = $("toast");
  t.textContent = text;
  t.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => (t.hidden = true), 3400);
}
function isTyping(el) {
  if (!el) return false;
  const tag = (el.tagName || "").toLowerCase();
  return tag === "input" || tag === "textarea" || tag === "select" || el.isContentEditable;
}
function loadScript(src) {
  return new Promise((ok, fail) => {
    if (document.querySelector(`script[data-src="${src}"]`)) return ok();
    const s = document.createElement("script");
    s.src = src;
    s.dataset.src = src;
    s.onload = ok;
    s.onerror = () => fail(new Error("couldn't load " + src));
    document.head.appendChild(s);
  });
}
const withTimeout = (p, ms, msg) => Promise.race([p, new Promise((_, no) => setTimeout(() => no(new Error(msg)), ms))]);

/* ================= look and disguise ================= */
function inkFor(hex) {
  const n = parseInt(hex.slice(1), 16);
  return (0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) / 255 > 0.6 ? "#0b1226" : "#ffffff";
}
function applyTheme() {
  const r = document.documentElement;
  r.style.setProperty("--accent", settings.accent);
  r.style.setProperty("--accent-ink", inkFor(settings.accent));
  if (settings.mode === "dark") r.dataset.theme = "dark"; else delete r.dataset.theme;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.content = settings.mode === "dark" ? "#060b16" : "#ffffff";
  $("accent").value = settings.accent;
  document.querySelectorAll("#swatches button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.color === settings.accent)));
}


/* ================= views ================= */
let view = "home";
function setView(v) {
  // The Games button opens DuckMath as a locked full-screen page, like the P and N buttons.
  if (v === "games") { openLocked("g"); return; }
  view = v;
  document.body.dataset.view = v;
  document.querySelectorAll(".nav-item[data-go]").forEach((b) => b.setAttribute("aria-current", String(b.dataset.go === v)));
  if (v === "browser") { if (active && !active.url) setTimeout(() => $("address").focus(), 0); syncChrome(); }
  if (v === "home") setTimeout(() => $("homeAddress").focus(), 0);
  window.dispatchEvent(new CustomEvent("wiap:view", { detail: v }));
}
document.addEventListener("click", (e) => {
  const el = e.target.closest("[data-go]");
  if (!el || e.target.closest("form, input")) return;
  setView(el.dataset.go);
});
function toggleSidebar(force) {
  const hide = typeof force === "boolean" ? force : !document.documentElement.classList.contains("side-hidden");
  document.documentElement.classList.toggle("side-hidden", hide);
  store.set("sideHidden", hide);
  (hide ? $("sideShow") : $("sideToggle")).focus();
}
$("sideToggle").onclick = () => toggleSidebar(true);
$("sideShow").onclick = () => toggleSidebar(false);

/* ================= status ================= */
function setStatus(state, text) {
  $("pill").dataset.state = state;
  $("pillText").textContent = text;
  $("pill").title = text;
  $("connText").textContent = text;
  $("connDot").className = "dot" + (state === "ok" ? " ok" : state === "bad" ? " bad" : "");
  $("engineName").textContent = "Scramjet";
  $("connName").textContent = TRANSPORT_NAMES[settings.transport] + (state === "ok" ? " · connected" : state === "bad" ? " · offline" : " · connecting");
}

/* ================= proxy engines ================= */
const engine = { current: null, ready: null, available: null, sj: null, keepalive: null, boot: null, stale: false };

async function getAvailable() {
  if (!engine.available) {
    try { engine.available = await (await fetch("/engines.json", { cache: "no-store" })).json(); }
    catch { engine.available = { scramjet: true, transports: { libcurl: true, epoxy: true } }; }
  }
  return engine.available;
}

function waitActive(reg) {
  return new Promise((resolve, reject) => {
    const sw = reg.installing || reg.waiting || reg.active;
    if (!sw) return reject(new Error("the service worker did not start"));
    if (sw.state === "activated") return resolve(sw);
    sw.addEventListener("statechange", () => {
      if (sw.state === "activated") resolve(sw);
      if (sw.state === "redundant") reject(new Error("the service worker failed to install (in Codespaces, set port 8080 to Public)"));
    });
  });
}
async function registerSW(path, scope) {
  if (!("serviceWorker" in navigator)) throw new Error("this browser doesn't support service workers");
  if (!window.isSecureContext) throw new Error("the site must be opened over HTTPS (or localhost)");
  const reg = await navigator.serviceWorker.register(path, { scope, updateViaCache: "none" });
  return withTimeout(waitActive(reg), 15000, "timed out starting the service worker");
}

async function makeScramjetTransport(kind) {
  let t;
  if (kind === "epoxy") {
    await loadScript("/sj-epoxy/index.js");
    const E = self.EpoxyTransport && (self.EpoxyTransport.default || self.EpoxyTransport);
    if (typeof E !== "function") throw new Error("the Epoxy transport didn't load");
    t = new E({ wisp: wispUrl });
  } else {
    const m = await import("/sj-libcurl/index.mjs");
    const C = m.LibcurlClient || m.default;
    if (typeof C !== "function") throw new Error("the libcurl transport didn't load");
    t = new C({ wisp: wispUrl });
  }
  if (typeof t.init === "function") await t.init();
  return t;
}

// Scramjet's debug extras (source maps for rewritten scripts and timing logs for every script)
// cost a lot of CPU on slow Chromebooks and nobody using the proxy needs them. Only switch off
// options this Scramjet version actually has.
function tunedConfig(base) {
  if (!base || typeof base !== "object") return base;
  const cfg = { ...base };
  if (base.flags && typeof base.flags === "object") {
    cfg.flags = { ...base.flags };
    for (const k of ["sourcemaps", "rewriterLogs", "scramitize"]) if (k in cfg.flags) cfg.flags[k] = false;
  }
  return cfg;
}

async function startScramjet() {
  await registerSW("/sw.js", "/");
  if (!navigator.serviceWorker.controller) {
    await Promise.race([new Promise((r) => navigator.serviceWorker.addEventListener("controllerchange", r, { once: true })), sleep(4000)]);
  }
  if (!navigator.serviceWorker.controller) {
    if (!sessionStorage.getItem("wiap:swReload")) {
      sessionStorage.setItem("wiap:swReload", "1");
      saveTabs();
      location.reload();
      await new Promise(() => {});
    }
    throw new Error("the service worker isn't controlling the page yet; reload once");
  }
  sessionStorage.removeItem("wiap:swReload");
  await loadScript("/scramjet/scramjet.js");
  await loadScript("/controller/controller.api.js");
  if (!self.$scramjetController || !self.$scramjetController.Controller) throw new Error("Scramjet's controller didn't load");
  const transport = await makeScramjetTransport(settings.transport);
  const { Controller } = self.$scramjetController;
  const scramjetConfig = tunedConfig(self.$scramjet && self.$scramjet.defaultConfig);
  const paths = { scramjetPath: "/scramjet/scramjet.js", wasmPath: "/scramjet/scramjet.wasm", injectPath: "/controller/controller.inject.js" };
  const opts = { serviceworker: navigator.serviceWorker.controller, transport, config: paths, ...paths };
  if (scramjetConfig) opts.scramjetConfig = scramjetConfig;
  engine.sj = new Controller(opts);
  if (typeof engine.sj.wait === "function") await withTimeout(engine.sj.wait(), 20000, "Scramjet didn't start in time");
  await sleep(150);
  engine.boot = await pingSW();
  // Browsers put idle service workers to sleep; a small ping keeps Scramjet's routes alive.
  clearInterval(engine.keepalive);
  engine.keepalive = setInterval(() => { try { navigator.serviceWorker.controller?.postMessage("keepalive"); } catch {} }, 15000);
}
async function pingSW(ms = 2500) {
  if (!navigator.serviceWorker || !navigator.serviceWorker.controller) return null;
  const ctl = new AbortController();
  const stop = setTimeout(() => ctl.abort(), ms);
  try {
    const r = await fetch("/__wiap/boot", { cache: "no-store", signal: ctl.signal });
    return r.ok ? await r.text() : null; // a 404 means the worker didn't answer
  } catch { return null; }
  finally { clearTimeout(stop); }
}
// If the browser swaps in a new service worker (for example after an update), Scramjet is
// still tied to the old one and every page would 404. Reload once to reconnect.
if (navigator.serviceWorker) navigator.serviceWorker.addEventListener("controllerchange", () => {
  if (!engine.sj) return;
  engine.stale = true;
  if (anyPageOpen()) { saveTabs(); location.reload(); }
});

function ensureReady() {
  if (engine.ready) return engine.ready;
  engine.ready = (async () => {
    const av = await getAvailable();
    if (!av.scramjet) throw new Error("Scramjet isn't installed on the server (run npm install)");
    const tr = av.transports || {};
    if (tr[settings.transport] === false) {
      const other = settings.transport === "libcurl" ? "epoxy" : "libcurl";
      if (tr[other]) settings.transport = other;
    }
    engine.current = "scramjet";
    setStatus("wait", "Starting Scramjet…");
    await startScramjet();
    setStatus("ok", `Connected with Scramjet + ${TRANSPORT_NAMES[settings.transport]}`);
    paintEngine();
    return "scramjet";
  })().catch((e) => {
    console.warn("[wiap]", e);
    engine.ready = null;
    setStatus("bad", "Not connected: " + e.message);
    throw e;
  });
  return engine.ready;
}

async function switchTransport(v) {
  if (!TRANSPORT_NAMES[v] || v === settings.transport) return;
  settings.transport = v;
  store.set("transport", v);
  paintEngine();
  try {
    await ensureReady();
    setStatus("wait", "Switching connection…");
    if (engine.sj && typeof engine.sj.setTransport === "function") await engine.sj.setTransport(await makeScramjetTransport(v));
    else { saveTabs(); location.reload(); return; }
    setStatus("ok", `Connected with Scramjet + ${TRANSPORT_NAMES[v]}`);
    toast("Switched to " + TRANSPORT_NAMES[v]);
    tabs.forEach((t) => { if (t.url && t.loaded) loadInto(t, t.url, false); });
  } catch (e) {
    toast("Couldn't switch: " + e.message);
  }
}

/* ---------- reading the real address out of a proxied one ---------- */
function decodeProxied(href) {
  if (typeof href !== "string" || !href.startsWith(ORIGIN)) return null;
  const rest = href.slice(ORIGIN.length);
  const m = rest.match(/(https?:\/\/.*|https?%3A.*)$/i);
  if (!m) return null;
  let u = m[1];
  if (/^https?%3A/i.test(u)) { try { u = decodeURIComponent(u); } catch {} }
  return isHttp(u) ? u : null;
}
function realUrl(href, t) {
  if (!href) return null;
  href = String(href).trim();
  if (/^(javascript|data|blob|about|mailto|tel):/i.test(href)) return null;
  if (href.startsWith(ORIGIN)) return decodeProxied(href);
  if (isHttp(href)) return href;
  try { return new URL(href, t && t.url ? t.url : undefined).href; } catch { return null; }
}

/* ================= tabs ================= */
const tabs = [];
let active = null, seq = 0;

function saveTabs() {
  try {
    sessionStorage.setItem("wiap:tabs", JSON.stringify({ urls: tabs.map((t) => t.url), active: Math.max(0, tabs.indexOf(active)) }));
  } catch {}
}

// Websites run in a sandbox with every permission they need EXCEPT opening pop-ups or taking
// over the whole tab. So the browser itself stops ads from escaping, even ones that fire
// before the page has finished loading. Links you click still open as proxy tabs (the proxy
// handles those itself).
const SANDBOX = "allow-scripts allow-same-origin allow-forms allow-modals allow-downloads allow-pointer-lock allow-presentation allow-orientation-lock allow-storage-access-by-user-activation";

function frameFor(t) {
  if (!t.frame) {
    const f = document.createElement("iframe");
    f.title = "Page";
    f.hidden = true;
    f.setAttribute("sandbox", SANDBOX);
    f.setAttribute("allow", "fullscreen; autoplay; clipboard-read; clipboard-write; encrypted-media; picture-in-picture; camera; microphone; display-capture; gamepad; gyroscope; accelerometer");
    f.addEventListener("load", () => onFrameLoad(t));
    $("frames").appendChild(f);
    t.frame = f;
  }
  return t.frame;
}

function newTab(url, background) {
  const t = { id: ++seq, url: null, title: "", frame: null, sj: null, btn: null, loading: false, loaded: false, tries: 0, bgSince: Date.now() };
  tabs.push(t);
  if (url) { t.url = url; t.title = hostOf(url); t.loading = true; frameFor(t); }
  if (!background || !active) select(t);
  else renderTabs();
  if (url) navigate(url, t);
  saveTabs();
  return t;
}

function select(t) {
  active = t;
  t.bgSince = 0;
  tabs.forEach((x) => {
    if (x.frame) x.frame.hidden = !(x === t && x.url);
    if (x !== t && !x.bgSince) x.bgSince = Date.now();
  });
  if (t.url && !t.loaded && !t.loading) navigate(t.url, t);
  syncChrome();
  renderTabs();
  saveTabs();
}

function syncChrome() {
  const t = active;
  $("emptyBrowser").hidden = !!(t && t.url);
  $("status").hidden = true;
  if (document.activeElement !== $("address")) $("address").value = (t && t.url) || "";
  $("loadbar").hidden = !(t && t.loading);
  updateStar();
}

function closeTab(t) {
  const i = tabs.indexOf(t);
  if (i < 0) return;
  if (t.frame) t.frame.remove();
  if (t.btn) t.btn.remove();
  tabs.splice(i, 1);
  if (!tabs.length) { active = null; newTab(); }
  else if (active === t) select(tabs[Math.min(i, tabs.length - 1)]);
  else renderTabs();
  saveTabs();
}

function renderTabs() {
  const newBtn = $("newTab");
  tabs.forEach((t) => {
    if (!t.btn) {
      const b = document.createElement("div");
      b.className = "tab";
      b.setAttribute("role", "tab");
      b.tabIndex = 0;
      b.innerHTML = '<span></span><button type="button" class="x" aria-label="Close tab" title="Close tab"><svg class="ic"><use href="#i-close"/></svg></button>';
      b.addEventListener("click", (e) => (e.target.closest(".x") ? closeTab(t) : select(t)));
      b.addEventListener("auxclick", (e) => { if (e.button === 1) { e.preventDefault(); closeTab(t); } });
      b.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); select(t); } });
      t.btn = b;
    }
    if (t.btn.parentNode !== $("tabs")) $("tabs").insertBefore(t.btn, newBtn);
    const label = t.url ? t.title || hostOf(t.url) : "New tab";
    const span = t.btn.firstChild;
    if (span.textContent !== label) { span.textContent = label; t.btn.title = label; }
    t.btn.setAttribute("aria-selected", String(t === active));
    t.btn.classList.toggle("loading", t.loading);
    t.btn.classList.toggle("asleep", !!(t.url && !t.frame && t !== active));
  });
  const open = tabs.filter((t) => t.url).length;
  $("tabCount").hidden = !open;
  $("tabCount").textContent = open;
}

function showStatus(text, isError, retry) {
  const s = $("status");
  s.textContent = text;
  s.className = "status" + (isError ? " error" : "");
  if (retry) {
    const row = document.createElement("div");
    row.className = "row";
    const b = document.createElement("button");
    b.type = "button";
    b.className = "chipbtn";
    b.textContent = "Try again";
    b.onclick = retry;
    row.appendChild(b);
    s.appendChild(row);
  }
  s.hidden = false;
}

function loadInto(t, url, record) {
  const f = frameFor(t);
  if (isBlocked(url)) {
    t.url = url;
    t.title = "Blocked";
    t.loading = false;
    t.loaded = true;
    showBlocked(f, url);
    if (t === active) { f.hidden = false; syncChrome(); }
    renderTabs();
    return;
  }
  t.loading = true;
  t.loaded = true;
  if (!t.sj) t.sj = engine.sj.createFrame(f);
  t.sj.go(url);
  if (record) addVisit(url, hostOf(url));
  if (t === active) { f.hidden = false; $("loadbar").hidden = false; }
  renderTabs();
}

async function navigate(input, t) {
  const url = toUrl(input);
  if (!url) return;
  if (engine.stale) { saveTabs(); location.href = "/?q=" + encodeURIComponent(url); return; }
  if (!t) t = active && !active.url ? active : null;
  if (!t) { newTab(url); setView("browser"); return; }
  t.url = url;
  t.title = hostOf(url);
  t.loading = true;
  t.tries = 0;
  frameFor(t);
  saveTabs();
  if (t === active) { $("address").value = url; syncChrome(); if (view !== "browser") setView("browser"); }
  const s = $("status");
  if (!engine.current && t === active) showStatus("Connecting…");
  try {
    await ensureReady();
  } catch (e) {
    t.loading = false;
    t.loaded = false;
    renderTabs();
    if (t === active) { $("loadbar").hidden = true; showStatus("Couldn't start the proxy: " + e.message, true, () => navigate(url, t)); }
    return;
  }
  if (t === active) s.hidden = true;
  try { loadInto(t, url, true); }
  catch (e) { t.loading = false; renderTabs(); if (t === active) showStatus("Couldn't open that page: " + e.message, true, () => navigate(url, t)); }
  saveTabs();
}

function sync(t) {
  if (!t.frame || !t.url || !t.loaded) return;
  try {
    const w = t.frame.contentWindow;
    const real = decodeProxied(w.location.href);
    if (real && isBlocked(real)) { t.url = real; t.title = "Blocked"; showBlocked(t.frame, real); return; }
    if (real && real !== t.url) { t.url = real; addVisit(real, hostOf(real)); saveTabs(); }
    const title = (w.document.title || "").trim();
    if (title && title !== t.title) { t.title = title; retitleVisit(t.url, title); }
  } catch {}
  if (t === active) { if (document.activeElement !== $("address")) $("address").value = t.url; updateStar(); }
}

// Keep new windows and "open in new tab" links (like sign-in pop-ups) inside the proxy,
// and let the quick exit key work while a proxied page has focus.
function hookWin(frame, ctx, openUrl) {
  let w;
  try { w = frame.contentWindow; if (!w || w.__wiapHooked) return; w.__wiapHooked = true; } catch { return; }
  try { w.addEventListener("keydown", quickExitKey, true); } catch {}
  try {
    w.document.addEventListener("click", (e) => {
      const a = e.target && e.target.closest && e.target.closest("a[target]");
      if (!a) return;
      const target = (a.getAttribute("target") || "").toLowerCase();
      if (!target || target === "_self" || target === "_parent" || target === "_top") return;
      // Never let a link open a real browser tab outside the proxy.
      e.preventDefault();
      e.stopImmediatePropagation();
      const real = realUrl(a.href, ctx);
      if (!real) { toast("Blocked a pop-up"); return; }
      if (isBlocked(real)) { toast("That site is blocked"); return; }
      openUrl(real, e.ctrlKey || e.metaKey);
    }, true);
  } catch {}
  try {
    // Ads use pop-ups to throw people onto other sites. A page may only open a new tab when
    // you actually clicked something, the tab always opens inside the proxy, and pop-ups the
    // proxy can't read (blank windows) are blocked instead of opening as a real browser tab.
    w.open = function (u) {
      const clicked = !!(w.navigator.userActivation && w.navigator.userActivation.isActive);
      const real = u ? realUrl(String(u), ctx) : null;
      if (!clicked || !real) { toast("Blocked a pop-up"); return null; }
      if (isBlocked(real)) { toast("That site is blocked"); return null; }
      return openUrl(real, false);
    };
  } catch {}
}
function hookFrame(t) {
  hookWin(t.frame, t, (real, bg) => { const nt = newTab(real, bg); return nt.frame ? nt.frame.contentWindow : null; });
}

function onFrameLoad(t) {
  if (!t.url || !t.loaded) return;
  // Scramjet can briefly miss the very first request; if we landed on our own 404, try again.
  try {
    if (t.frame.contentDocument && t.frame.contentDocument.querySelector('meta[name="wiap-404"]') && t.tries < 3) {
      t.tries++;
      const f = t.frame;
      setTimeout(() => { if (t.frame === f && t.url) loadInto(t, t.url, false); }, 500 * t.tries); // skip if the tab went to sleep or closed
      return;
    }
  } catch {}
  t.loading = false;
  if (t === active) $("loadbar").hidden = true;
  sync(t);
  hookFrame(t);
  renderTabs();
}

setInterval(() => { if (document.hidden) return; tabs.forEach(sync); renderTabs(); }, 1000);

/* ---------- sleeping tabs ---------- */
// Every open page keeps using memory and CPU, even when you can't see it. On a Chromebook
// that adds up fast, so tabs left in the background go to sleep and reload when you click them.
const SLEEP_AFTER = 5 * 60 * 1000, MAX_AWAKE = 3;
function sleepTab(t) {
  if (!t.frame || t === active) return;
  t.frame.remove(); // frees the page's memory and stops its sound
  t.frame = null;
  t.sj = null;
  t.loaded = false;
  t.loading = false;
}
setInterval(() => {
  const now = Date.now();
  const awake = tabs.filter((t) => t !== active && t.frame);
  awake.forEach((t) => { if (t.bgSince && now - t.bgSince > SLEEP_AFTER) sleepTab(t); });
  // Never keep more than a few background pages running at once.
  tabs.filter((t) => t !== active && t.frame).sort((a, b) => b.bgSince - a.bgSince).slice(MAX_AWAKE).forEach(sleepTab);
  renderTabs();
}, 30000);

/* ================= history ================= */
function addVisit(url, title) {
  if (!isHttp(url)) return;
  const old = visits.find((h) => h.url === url);
  visits = [{ url, title: (old && old.title) || title || hostOf(url), t: Date.now() }, ...visits.filter((h) => h.url !== url)].slice(0, 100);
  store.set("history", visits);
  renderVisits();
}
function retitleVisit(url, title) {
  const h = visits.find((x) => x.url === url);
  if (h && h.title !== title) { h.title = title; store.set("history", visits); renderVisits(); }
}
function renderVisits() {
  $("hist").replaceChildren(...visits.slice(0, 40).map((h) => { const o = document.createElement("option"); o.value = h.url; o.label = h.title; return o; }));
  const recent = visits.slice(0, 8);
  $("recentBox").hidden = !recent.length;
  $("recent").replaceChildren(...recent.map((h) => {
    const a = document.createElement("a");
    a.href = "#";
    a.textContent = h.title || hostOf(h.url);
    a.title = h.url;
    a.addEventListener("click", (e) => { e.preventDefault(); navigate(h.url); });
    return a;
  }));
}

/* ================= shortcuts ================= */
let editing = false, addMode = null;
function saveShortcuts() { store.set("shortcuts2", shortcuts); renderShortcuts(); updateStar(); }
function renderShortcuts() {
  const box = $("quick");
  box.classList.toggle("editing", editing);
  const tiles = shortcuts.map((s, i) => {
    const a = document.createElement("a");
    a.className = "tile";
    a.href = "#";
    a.title = s.url;
    const b = document.createElement("b");
    b.textContent = (s.name.trim()[0] || "?").toUpperCase();
    b.style.background = gradientFor(s.name);
    const span = document.createElement("span");
    span.textContent = s.name;
    const x = document.createElement("button");
    x.type = "button";
    x.className = "x";
    x.setAttribute("aria-label", "Remove " + s.name);
    x.innerHTML = '<svg class="ic"><use href="#i-close"/></svg>';
    a.append(b, span, x);
    a.addEventListener("click", (e) => {
      e.preventDefault();
      if (e.target.closest(".x")) { shortcuts.splice(i, 1); saveShortcuts(); }
      else if (!editing) navigate(s.url);
    });
    return a;
  });
  if (editing) {
    const add = document.createElement("a");
    add.className = "tile add";
    add.href = "#";
    add.innerHTML = '<b><svg class="ic"><use href="#i-plus"/></svg></b><span>Add</span>';
    add.addEventListener("click", (e) => { e.preventDefault(); openAdd("shortcut"); });
    tiles.push(add);
  }
  box.replaceChildren(...tiles);
  $("editQuick").textContent = editing ? "Done editing" : "Edit shortcuts";
}
function openAdd(mode, name = "", url = "") {
  addMode = mode;
  $("addTitle").textContent = mode === "game" ? "Add a game" : "Add shortcut";
  $("addSubmit").textContent = mode === "game" ? "Add game" : "Add shortcut";
  $("addName").value = name;
  $("addUrl").value = url;
  $("addDlg").showModal();
  $(name ? "addUrl" : "addName").focus();
}
$("addForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const url = toUrl($("addUrl").value);
  const name = $("addName").value.trim();
  if (!url || !name) return;
  if (addMode === "game") window.dispatchEvent(new CustomEvent("wiap:addgame", { detail: { name, url } }));
  else { shortcuts.push({ name, url }); saveShortcuts(); toast("Added " + name); }
  $("addDlg").close();
});
$("editQuick").onclick = () => { editing = !editing; renderShortcuts(); };
function updateStar() {
  const star = $("star");
  const on = !!(active && active.url && shortcuts.some((s) => s.url === active.url));
  star.classList.toggle("on", on);
  star.title = on ? "Remove from shortcuts" : "Add to shortcuts";
  star.setAttribute("aria-label", star.title);
}
$("star").onclick = () => {
  if (!active || !active.url) return;
  const i = shortcuts.findIndex((s) => s.url === active.url);
  if (i >= 0) { shortcuts.splice(i, 1); toast("Removed from shortcuts"); }
  else { shortcuts.push({ name: (active.title || hostOf(active.url)).slice(0, 30), url: active.url }); toast("Added to shortcuts"); }
  saveShortcuts();
};

/* ================= settings page ================= */
function paintSeg(id, value) { $(id).querySelectorAll("button").forEach((b) => b.setAttribute("aria-checked", String(b.dataset.v === value))); }
function seg(id, value, onChange) {
  $(id).querySelectorAll("button").forEach((b) => { b.onclick = () => { if (b.disabled) return; paintSeg(id, b.dataset.v); onChange(b.dataset.v); }; });
  paintSeg(id, value);
}
function paintEngine() {
  paintSeg("transportSeg", settings.transport);
  const tr = engine.available && engine.available.transports;
  if (tr) $("transportSeg").querySelectorAll("button").forEach((b) => { b.disabled = tr[b.dataset.v] === false; });
}
seg("transportSeg", settings.transport, switchTransport);
function setSearch(v) {
  settings.search = v;
  store.set("search", v);
  paintSeg("searchSeg", v);
  $("engineSelect").value = v;
}
seg("searchSeg", settings.search, setSearch);
$("engineSelect").addEventListener("change", (e) => { setSearch(e.target.value); $("homeAddress").focus(); });
seg("modeSeg", settings.mode, (v) => { settings.mode = v; store.set("mode", v); applyTheme(); });
SWATCHES.forEach((c) => {
  const b = document.createElement("button");
  b.type = "button";
  b.dataset.color = c;
  b.style.background = c;
  b.setAttribute("aria-label", "Theme colour " + c);
  b.onclick = () => { settings.accent = c; store.set("accent", c); applyTheme(); };
  $("swatches").appendChild(b);
});
$("accent").addEventListener("input", (e) => { settings.accent = e.target.value; store.set("accent", settings.accent); applyTheme(); });
$("reconnect").onclick = async () => {
  engine.ready = null;
  try { await ensureReady(); toast("Reconnected"); } catch (e) { toast("Couldn't connect: " + e.message); }
};
$("cloak").onclick = () => {
  const w = window.open("about:blank", "_blank");
  if (!w) return toast("Pop-up blocked. Allow pop-ups for this site and try again.");
  const d = w.document;
  d.title = proxyName();
  const icon = d.createElement("link");
  icon.rel = "icon";
  icon.href = ORIGIN + "/logo.png";
  d.head.appendChild(icon);
  d.documentElement.style.height = "100%";
  d.body.style.cssText = "margin:0;height:100%;overflow:hidden;background:#f6f7fa";
  const f = d.createElement("iframe");
  f.src = ORIGIN + "/";
  f.style.cssText = "border:0;width:100%;height:100%";
  f.setAttribute("allow", "fullscreen; autoplay; camera; microphone; display-capture; clipboard-read; clipboard-write; gamepad");
  d.body.appendChild(f);
};
$("clearHist").onclick = () => { visits = []; store.set("history", visits); renderVisits(); toast("History cleared"); };
$("exportData").onclick = () => {
  const data = {};
  store.keys().forEach((k) => { if (k !== "wiap:uid") data[k] = localStorage.getItem(k); });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([JSON.stringify({ wiap: 1, data }, null, 2)], { type: "application/json" }));
  a.download = "will-i-am-proxy-backup.json";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
};
$("importData").onclick = () => $("importFile").click();
$("importFile").addEventListener("change", async (e) => {
  try {
    const j = JSON.parse(await e.target.files[0].text());
    if (!j || j.wiap !== 1 || typeof j.data !== "object") throw new Error();
    Object.entries(j.data).forEach(([k, v]) => { if (k.startsWith("wiap:") && k !== "wiap:uid" && typeof v === "string") localStorage.setItem(k, v); });
    toast("Imported. Reloading…");
    setTimeout(() => location.reload(), 700);
  } catch { toast("That isn't a Will i am proxy backup file."); }
  e.target.value = "";
});
$("resetAll").onclick = (e) => {
  const b = e.currentTarget;
  if (!b.dataset.armed) {
    b.dataset.armed = "1";
    b.textContent = "Click again to confirm";
    setTimeout(() => { delete b.dataset.armed; b.textContent = "Reset everything"; }, 3000);
    return;
  }
  const keepUid = uid;
  store.clear();
  store.set("uid", keepUid);
  location.reload();
};
document.querySelectorAll("dialog").forEach((d) => d.addEventListener("click", (e) => { if (e.target === d || e.target.closest("[data-close]")) d.close(); }));

/* ================= toolbar and keys ================= */
function activeWin() { try { return active && active.url && active.frame ? active.frame.contentWindow : null; } catch { return null; } }
$("form").addEventListener("submit", (e) => {
  e.preventDefault();
  const v = $("address").value;
  if (!active) newTab();
  navigate(v, active);
  $("address").blur();
});
$("homeForm").addEventListener("submit", (e) => { e.preventDefault(); const v = $("homeAddress").value; $("homeAddress").value = ""; navigate(v); });
$("address").addEventListener("focus", () => $("address").select());
$("address").addEventListener("keydown", (e) => { if (e.key === "Escape") { $("address").value = (active && active.url) || ""; $("address").blur(); } });
$("newTab").onclick = () => { newTab(); setView("browser"); $("address").focus(); };
$("back").onclick = () => { try { activeWin().history.back(); } catch {} };
$("forward").onclick = () => { try { activeWin().history.forward(); } catch {} };
$("reload").onclick = () => {
  if (!active || !active.url) return;
  active.loading = true;
  $("loadbar").hidden = false;
  renderTabs();
  try { activeWin().location.reload(); } catch { loadInto(active, active.url, false); }
};
$("fullscreen").onclick = () => { if (active && active.frame) active.frame.requestFullscreen?.(); };

document.addEventListener("keydown", (e) => {
  if (pk.open) return; // the Pokémon page only closes with its Back button
  if (e.altKey && !e.ctrlKey && !e.metaKey) {
    const k = e.key.toLowerCase();
    if (k === "t") { e.preventDefault(); newTab(); setView("browser"); $("address").focus(); }
    else if (k === "w") { e.preventDefault(); if (active) closeTab(active); }
    else if (k === "a") { e.preventDefault(); setView("ai"); }
    else if (k === "g") { e.preventDefault(); setView("games"); }
    else if (k === "h") { e.preventDefault(); setView("home"); }
    else if (k === "s") { e.preventDefault(); toggleSidebar(); }
    else if (/^[1-9]$/.test(k) && tabs[+k - 1]) { e.preventDefault(); select(tabs[+k - 1]); setView("browser"); }
    return;
  }
  if (e.key === "/" && !isTyping(e.target) && !document.querySelector("dialog[open]") && (view === "home" || view === "browser")) {
    e.preventDefault();
    (view === "browser" ? $("address") : $("homeAddress")).focus();
  }
});

/* ================= clock ================= */
const pad = (n) => String(n).padStart(2, "0");
function tick() {
  const d = new Date();
  const h = d.getHours();
  $("greet").textContent = h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
  const h12 = h % 12 || 12;
  $("clockHM").textContent = (settings.clock === "12" ? h12 : pad(h)) + ":" + pad(d.getMinutes());
  $("clockS").textContent = pad(d.getSeconds());
  $("clockAP").textContent = settings.clock === "12" ? (h < 12 ? "AM" : "PM") : "";
  $("clockDate").textContent = d.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" });
}
// Ticks every second, but only while you can see the home page.
setInterval(() => { if (!document.hidden && view === "home") tick(); }, 1000);
seg("clockSeg", settings.clock, (v) => { settings.clock = v; store.set("clock", v); tick(); });

/* ================= proxy name ================= */
function proxyName() { const n = store.get("name", ""); return typeof n === "string" && n.trim() ? n.trim().slice(0, 30) : DEFAULT_NAME; }
function applyName() {
  const n = proxyName();
  $("brand").textContent = n;
  $("title").textContent = n;
  document.title = n;
  // In Blank tab mode the proxy runs inside the about:blank tab, so rename that tab too.
  try { if (window.top !== window && window.top.location.href === "about:blank") window.top.document.title = n; } catch {}
  $("proxyName").value = n === DEFAULT_NAME ? "" : n;
}
$("nameSetForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const n = $("proxyName").value.trim().slice(0, 30);
  store.set("name", n);
  applyName();
  toast(n ? "Renamed to " + n : "Name reset");
});
$("proxyNameReset").onclick = () => { store.set("name", ""); applyName(); toast("Back to " + DEFAULT_NAME); };

/* ================= picture viewers ================= */
function openViewer(id, focusId) { $(id).hidden = false; $(focusId).focus(); }
function closeViewers() { document.querySelectorAll(".viewer").forEach((v) => (v.hidden = true)); }
$("heroLogo").onclick = () => openViewer("secret", "secretBack");
$("secretBack").onclick = () => { closeViewers(); $("heroLogo").focus(); };
document.querySelectorAll(".viewer").forEach((v) => v.addEventListener("click", (e) => { if (e.target === v) closeViewers(); }));
document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeViewers(); });

/* ================= stay inside the proxy ================= */
// A website (or an ad on it) can try to take over the whole proxy tab and send you somewhere
// else. Chrome tells us before that happens, so cancel it and open the site in a proxy tab.
// Things you do yourself (typing in Chrome's address bar, the quick exit key) still work.
let leavingOnPurpose = false;
if (window.navigation && typeof window.navigation.addEventListener === "function") {
  window.navigation.addEventListener("navigate", (e) => {
    if (leavingOnPurpose || !e.cancelable) return;
    let dest;
    try { dest = new URL(e.destination.url); } catch { return; }
    if (dest.origin === location.origin || !/^https?:$/.test(dest.protocol)) return;
    e.preventDefault();
    if (pk.open) { pkGo(dest.href); return; }
    newTab(dest.href);
    setView("browser");
    toast("Kept you inside the proxy");
  });
}

/* ================= quick exit key ================= */
const exit = {
  on: store.get("exitOn", true) !== false,
  key: typeof store.get("exitKey", "`") === "string" ? store.get("exitKey", "`") : "`",
  url: pick(store.get("exitUrl", "https://www.google.com/"), isHttp, "https://www.google.com/"),
  listening: false,
};
function keyLabel(k) { return k === " " ? "Space" : k.length === 1 ? k.toUpperCase() : k; }
function quickExitKey(e) {
  if (!exit.on || exit.listening || e.repeat) return;
  if (e.key.toLowerCase() !== exit.key.toLowerCase() || e.ctrlKey || e.altKey || e.metaKey) return;
  e.preventDefault();
  e.stopPropagation();
  // replace() so pressing Back doesn't come straight back to the proxy
  leavingOnPurpose = true;
  try { window.top.location.replace(exit.url); } catch { location.replace(exit.url); }
}
document.addEventListener("keydown", quickExitKey, true);
function paintExit() {
  paintSeg("exitSeg", exit.on ? "on" : "off");
  $("exitKey").textContent = exit.listening ? "Press a key…" : keyLabel(exit.key);
  $("exitUrl").value = exit.url;
}
seg("exitSeg", exit.on ? "on" : "off", (v) => { exit.on = v === "on"; store.set("exitOn", exit.on); });
$("exitKey").onclick = () => {
  exit.listening = true;
  paintExit();
  const grab = (e) => {
    e.preventDefault();
    e.stopPropagation();
    document.removeEventListener("keydown", grab, true);
    exit.listening = false;
    if (e.key !== "Escape" && !["Shift", "Control", "Alt", "Meta", "Tab", "Enter"].includes(e.key)) {
      exit.key = e.key;
      store.set("exitKey", exit.key);
      toast("Quick exit key is now " + keyLabel(exit.key));
    }
    paintExit();
  };
  document.addEventListener("keydown", grab, true);
};
$("exitUrl").addEventListener("change", () => {
  const u = toUrl($("exitUrl").value);
  if (u && isHttp(u) && !u.includes("?q=")) { exit.url = u; store.set("exitUrl", u); toast("Quick exit goes to " + hostOf(u)); }
  paintExit();
});

/* ================= locked pages (the P and N buttons) ================= */
// One big locked page: no tabs, no address bar, only "Back to menu" at the top.
const LOCKED = {
  p: { url: "https://classicgamezone.com/game-series/pok%C3%A9mon-games", title: "Pokémon games", btn: "pBtn" },
  n: { url: "https://neal.fun/", title: "Neal.fun", btn: "nBtn" },
  g: { url: "https://duckmath.org/", title: "Games", btn: "navGames" },
};
const pk = { open: false, which: null, frame: null, sj: null, url: null, tries: 0 };
function pkGo(url) {
  if (isBlocked(url)) { toast("That site is blocked"); return null; }
  pk.url = url;
  $("pkLoad").hidden = false;
  if (!pk.sj) pk.sj = engine.sj.createFrame(pk.frame);
  pk.sj.go(url);
  return pk.frame.contentWindow;
}
async function openLocked(which) {
  const page = LOCKED[which];
  if (!page || pk.open) return;
  if (engine.stale) { saveTabs(); sessionStorage.setItem("wiap:pk", which); location.reload(); return; }
  pk.open = true;
  pk.which = which;
  sessionStorage.setItem("wiap:pk", which);
  closeViewers();
  $("pkTitle").textContent = page.title;
  $("pk").hidden = false;
  $("pkLoad").hidden = false;
  $("pkBack").focus();
  try { await ensureReady(); }
  catch (e) { toast("Couldn't start the proxy: " + e.message); closeLocked(); return; }
  if (!pk.open) return;
  const f = document.createElement("iframe");
  f.title = page.title;
  f.setAttribute("allow", "fullscreen; autoplay; gamepad; clipboard-read; clipboard-write");
  f.setAttribute("sandbox", SANDBOX);
  f.addEventListener("load", () => {
    if (!pk.open || pk.frame !== f) return;
    try {
      if (f.contentDocument && f.contentDocument.querySelector('meta[name="wiap-404"]') && pk.tries < 3) {
        pk.tries++;
        setTimeout(() => pk.open && pk.frame === f && pkGo(pk.url), 500 * pk.tries);
        return;
      }
    } catch {}
    $("pkLoad").hidden = true;
    // Links and pop-ups that would open a new tab load right here instead.
    hookWin(f, pk, (real) => pkGo(real));
  });
  $("pkFrame").replaceChildren(f);
  pk.frame = f;
  pk.sj = null;
  pk.tries = 0;
  pkGo(page.url);
}
function closeLocked() {
  const btn = pk.which && LOCKED[pk.which] ? LOCKED[pk.which].btn : "pBtn";
  pk.open = false;
  pk.which = null;
  sessionStorage.removeItem("wiap:pk");
  $("pkFrame").replaceChildren(); // removing the page also stops its sound
  pk.frame = null;
  pk.sj = null;
  $("pk").hidden = true;
  setView("home");
  $(btn).focus();
}
$("pBtn").onclick = () => openLocked("p");
$("nBtn").onclick = () => openLocked("n");
$("pkBack").onclick = closeLocked;
// The P and N only show up once you scroll down the home page.
function paintP() { $("lockBtns").classList.toggle("show", $("view-home").scrollTop > 120); }
$("view-home").addEventListener("scroll", paintP, { passive: true });
paintP();

/* ================= waking up after sleep ================= */
// When a Chromebook sleeps, Chrome may stop the service worker. When it wakes up, check once
// (a tiny request, nothing heavy). If the worker was restarted, reload so Scramjet starts clean.
// This never starts a new connection engine: doing that on a slow Chromebook made lag worse.
let waking = false, lastBeat = Date.now(), hiddenAt = 0;
function anyPageOpen() { return pk.open || tabs.some((t) => t.url && t.loaded); }
async function recover() {
  if (waking || !engine.sj || engine.stale) return;
  waking = true;
  try {
    const boot = await pingSW(5000);
    if (boot && boot === engine.boot) return; // all good, nothing to do
    engine.stale = true;
    if (anyPageOpen()) { saveTabs(); sessionStorage.setItem("wiap:woke", "1"); location.reload(); }
    else setStatus("ok", "Ready (reconnects on your next page)");
  } finally { waking = false; }
}
// Timers stop while the device sleeps, so a gap of over a minute means it just woke up.
setInterval(() => {
  const now = Date.now();
  if (!document.hidden && now - lastBeat > 60000) recover();
  lastBeat = now;
}, 10000);
document.addEventListener("visibilitychange", () => {
  if (document.hidden) { hiddenAt = Date.now(); return; }
  lastBeat = Date.now();
  if (hiddenAt && Date.now() - hiddenAt > 300000) recover();
  hiddenAt = 0;
  tick();
});
document.addEventListener("resume", recover); // Chrome's "page was frozen" event
window.addEventListener("pageshow", (e) => { if (e.persisted) recover(); });

/* ================= shared API for ai.js and games.js ================= */
window.WIAP = {
  toast, store, isTyping, uid, gradientFor, hueOf, setView, openAdd,
  open(url) { navigate(url); },
};

/* ================= start ================= */
// Ultraviolet was removed in v2.5: uninstall its old service worker from browsers that still have it.
if (navigator.serviceWorker && navigator.serviceWorker.getRegistrations) {
  navigator.serviceWorker.getRegistrations().then((regs) => regs.forEach((r) => { if (r.scope.endsWith("/service/")) r.unregister(); })).catch(() => {});
}
applyTheme();
applyName();
tick();
paintEngine();
setSearch(settings.search);
paintExit();
renderShortcuts();
renderVisits();
setStatus("wait", "Starting up…");

(function restore() {
  let saved = null;
  try { saved = JSON.parse(sessionStorage.getItem("wiap:tabs") || "null"); } catch {}
  const q = new URLSearchParams(location.search).get("q");
  if (saved && Array.isArray(saved.urls) && saved.urls.some(Boolean)) {
    saved.urls.forEach((u) => {
      const t = { id: ++seq, url: isHttp(u) ? u : null, title: isHttp(u) ? hostOf(u) : "", frame: null, sj: null, btn: null, loading: false, loaded: false, tries: 0, bgSince: Date.now() };
      tabs.push(t);
    });
    active = tabs[Math.min(saved.active || 0, tabs.length - 1)];
    renderTabs();
    if (active.url) { select(active); setView("browser"); } else setView("home");
  } else {
    newTab();
    setView("home");
  }
  if (q) { try { history.replaceState(null, "", "/"); } catch {} navigate(q); }
  if (LOCKED[sessionStorage.getItem("wiap:pk")]) openLocked(sessionStorage.getItem("wiap:pk"));
  if (sessionStorage.getItem("wiap:woke")) { sessionStorage.removeItem("wiap:woke"); toast("Reconnected after sleep"); }
})();
getAvailable().then(() => { paintEngine(); ensureReady().catch(() => {}); });
