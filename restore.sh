# Recreates every file of Will i am proxy, saves it to GitHub, then installs and starts it.
if [ ! -d .git ]; then echo "Run this in your repository folder."; else
mkdir -p src public
echo "Writing files..."
cat > package.json <<'WIAP_END_OF_FILE'
{
  "name": "will-i-am-proxy",
  "version": "2.0.0",
  "description": "Will i am proxy: a fast web proxy with games, AI and live chat.",
  "type": "module",
  "license": "AGPL-3.0-or-later",
  "private": true,
  "engines": { "node": ">=20" },
  "scripts": {
    "start": "node src/index.js",
    "dev": "node --watch src/index.js"
  },
  "dependencies": {
    "@fastify/compress": "^8.0.1",
    "@fastify/static": "^8.0.4",
    "@mercuryworkshop/bare-mux": "^2.1.7",
    "@mercuryworkshop/epoxy-transport": "^2.1.27",
    "@mercuryworkshop/libcurl-transport": "^1.5.2",
    "@mercuryworkshop/scramjet": "^2.1.0",
    "@mercuryworkshop/scramjet-controller": "^0.1.0",
    "@mercuryworkshop/wisp-js": "^0.4.1",
    "@titaniumnetwork-dev/ultraviolet": "^3.2.10",
    "fastify": "^5.2.1",
    "sj-epoxy": "npm:@mercuryworkshop/epoxy-transport@^3.0.1",
    "sj-libcurl": "npm:@mercuryworkshop/libcurl-transport@^2.0.5"
  }
}
WIAP_END_OF_FILE
cat > config.json <<'WIAP_END_OF_FILE'
{
  "port": 8080,
  "blockedHosts": []
}
WIAP_END_OF_FILE
cat > .gitignore <<'WIAP_END_OF_FILE'
node_modules
.env
.chat-admin-key
.ai-keys.json
update.sh
WIAP_END_OF_FILE
cat > .npmrc <<'WIAP_END_OF_FILE'
legacy-peer-deps=true
fund=false
audit=false
WIAP_END_OF_FILE
cat > README.md <<'WIAP_END_OF_FILE'
<p align="center">
  <img src="public/logo.png" alt="Will i am proxy logo" width="130">
</p>

<h1 align="center">Will i am proxy</h1>

<p align="center">A self-hosted web proxy with a built-in games library, AI chat and live chat. Built as a learning project to explore service workers, web proxies and real-time web apps.</p>

---

## What's inside

- **Browser** built on Scramjet 2, with Ultraviolet as a backup engine
- **Games** library that opens games from their official sites
- **Verity AI** that talks to Claude, ChatGPT or Gemini using your own API keys
- **Live chat** with pictures, screenshots and camera photos, plus moderation tools
- **Clean design** with light and dark mode, tabs, shortcuts and history
- **Blank tab mode** (in Settings) that opens the proxy inside an about:blank tab, so the address bar shows about:blank instead of the site's address

---

## Run it on your own computer

You need [Node.js](https://nodejs.org) 20 or newer.

**1. Download the code**
Click the green **Code** button on this page, then **Download ZIP**, and unzip it.

**2. Install and start**
Open a terminal in the unzipped folder and run:

```bash
npm install --legacy-peer-deps
npm start
```

**3. Open it**
Go to **http://localhost:8080** in your browser.

> The page may reload itself once the first time. That's normal.

---

## Host it for other people

To let others use it, run it on a server you rent, such as a small VPS. Use the same two commands as above, then put it behind HTTPS (service workers only work on HTTPS or localhost).

Please check your hosting provider's rules first: some don't allow proxies. Don't host it on GitHub Codespaces. Codespaces is only for developing and testing code, not for running public sites.

---

## Extras (optional)

**Turn on Verity AI**
Make a file called `.ai-keys.json` in the main folder and paste in the key for each AI you want. Leave the others empty.

```json
{
  "claude": { "key": "", "model": "claude-sonnet-5-5" },
  "chatgpt": { "key": "", "model": "chat-latest" },
  "gemini": { "key": "", "model": "gemini-3.8-flash" },
  "dailyLimit": 300
}
```

Get keys from [Google AI Studio](https://aistudio.google.com/apikey) (Gemini), [OpenAI](https://platform.openai.com/api-keys) (ChatGPT) or [Anthropic](https://console.anthropic.com) (Claude). AI providers charge for use, so keep your keys secret and never upload this file.

**Become a chat moderator**
Make a file called `.chat-admin-key` with any password inside, then restart. Enter that password under **Settings → Chat** to delete messages and ban people.

---

## Something not working?

| Problem | Fix |
| --- | --- |
| `npm install` shows a version error | Run `npm install --legacy-peer-deps` again. |
| A site won't load | In **Settings**, try the other connection type, or the Ultraviolet engine. |
| Google sign-in fails | Some sites, like Google, block sign-ins through any proxy. |

---

## Use it responsibly

Only use this where you're allowed to. Follow your school's, workplace's and network's rules, and the terms of any site you visit or host on.

<p align="center">Built with Scramjet, Ultraviolet, Wisp and Fastify · AGPL-3.0</p>
WIAP_END_OF_FILE
cat > src/index.js <<'WIAP_END_OF_FILE'
import { createServer } from "node:http";
import { readFileSync, existsSync, readdirSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import Fastify from "fastify";
import fastifyStatic from "@fastify/static";
import fastifyCompress from "@fastify/compress";
import { server as wisp } from "@mercuryworkshop/wisp-js/server";
import { createChat } from "./chat.js";
import { createAI } from "./ai.js";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const config = JSON.parse(readFileSync(join(root, "config.json"), "utf8"));
const port = Number(process.env.PORT) || config.port;
const mods = join(root, "node_modules");

// Find the folder inside a package that holds a given file, so package layout changes don't break us.
function findDir(pkg, file, depth = 4) {
  const start = join(mods, pkg);
  if (!existsSync(start)) return null;
  const walk = (dir, d) => {
    if (existsSync(join(dir, file))) return dir;
    if (d === 0) return null;
    for (const name of readdirSync(dir)) {
      if (name === "node_modules" || name.startsWith(".")) continue;
      const p = join(dir, name);
      try { if (statSync(p).isDirectory()) { const hit = walk(p, d - 1); if (hit) return hit; } } catch {}
    }
    return null;
  };
  return walk(start, depth);
}
const firstDir = (list) => { for (const [pkg, file] of list) { const d = findDir(pkg, file); if (d) return d; } return null; };

const dirs = {
  uv: findDir("@titaniumnetwork-dev/ultraviolet", "uv.bundle.js"),
  baremux: findDir("@mercuryworkshop/bare-mux", "worker.js"),
  epoxy: findDir("@mercuryworkshop/epoxy-transport", "index.mjs"),
  libcurl: findDir("@mercuryworkshop/libcurl-transport", "index.mjs"),
  scramjet: firstDir([["@mercuryworkshop/scramjet", "scramjet.wasm"], ["@mercuryworkshop/scramjet", "scramjet.js"]]),
  controller: firstDir([["@mercuryworkshop/scramjet-controller", "controller.api.js"], ["@mercuryworkshop/scramjet", "controller.api.js"]]),
  sjLibcurl: findDir("sj-libcurl", "index.mjs"),
  sjEpoxy: firstDir([["sj-epoxy", "index.js"], ["sj-epoxy", "index.mjs"]]),
};
const engines = {
  scramjet: !!(dirs.scramjet && dirs.controller && (dirs.sjLibcurl || dirs.sjEpoxy)),
  uv: !!(dirs.uv && dirs.baremux && (dirs.libcurl || dirs.epoxy)),
  transports: {
    scramjet: { libcurl: !!dirs.sjLibcurl, epoxy: !!dirs.sjEpoxy },
    uv: { libcurl: !!dirs.libcurl, epoxy: !!dirs.epoxy },
  },
};

Object.assign(wisp.options, {
  allow_udp_streams: false,
  dns_servers: ["1.1.1.1", "1.0.0.1"],
  hostname_blacklist: (config.blockedHosts || []).map((h) => new RegExp(`(^|\\.)${h.replace(/\./g, "\\.")}$`)),
});

const readSecret = (file) => { const p = join(root, file); return existsSync(p) ? readFileSync(p, "utf8").trim() : ""; };
const chat = createChat({ adminKey: process.env.CHAT_ADMIN_KEY || readSecret(".chat-admin-key") });
const ai = createAI({ keyFile: join(root, ".ai-keys.json") });

const app = Fastify({
  logger: false,
  serverFactory: (handler) =>
    createServer((req, res) => {
      if (chat.handle(req, res) || ai.handle(req, res)) return;
      handler(req, res);
    }).on("upgrade", (req, socket, head) => {
      if (req.url.startsWith("/chat/ws")) chat.upgrade(req, socket, head);
      else if (req.url.endsWith("/wisp/")) wisp.routeRequest(req, socket, head);
      else socket.end();
    }),
});

await app.register(fastifyCompress, { global: true, threshold: 512 });

const year = 60 * 60 * 24 * 365;
let first = true;
async function mount(prefix, dir, cache) {
  if (!dir) return;
  await app.register(fastifyStatic, {
    root: dir,
    prefix,
    decorateReply: first,
    setHeaders(res, path) {
      res.setHeader("Cache-Control", cache ? `public, max-age=${year}, immutable` : "no-cache");
      if (path.endsWith(".wasm")) res.setHeader("Content-Type", "application/wasm");
    },
  });
  first = false;
}

await mount("/", join(root, "public"), false);
await mount("/uv/", dirs.uv, false);
await mount("/baremux/", dirs.baremux, false);
await mount("/epoxy/", dirs.epoxy, false);
await mount("/libcurl/", dirs.libcurl, false);
await mount("/scramjet/", dirs.scramjet, false);
await mount("/scram/", dirs.scramjet, false);
await mount("/controller/", dirs.controller, false);
await mount("/sj-libcurl/", dirs.sjLibcurl, false);
await mount("/sj-epoxy/", dirs.sjEpoxy, false);

app.get("/engines.json", (_req, reply) => reply.header("Cache-Control", "no-store").send(engines));
app.setNotFoundHandler((_req, reply) => reply.code(404).sendFile("404.html"));

const close = async () => { await app.close(); process.exit(0); };
process.on("SIGINT", close);
process.on("SIGTERM", close);

await app.listen({ port, host: "0.0.0.0" });
console.log(`Will i am proxy is running on http://localhost:${port}`);
console.log(`Engines: Scramjet ${engines.scramjet ? "ready" : "MISSING"}, Ultraviolet ${engines.uv ? "ready" : "MISSING"}`);
for (const [k, v] of Object.entries(dirs)) if (!v) console.log(`  (not found: ${k})`);
WIAP_END_OF_FILE
cat > src/chat.js <<'WIAP_END_OF_FILE'
// Public chat for Will i am proxy. No extra packages.
// Live updates travel over a small built-in WebSocket (the same kind of connection the proxy uses,
// so it gets through tunnels like Codespaces). Clients also poll every few seconds as a safety net.
// Messages live in memory only.
import { createHash, timingSafeEqual } from "node:crypto";

const MAX_TEXT = 500;
const MAX_IMAGE = 1_600_000;
const MAX_BODY = 1_800_000;
const KEEP_MESSAGES = 150;
const KEEP_IMAGES = 30;
const MIN_GAP_MS = 700;
const IMG_RE = /^data:image\/(png|jpeg|webp|gif);base64,[A-Za-z0-9+/]+={0,2}$/;
const UID_RE = /^[a-z0-9]{8,40}$/;
const COLORS = ["#60a5fa", "#f472b6", "#34d399", "#fbbf24", "#a78bfa", "#22d3ee", "#fb7185", "#a3e635"];
const WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

export function createChat({ adminKey = "" } = {}) {
  const messages = [];
  const sockets = new Set();
  const seen = new Map(); // uid -> last seen
  const lastPost = new Map();
  const buckets = new Map();
  const banned = new Set();
  let nextId = 1;
  let lastOnline = -1;

  const now = () => Date.now();
  const ipOf = (req) => (String(req.headers["x-forwarded-for"] || "").split(",")[0].trim() || req.socket.remoteAddress || "?");
  const colorFor = (uid) => COLORS[createHash("sha256").update(uid).digest()[0] % COLORS.length];
  const cleanName = (n) => String(n || "").replace(/[\u0000-\u001f\u007f<>]/g, "").replace(/\s+/g, " ").trim().slice(0, 24);
  const cleanText = (t) => String(t || "").replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, "").trim().slice(0, MAX_TEXT);
  const pub = (m) => ({ id: m.id, t: m.t, name: m.name, color: m.color, text: m.text, image: m.image ? "/chat/img/" + m.id : null, imageGone: m.imageGone });

  function isAdmin(key) {
    if (!adminKey || typeof key !== "string") return false;
    const a = Buffer.from(key), b = Buffer.from(adminKey);
    return a.length === b.length && timingSafeEqual(a, b);
  }

  function onlineCount() {
    const t = now();
    for (const s of sockets) if (s.uid) seen.set(s.uid, t);
    for (const [uid, last] of seen) if (t - last > 20_000) seen.delete(uid);
    return seen.size;
  }

  /* ---------- tiny WebSocket server ---------- */
  function frame(opcode, payload) {
    const len = payload.length;
    let head;
    if (len < 126) head = Buffer.from([0x80 | opcode, len]);
    else if (len < 65536) { head = Buffer.alloc(4); head[0] = 0x80 | opcode; head[1] = 126; head.writeUInt16BE(len, 2); }
    else { head = Buffer.alloc(10); head[0] = 0x80 | opcode; head[1] = 127; head.writeBigUInt64BE(BigInt(len), 2); }
    return Buffer.concat([head, payload]);
  }

  function upgrade(req, socket) {
    const key = req.headers["sec-websocket-key"];
    if (!key || String(req.headers.upgrade || "").toLowerCase() !== "websocket") { socket.destroy(); return; }
    const accept = createHash("sha1").update(key + WS_GUID).digest("base64");
    socket.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n");
    socket.setNoDelay(true);
    socket.setKeepAlive(true, 15_000);

    const url = new URL(req.url, "http://local");
    const uid = url.searchParams.get("uid");
    const client = {
      uid: uid && UID_RE.test(uid) ? uid : null,
      send(event, data) { try { socket.write(frame(0x1, Buffer.from(JSON.stringify({ event, data })))); } catch {} },
      close() { try { socket.end(frame(0x8, Buffer.alloc(0))); } catch {} },
    };
    sockets.add(client);
    if (client.uid) seen.set(client.uid, now());
    client.send("hello", { online: onlineCount() });
    pushOnline(true);

    let buf = Buffer.alloc(0);
    socket.on("data", (chunk) => {
      buf = Buffer.concat([buf, chunk]);
      if (buf.length > 64 * 1024) { socket.destroy(); return; }
      while (buf.length >= 2) {
        const opcode = buf[0] & 0x0f;
        const masked = (buf[1] & 0x80) !== 0;
        let len = buf[1] & 0x7f, off = 2;
        if (len === 126) { if (buf.length < 4) return; len = buf.readUInt16BE(2); off = 4; }
        else if (len === 127) { if (buf.length < 10) return; len = Number(buf.readBigUInt64BE(2)); off = 10; }
        if (len > 8192) { socket.destroy(); return; }
        const total = off + (masked ? 4 : 0) + len;
        if (buf.length < total) return;
        let payload = buf.subarray(off + (masked ? 4 : 0), total);
        if (masked) {
          const mask = buf.subarray(off, off + 4);
          payload = Buffer.from(payload.map((b, i) => b ^ mask[i % 4]));
        }
        buf = buf.subarray(total);
        if (opcode === 0x8) { client.close(); return; }
        if (opcode === 0x9) { try { socket.write(frame(0xA, payload)); } catch {} continue; }
        if (opcode === 0x1 && client.uid) seen.set(client.uid, now()); // any text = "still here"
      }
    });
    const gone = () => { if (sockets.delete(client)) pushOnline(false); };
    socket.on("close", gone);
    socket.on("end", gone);
    socket.on("error", gone);
  }

  function broadcast(event, data) { for (const c of sockets) c.send(event, data); }
  function pushOnline(force) {
    const count = onlineCount();
    if (force || count !== lastOnline) { lastOnline = count; broadcast("online", { count }); }
  }
  setInterval(() => { broadcast("ping", {}); pushOnline(false); }, 10_000).unref();

  /* ---------- HTTP helpers ---------- */
  function json(res, code, obj) {
    res.writeHead(code, { "Content-Type": "application/json", "Cache-Control": "no-store" });
    res.end(JSON.stringify(obj));
  }
  function readJson(req) {
    return new Promise((resolve, reject) => {
      let size = 0;
      const chunks = [];
      req.on("data", (c) => {
        size += c.length;
        if (size > MAX_BODY) { reject(new Error("too big")); req.destroy(); return; }
        chunks.push(c);
      });
      req.on("end", () => { try { resolve(JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}")); } catch { reject(new Error("bad json")); } });
      req.on("error", reject);
    });
  }
  function tooFast(uid) {
    const t = now(), last = lastPost.get(uid) || 0;
    if (t - last < MIN_GAP_MS) return true;
    lastPost.set(uid, t);
    if (lastPost.size > 5000) lastPost.clear();
    return false;
  }
  // A whole school can share one network address, so this allowance is generous.
  function networkFlood(ip) {
    const t = now();
    const b = buckets.get(ip) || { tokens: 40, t };
    b.tokens = Math.min(40, b.tokens + ((t - b.t) / 1000) * 4);
    b.t = t;
    buckets.set(ip, b);
    if (buckets.size > 5000) buckets.clear();
    if (b.tokens < 1) return true;
    b.tokens -= 1;
    return false;
  }
  function remove(id) {
    const i = messages.findIndex((m) => m.id === id);
    if (i < 0) return null;
    const [m] = messages.splice(i, 1);
    broadcast("delete", { id });
    return m;
  }

  /* ---------- routes ---------- */
  function poll(res, url) {
    const after = Number(url.searchParams.get("after")) || 0;
    const uid = url.searchParams.get("uid");
    if (uid && UID_RE.test(uid)) seen.set(uid, now());
    json(res, 200, {
      messages: messages.filter((m) => m.id > after).map(pub),
      ids: messages.map((m) => m.id),
      online: onlineCount(),
    });
  }

  async function send(req, res) {
    let body;
    try { body = await readJson(req); } catch { return json(res, 413, { error: "That picture is too big." }); }
    const uid = String(body.uid || "");
    if (!UID_RE.test(uid)) return json(res, 400, { error: "Reload the page and try again." });
    if (banned.has(uid)) return json(res, 403, { error: "You can't send messages here." });
    const name = cleanName(body.name);
    if (!name) return json(res, 400, { error: "Pick a name first." });
    const text = cleanText(body.text);
    let image = null;
    if (body.image != null && body.image !== "") {
      if (typeof body.image !== "string" || body.image.length > MAX_IMAGE || !IMG_RE.test(body.image)) {
        return json(res, 400, { error: "That picture is too big or not a supported type." });
      }
      image = { type: body.image.slice(5, body.image.indexOf(";")), data: Buffer.from(body.image.slice(body.image.indexOf(",") + 1), "base64") };
    }
    if (!text && !image) return json(res, 400, { error: "Type a message or add a picture." });
    if (tooFast(uid) || networkFlood(ipOf(req))) return json(res, 429, { error: "Slow down a little." });

    const m = { id: nextId++, t: now(), uid, name, color: colorFor(uid), text, image, imageGone: false };
    messages.push(m);
    while (messages.length > KEEP_MESSAGES) messages.shift();
    const withImages = messages.filter((x) => x.image);
    for (const old of withImages.slice(0, Math.max(0, withImages.length - KEEP_IMAGES))) { old.image = null; old.imageGone = true; }
    seen.set(uid, now());
    broadcast("message", pub(m));
    json(res, 200, { message: pub(m) });
  }

  async function admin(req, res) {
    let body;
    try { body = await readJson(req); } catch { return json(res, 400, { error: "Bad request." }); }
    if (!isAdmin(body.key)) return json(res, 403, { error: adminKey ? "Wrong moderator key." : "Moderation is off on this server." });
    const id = Number(body.id);
    switch (body.action) {
      case "check": return json(res, 200, { ok: true });
      case "delete": remove(id); return json(res, 200, { ok: true });
      case "clear": messages.length = 0; broadcast("clear", {}); return json(res, 200, { ok: true });
      case "ban": {
        const m = messages.find((x) => x.id === id);
        if (!m) return json(res, 404, { error: "Message not found." });
        banned.add(m.uid);
        messages.filter((x) => x.uid === m.uid).map((x) => x.id).forEach(remove);
        return json(res, 200, { ok: true });
      }
      default: return json(res, 400, { error: "Unknown action." });
    }
  }

  function picture(res, id) {
    const m = messages.find((x) => x.id === id);
    if (!m || !m.image) return json(res, 404, { error: "Picture not found." });
    res.writeHead(200, {
      "Content-Type": m.image.type,
      "Content-Length": m.image.data.length,
      "Cache-Control": "private, max-age=86400",
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": "default-src 'none'",
      "Cross-Origin-Resource-Policy": "same-origin",
    });
    res.end(m.image.data);
  }

  function handle(req, res) {
    if (!req.url.startsWith("/chat/")) return false;
    const url = new URL(req.url, "http://local");
    const route = req.method + " " + url.pathname;
    if (route === "GET /chat/poll") poll(res, url);
    else if (route === "POST /chat/send") send(req, res).catch(() => json(res, 500, { error: "Something went wrong." }));
    else if (route === "POST /chat/admin") admin(req, res).catch(() => json(res, 500, { error: "Something went wrong." }));
    else if (req.method === "GET" && /^\/chat\/img\/\d+$/.test(url.pathname)) picture(res, Number(url.pathname.slice(10)));
    else json(res, 404, { error: "Not found." });
    return true;
  }

  return { handle, upgrade };
}
WIAP_END_OF_FILE
cat > src/ai.js <<'WIAP_END_OF_FILE'
// Verity AI: relays chats to Claude, ChatGPT or Gemini using the server owner's API keys.
// Keys live in .ai-keys.json (never uploaded to GitHub) or in environment variables.
// The file is re-read automatically, so adding a key needs no restart.
import { readFileSync, existsSync, statSync } from "node:fs";

const PROVIDERS = {
  claude: { label: "Claude", env: "ANTHROPIC_API_KEY", model: "claude-sonnet-5-5" },
  chatgpt: { label: "ChatGPT", env: "OPENAI_API_KEY", model: "chat-latest" },
  gemini: { label: "Gemini", env: "GEMINI_API_KEY", model: "gemini-3.8-flash" },
};
const SYSTEM = "You are Verity AI, a friendly, helpful assistant built into the Will i am proxy dashboard. " +
  "Answer clearly and concisely. Use short paragraphs, and markdown code blocks for code.";
const MAX_MESSAGES = 30;
const MAX_CHARS = 24_000;
const PER_USER = { count: 20, windowMs: 10 * 60_000 };
const UID_RE = /^[a-z0-9]{8,40}$/;
const BASE = {
  claude: process.env.AI_BASE_CLAUDE || "https://api.anthropic.com",
  chatgpt: process.env.AI_BASE_CHATGPT || "https://api.openai.com",
  gemini: process.env.AI_BASE_GEMINI || "https://generativelanguage.googleapis.com",
};

export function createAI({ keyFile }) {
  let cache = { t: 0, mtime: 0, data: {} };
  const usage = new Map(); // uid or ip -> [timestamps]
  let day = new Date().toDateString(), dayCount = 0;

  function settings() {
    const t = Date.now();
    if (t - cache.t > 3000) {
      cache.t = t;
      try {
        const mtime = existsSync(keyFile) ? statSync(keyFile).mtimeMs : 0;
        if (mtime !== cache.mtime) { cache.mtime = mtime; cache.data = mtime ? JSON.parse(readFileSync(keyFile, "utf8")) : {}; }
      } catch { cache.data = {}; }
    }
    const d = cache.data || {};
    const out = { dailyLimit: Number(d.dailyLimit) > 0 ? Number(d.dailyLimit) : 300, providers: {} };
    for (const [id, p] of Object.entries(PROVIDERS)) {
      const entry = d[id] || {};
      out.providers[id] = { key: process.env[p.env] || String(entry.key || "").trim(), model: String(entry.model || p.model) };
    }
    return out;
  }

  function json(res, code, obj) {
    res.writeHead(code, { "Content-Type": "application/json", "Cache-Control": "no-store" });
    res.end(JSON.stringify(obj));
  }
  function readJson(req) {
    return new Promise((resolve, reject) => {
      const chunks = [];
      let size = 0;
      req.on("data", (c) => { size += c.length; if (size > 200_000) { reject(new Error("too big")); req.destroy(); } else chunks.push(c); });
      req.on("end", () => { try { resolve(JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}")); } catch { reject(new Error("bad")); } });
      req.on("error", reject);
    });
  }
  const ipOf = (req) => (String(req.headers["x-forwarded-for"] || "").split(",")[0].trim() || req.socket.remoteAddress || "?");

  function limited(key, max) {
    const t = Date.now();
    const list = (usage.get(key) || []).filter((x) => t - x < PER_USER.windowMs);
    if (list.length >= max) { usage.set(key, list); return true; }
    list.push(t);
    usage.set(key, list);
    if (usage.size > 5000) usage.clear();
    return false;
  }

  function buildRequest(id, cfg, messages) {
    if (id === "claude") {
      return {
        url: BASE.claude + "/v1/messages",
        headers: { "content-type": "application/json", "x-api-key": cfg.key, "anthropic-version": "2023-06-01" },
        body: { model: cfg.model, max_tokens: 2048, system: SYSTEM, stream: true, messages },
      };
    }
    if (id === "chatgpt") {
      return {
        url: BASE.chatgpt + "/v1/chat/completions",
        headers: { "content-type": "application/json", authorization: "Bearer " + cfg.key },
        body: { model: cfg.model, stream: true, messages: [{ role: "system", content: SYSTEM }, ...messages] },
      };
    }
    return {
      url: `${BASE.gemini}/v1beta/models/${encodeURIComponent(cfg.model)}:streamGenerateContent?alt=sse`,
      headers: { "content-type": "application/json", "x-goog-api-key": cfg.key },
      body: {
        systemInstruction: { parts: [{ text: SYSTEM }] },
        contents: messages.map((m) => ({ role: m.role === "assistant" ? "model" : "user", parts: [{ text: m.content }] })),
      },
    };
  }

  function pickText(id, evt) {
    if (id === "claude") return evt.type === "content_block_delta" && evt.delta && evt.delta.type === "text_delta" ? evt.delta.text : "";
    if (id === "chatgpt") return evt.choices && evt.choices[0] && evt.choices[0].delta && evt.choices[0].delta.content || "";
    const parts = evt.candidates && evt.candidates[0] && evt.candidates[0].content && evt.candidates[0].content.parts;
    return Array.isArray(parts) ? parts.map((p) => p.text || "").join("") : "";
  }
  function pickError(id, evt) {
    if (id === "claude" && evt.type === "error") return evt.error && evt.error.message;
    return evt.error && (evt.error.message || String(evt.error));
  }

  async function chatRoute(req, res) {
    let body;
    try { body = await readJson(req); } catch { return json(res, 400, { error: "That message is too long." }); }
    const id = String(body.provider || "");
    const s = settings();
    const cfg = s.providers[id];
    if (!cfg) return json(res, 400, { error: "Pick Claude, ChatGPT or Gemini." });
    if (!cfg.key) return json(res, 503, { error: `${PROVIDERS[id].label} isn't set up on this server yet. The owner needs to add an API key.` });
    const uid = String(body.uid || "");
    if (!UID_RE.test(uid)) return json(res, 400, { error: "Reload the page and try again." });

    const raw = Array.isArray(body.messages) ? body.messages.slice(-MAX_MESSAGES) : [];
    const messages = [];
    let chars = 0;
    for (const m of raw) {
      const role = m && m.role === "assistant" ? "assistant" : "user";
      const content = String((m && m.content) || "").slice(0, 8000);
      if (!content.trim()) continue;
      chars += content.length;
      // Providers need alternating turns; merge repeats.
      if (messages.length && messages[messages.length - 1].role === role) messages[messages.length - 1].content += "\n\n" + content;
      else messages.push({ role, content });
    }
    while (chars > MAX_CHARS && messages.length > 1) chars -= messages.shift().content.length;
    while (messages.length && messages[0].role !== "user") messages.shift();
    if (!messages.length || messages[messages.length - 1].role !== "user") return json(res, 400, { error: "Type a message first." });

    if (new Date().toDateString() !== day) { day = new Date().toDateString(); dayCount = 0; }
    if (dayCount >= s.dailyLimit) return json(res, 429, { error: "Verity AI has reached today's limit on this server. Try again tomorrow." });
    if (limited("u:" + uid, PER_USER.count) || limited("ip:" + ipOf(req), PER_USER.count * 6)) {
      return json(res, 429, { error: "You're sending messages too fast. Wait a few minutes and try again." });
    }
    dayCount++;

    const r = buildRequest(id, cfg, messages);
    const ctl = new AbortController();
    req.on("close", () => { if (!res.writableEnded) ctl.abort(); });
    let upstream;
    try {
      upstream = await fetch(r.url, { method: "POST", headers: r.headers, body: JSON.stringify(r.body), signal: ctl.signal });
    } catch {
      return json(res, 502, { error: `Couldn't reach ${PROVIDERS[id].label}. Check the server's internet connection.` });
    }
    if (!upstream.ok) {
      let msg = "";
      try { const t = await upstream.text(); const j = JSON.parse(t); msg = (j.error && (j.error.message || j.error)) || t; } catch {}
      const hint = upstream.status === 401 || upstream.status === 403 ? " The API key may be wrong." : upstream.status === 404 ? ` The model "${cfg.model}" may not exist; change it in .ai-keys.json.` : "";
      return json(res, 502, { error: `${PROVIDERS[id].label} said: ${String(msg).slice(0, 300) || upstream.status}.${hint}` });
    }

    res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store", "X-Accel-Buffering": "no" });
    const reader = upstream.body.getReader();
    const dec = new TextDecoder();
    let buf = "";
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        buf += dec.decode(value, { stream: true });
        let nl;
        while ((nl = buf.indexOf("\n")) >= 0) {
          const line = buf.slice(0, nl).trim();
          buf = buf.slice(nl + 1);
          if (!line.startsWith("data:")) continue;
          const data = line.slice(5).trim();
          if (!data || data === "[DONE]") continue;
          let evt;
          try { evt = JSON.parse(data); } catch { continue; }
          const err = pickError(id, evt);
          if (err) { res.write("\n\n[Error: " + String(err).slice(0, 200) + "]"); continue; }
          const text = pickText(id, evt);
          if (text) res.write(text);
        }
      }
    } catch {}
    res.end();
  }

  function handle(req, res) {
    if (!req.url.startsWith("/ai/")) return false;
    const path = req.url.split("?")[0];
    if (req.method === "GET" && path === "/ai/status") {
      const s = settings();
      const providers = {};
      for (const [id, p] of Object.entries(PROVIDERS)) providers[id] = { label: p.label, ready: !!s.providers[id].key, model: s.providers[id].model };
      json(res, 200, { providers });
    } else if (req.method === "POST" && path === "/ai/chat") {
      chatRoute(req, res).catch(() => { if (!res.headersSent) json(res, 500, { error: "Something went wrong." }); else res.end(); });
    } else json(res, 404, { error: "Not found." });
    return true;
  }

  return { handle };
}
WIAP_END_OF_FILE
cat > public/index.html <<'WIAP_END_OF_FILE'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Will i am proxy</title>
  <meta name="description" content="A fast web proxy with games, AI and chat, running in your browser.">
  <meta name="theme-color" content="#ffffff">
  <link id="favicon" rel="icon" href="/logo.png">
  <link rel="apple-touch-icon" href="/logo.png">
  <script>
    try {
      var s = function (k) { return JSON.parse(localStorage.getItem("wiap:" + k)); };
      if (s("mode") === "dark") document.documentElement.dataset.theme = "dark";
      if (/^#[0-9a-f]{6}$/i.test(s("accent"))) document.documentElement.style.setProperty("--accent", s("accent"));
      if (s("sideHidden") === true) document.documentElement.classList.add("side-hidden");
    } catch (e) {}
  </script>
  <link rel="stylesheet" href="/style.css">
  <script src="/app.js" defer></script>
  <script src="/chat.js" defer></script>
  <script src="/ai.js" defer></script>
  <script src="/games.js" defer></script>
</head>
<body data-view="home">
  <svg width="0" height="0" style="position:absolute" aria-hidden="true">
    <symbol id="i-home" viewBox="0 0 24 24"><path d="M3 11.5 12 4l9 7.5M5.5 9.5V20h5v-6h3v6h5V9.5"/></symbol>
    <symbol id="i-globe" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 2.6 3.6 5.4 3.6 8.5s-1.1 5.9-3.6 8.5c-2.5-2.6-3.6-5.4-3.6-8.5S9.5 6.1 12 3.5z"/></symbol>
    <symbol id="i-pad" viewBox="0 0 24 24"><path d="M7 8h10a4 4 0 0 1 4 4v1.5a3.5 3.5 0 0 1-6.3 2.1L14 14.5h-4l-.7 1.1A3.5 3.5 0 0 1 3 13.5V12a4 4 0 0 1 4-4z"/><path d="M8 10.5v3M6.5 12h3M15.5 11.2h.01M17.5 13h.01"/></symbol>
    <symbol id="i-spark" viewBox="0 0 24 24"><path d="M12 3c.6 4.2 2.8 6.4 7 7-4.2.6-6.4 2.8-7 7-.6-4.2-2.8-6.4-7-7 4.2-.6 6.4-2.8 7-7zM18.5 15.5c.3 1.6 1 2.3 2.5 2.5-1.5.2-2.2.9-2.5 2.5-.3-1.6-1-2.3-2.5-2.5 1.5-.2 2.2-.9 2.5-2.5z"/></symbol>
    <symbol id="i-chat" viewBox="0 0 24 24"><path d="M4 5h16v11H9l-5 4z"/></symbol>
    <symbol id="i-gear" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3.2"/><path d="M12 2.8v2.6M12 18.6v2.6M21.2 12h-2.6M5.4 12H2.8M18.5 5.5l-1.8 1.8M7.3 16.7l-1.8 1.8M18.5 18.5l-1.8-1.8M7.3 7.3 5.5 5.5"/></symbol>
    <symbol id="i-back" viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></symbol>
    <symbol id="i-fwd" viewBox="0 0 24 24"><path d="M9 5l7 7-7 7"/></symbol>
    <symbol id="i-reload" viewBox="0 0 24 24"><path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4v4.5H15"/></symbol>
    <symbol id="i-star" viewBox="0 0 24 24"><path d="m12 3.5 2.6 5.4 5.9.8-4.3 4.1 1 5.8-5.2-2.8-5.2 2.8 1-5.8-4.3-4.1 5.9-.8z"/></symbol>
    <symbol id="i-full" viewBox="0 0 24 24"><path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/></symbol>
    <symbol id="i-image" viewBox="0 0 24 24"><rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><circle cx="9" cy="10" r="1.8"/><path d="m4 18 5.5-5.5 4 4 2.5-2.5 4.5 4.5"/></symbol>
    <symbol id="i-cam" viewBox="0 0 24 24"><path d="M3.5 8.5h3.5l1.8-2.5h6.4l1.8 2.5h3.5v11h-17z"/><circle cx="12" cy="13.5" r="3.5"/></symbol>
    <symbol id="i-shot" viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/></symbol>
    <symbol id="i-send" viewBox="0 0 24 24"><path d="M4 12 20 4l-5 16-3.5-6.5z"/></symbol>
    <symbol id="i-close" viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></symbol>
    <symbol id="i-plus" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></symbol>
    <symbol id="i-search" viewBox="0 0 24 24"><circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/></symbol>
    <symbol id="i-side" viewBox="0 0 24 24"><rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M9.5 4.5v15"/></symbol>
    <symbol id="i-stop" viewBox="0 0 24 24"><rect x="7" y="7" width="10" height="10" rx="2"/></symbol>
    <symbol id="i-blank" viewBox="0 0 24 24"><rect x="4" y="3.5" width="16" height="17" rx="2.5"/><path d="M8 8h8M8 12h5"/></symbol>
    <symbol id="i-copy" viewBox="0 0 24 24"><rect x="8.5" y="8.5" width="11" height="11" rx="2"/><path d="M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5"/></symbol>
    <symbol id="i-trash" viewBox="0 0 24 24"><path d="M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13"/></symbol>
      </svg>


  <!-- ============ sidebar ============ -->
  <nav class="side" aria-label="Main">
    <div class="side-top">
      <button type="button" class="brand" data-go="home" title="Home">
        <span class="logo-badge"><img src="/logo.png" alt="" width="34" height="34" onerror="this.style.visibility='hidden'"></span>
        <span class="brand-name" id="brand">Will i am proxy</span>
      </button>
      <button type="button" class="ghost side-toggle" id="sideToggle" title="Hide sidebar (Alt+S)" aria-label="Hide sidebar"><svg class="ic"><use href="#i-side"/></svg></button>
    </div>
    <div class="side-nav">
      <button type="button" class="nav-item" data-go="home"><svg class="ic"><use href="#i-home"/></svg><span>Home</span></button>
      <button type="button" class="nav-item" data-go="browser"><svg class="ic"><use href="#i-globe"/></svg><span>Browser</span><em class="count" id="tabCount" hidden>0</em></button>
      <button type="button" class="nav-item" data-go="games"><svg class="ic"><use href="#i-pad"/></svg><span>Games</span></button>
      <button type="button" class="nav-item ai-item" data-go="ai"><svg class="ic"><use href="#i-spark"/></svg><span>Verity AI</span></button>
      <button type="button" class="nav-item" id="railChat"><svg class="ic"><use href="#i-chat"/></svg><span>Chat</span><em class="count hot" id="chatBadge" hidden>0</em></button>
      <button type="button" class="nav-item" data-go="settings"><svg class="ic"><use href="#i-gear"/></svg><span>Settings</span></button>
    </div>
    <button type="button" class="status-card" id="statusCard" data-go="settings" title="Connection settings">
      <i class="dot" id="connDot"></i>
      <span class="status-text"><b id="engineName">Scramjet</b><small id="connName">libcurl</small></span>
    </button>
  </nav>

  <button type="button" class="side-show" id="sideShow" title="Show sidebar (Alt+S)" aria-label="Show sidebar"><svg class="ic"><use href="#i-side"/></svg></button>

  <!-- ============ main ============ -->
  <div class="main">

    <!-- HOME -->
    <section class="view view-home" id="view-home" aria-label="Home">
      <header class="home-bar">
        <div class="hello"><b id="greet">Hello</b><span id="clock">--:--</span></div>
        <div class="home-chips">
          <button type="button" class="chip-btn" id="homeOnline"><i class="live"></i><span>Chat</span></button>
          <div class="pill" id="pill" data-state="wait" title="Connection"><i></i><span id="pillText">Starting up…</span></div>
        </div>
      </header>

      <div class="hero">
        <button type="button" class="orb" id="heroLogo" aria-label="Show the secret picture">
          <span class="logo-badge big"><img src="/logo.png" alt="" width="150" height="150" onerror="this.style.visibility='hidden'"></span>
        </button>
        <h1 class="wordmark" id="title">Will i am proxy</h1>
        <div class="stripes" aria-hidden="true"><i></i><i></i><i></i><i></i></div>
        <p class="tagline">Browse anything. Play games. Ask Verity. Talk to everyone.</p>

        <form id="homeForm" class="omni big" autocomplete="off">
          <svg class="ic omni-ic"><use href="#i-search"/></svg>
          <input id="homeAddress" type="text" inputmode="url" spellcheck="false" list="hist"
                 placeholder="Search or enter a web address" aria-label="Search or enter a web address" autofocus>
          <select class="engine" id="engineSelect" aria-label="Search engine">
            <option value="google">Google</option>
            <option value="bing">Bing</option>
            <option value="duckduckgo">DuckDuckGo</option>
            <option value="brave">Brave</option>
          </select>
          <button type="submit" class="go">Go</button>
        </form>

        <div class="quick" id="quick"></div>
        <button type="button" id="editQuick" class="linkbtn">Edit shortcuts</button>
      </div>

      <div class="widgets">
        <article class="card w-ai" data-go="ai">
          <header><svg class="ic"><use href="#i-spark"/></svg><h2>Verity AI</h2><span class="tag-sm" id="aiWidgetModel">Claude</span></header>
          <form class="mini-ask" id="miniAsk" autocomplete="off">
            <input id="miniAskInput" type="text" placeholder="Ask Verity anything…" aria-label="Ask Verity AI">
            <button type="submit" aria-label="Ask"><svg class="ic"><use href="#i-send"/></svg></button>
          </form>
        </article>
        <article class="card w-games">
          <header><svg class="ic"><use href="#i-pad"/></svg><h2>Games</h2><button type="button" class="linkbtn inline" data-go="games">See all</button></header>
          <div class="mini-games" id="miniGames"></div>
        </article>
        <article class="card w-chat">
          <header><svg class="ic"><use href="#i-chat"/></svg><h2>Live chat</h2><span class="tag-sm" id="chatWidgetOnline">…</span></header>
          <div class="mini-chat" id="miniChat"><p class="faint">No messages yet.</p></div>
          <button type="button" class="btn small" id="openChatWidget">Open chat</button>
        </article>
      </div>

      <div class="recent" id="recentBox" hidden>
        <h2>Jump back in</h2>
        <div class="recent-list" id="recent"></div>
      </div>
      <p class="keys"><kbd>/</kbd> search <span class="sep"></span><kbd>Alt</kbd><kbd>S</kbd> sidebar <span class="sep"></span><kbd>Alt</kbd><kbd>T</kbd> new tab <span class="sep"></span><kbd>Alt</kbd><kbd>W</kbd> close tab <span class="sep"></span><kbd>Alt</kbd><kbd>C</kbd> chat <span class="sep"></span><kbd>Alt</kbd><kbd>A</kbd> Verity AI</p>
    </section>

    <!-- BROWSER -->
    <section class="view view-browser" id="view-browser" aria-label="Browser">
      <div class="tabs" id="tabs" role="tablist" aria-label="Tabs">
        <button type="button" class="newtab" id="newTab" title="New tab (Alt+T)" aria-label="New tab"><svg class="ic"><use href="#i-plus"/></svg></button>
      </div>
      <div class="bar">
        <button type="button" class="ghost" id="back" title="Back" aria-label="Back"><svg class="ic"><use href="#i-back"/></svg></button>
        <button type="button" class="ghost" id="forward" title="Forward" aria-label="Forward"><svg class="ic"><use href="#i-fwd"/></svg></button>
        <button type="button" class="ghost" id="reload" title="Reload" aria-label="Reload"><svg class="ic"><use href="#i-reload"/></svg></button>
        <form id="form" class="omni" autocomplete="off">
          <input id="address" type="text" inputmode="url" spellcheck="false" list="hist" placeholder="Search or enter a web address" aria-label="Address">
          <button type="submit" class="go">Go</button>
        </form>
        <button type="button" class="ghost" id="star" title="Add to shortcuts" aria-label="Add to shortcuts"><svg class="ic"><use href="#i-star"/></svg></button>
        <button type="button" class="ghost" id="fullscreen" title="Fullscreen" aria-label="Fullscreen"><svg class="ic"><use href="#i-full"/></svg></button>
      </div>
      <div class="loadbar" id="loadbar" hidden></div>
      <div class="frames" id="frames">
        <div class="empty-browser" id="emptyBrowser">
          <svg class="ic big"><use href="#i-globe"/></svg>
          <p>No pages open. Search above, or pick something from Home or Games.</p>
        </div>
        <div id="status" class="status" role="status" hidden></div>
      </div>
    </section>

    <!-- GAMES -->
    <section class="view view-games" id="view-games" aria-label="Games">
      <header class="page-head">
        <div><h1>Games</h1><p>Every game opens through the proxy, right here.</p></div>
        <label class="search-field"><svg class="ic"><use href="#i-search"/></svg><input id="gameSearch" type="search" placeholder="Search games" aria-label="Search games"></label>
      </header>
      <div class="chips cats" id="gameCats"></div>
      <div class="game-grid" id="gameGrid"></div>
      <p class="fine">Games are made and hosted by their own creators. Want one that isn't here? Use "Add a game" with its web address.</p>
    </section>

    <!-- VERITY AI -->
    <section class="view view-ai" id="view-ai" aria-label="Verity AI">
      <canvas id="rain" aria-hidden="true"></canvas>
      <div class="ai-shell">
        <header class="ai-head">
          <div class="ai-title"><svg class="ic"><use href="#i-spark"/></svg><h1>Verity AI</h1></div>
          <div class="ai-models" id="aiModels" role="radiogroup" aria-label="AI model">
            <button type="button" role="radio" data-v="claude">Claude<i></i></button>
            <button type="button" role="radio" data-v="chatgpt">ChatGPT<i></i></button>
            <button type="button" role="radio" data-v="gemini">Gemini<i></i></button>
          </div>
          <button type="button" class="ai-new" id="aiNew"><svg class="ic"><use href="#i-plus"/></svg>New chat</button>
        </header>
        <div class="ai-log" id="aiLog">
          <div class="ai-empty" id="aiEmpty">
            <h2>What can I help with?</h2>
            <p id="aiEmptyHint">Pick a model above, then ask anything.</p>
            <div class="ai-suggest" id="aiSuggest">
              <button type="button">Explain black holes like I'm 12</button>
              <button type="button">Make me a 5-question quiz on the French Revolution</button>
              <button type="button">Help me write a polite email to my teacher</button>
              <button type="button">Give me a fun fact about octopuses</button>
            </div>
          </div>
        </div>
        <form class="ai-compose" id="aiForm" autocomplete="off">
          <textarea id="aiInput" rows="1" maxlength="8000" placeholder="Message Verity…" aria-label="Message Verity"></textarea>
          <button type="submit" class="ai-send" id="aiSend" aria-label="Send"><svg class="ic"><use href="#i-send"/></svg></button>
        </form>
        <p class="ai-fine">Verity can make mistakes. Check important facts.</p>
      </div>
    </section>

    <!-- SETTINGS -->
    <section class="view view-settings" id="view-settings" aria-label="Settings">
      <header class="page-head"><div><h1>Settings</h1><p>Everything here is saved in this browser only.</p></div></header>
      <div class="set-grid">
        <article class="card set">
          <h2>Proxy engine</h2>
          <p class="hint">Scramjet handles YouTube, games and modern sites best. Ultraviolet is the backup.</p>
          <div class="seg" id="engineSeg" role="radiogroup" aria-label="Proxy engine">
            <button type="button" role="radio" data-v="scramjet">Scramjet</button>
            <button type="button" role="radio" data-v="uv">Ultraviolet</button>
          </div>
          <h3>Connection</h3>
          <div class="seg" id="transportSeg" role="radiogroup" aria-label="Connection type">
            <button type="button" role="radio" data-v="libcurl">libcurl</button>
            <button type="button" role="radio" data-v="epoxy">Epoxy</button>
          </div>
          <div class="row between"><span class="hint flat" id="connText">Starting up…</span><button type="button" id="reconnect" class="chipbtn">Reconnect</button></div>
        </article>

        <article class="card set">
          <h2>Appearance</h2>
          <div class="seg" id="modeSeg" role="radiogroup" aria-label="Theme">
            <button type="button" role="radio" data-v="light">Light</button>
            <button type="button" role="radio" data-v="dark">Dark</button>
          </div>
          <div class="swatches" id="swatches"></div>
          <label class="custom">Custom colour <input type="color" id="accent"></label>
          <h3>Search engine</h3>
          <div class="seg four" id="searchSeg" role="radiogroup" aria-label="Search engine">
            <button type="button" role="radio" data-v="google">Google</button>
            <button type="button" role="radio" data-v="bing">Bing</button>
            <button type="button" role="radio" data-v="duckduckgo">DuckDuckGo</button>
            <button type="button" role="radio" data-v="brave">Brave</button>
          </div>
        </article>



        <article class="card set">
          <h2>Chat</h2>
          <div class="row between"><span class="hint flat">Your name</span><button type="button" class="chipbtn" id="chatNameBtn2">Change name</button></div>
          <div class="seg small" id="blurSeg" role="radiogroup" aria-label="Pictures">
            <button type="button" role="radio" data-v="on">Blur pictures</button>
            <button type="button" role="radio" data-v="off">Show pictures</button>
          </div>
          <div class="row panic-row">
            <label class="lbl grow">Moderator key <input id="modKey" class="field" type="password" autocomplete="off"></label>
            <button type="button" class="chipbtn" id="modLogin">Log in</button>
          </div>
        </article>

        <article class="card set">
          <h2>Blank tab mode</h2>
          <p class="hint">Opens the proxy inside a new about:blank tab, so the address bar shows about:blank instead of this site's address. Allow pop-ups if nothing happens.</p>
          <button type="button" id="cloak" class="btn small"><svg class="ic"><use href="#i-blank"/></svg>Open in a blank tab</button>
        </article>

        <article class="card set">
          <h2>Your data</h2>
          <p class="hint">Back up your settings, shortcuts and games, or move them to another device.</p>
          <div class="row">
            <button type="button" id="exportData" class="chipbtn">Export</button>
            <button type="button" id="importData" class="chipbtn">Import</button>
            <input type="file" id="importFile" accept="application/json" hidden>
          </div>
          <div class="row">
            <button type="button" id="clearHist" class="chipbtn">Clear history</button>
            <button type="button" id="clearAI" class="chipbtn">Clear Verity chats</button>
            <button type="button" id="resetAll" class="chipbtn danger">Reset everything</button>
          </div>
        </article>
      </div>
    </section>
  </div>

  <!-- ============ chat drawer ============ -->
  <aside class="chat" id="chat" aria-label="Public chat" hidden>
    <header class="chat-head">
      <div>
        <h2>Public chat</h2>
        <p class="chat-sub"><i class="live" id="chatLive"></i><span id="chatOnline">Connecting…</span></p>
      </div>
      <button type="button" class="chipbtn danger" id="chatClear" hidden>Clear chat</button>
      <button type="button" class="ghost" id="chatClose" aria-label="Close chat"><svg class="ic"><use href="#i-close"/></svg></button>
    </header>
    <div class="chat-log" id="chatLog" aria-live="polite">
      <p class="chat-empty" id="chatEmpty">No messages yet. Say hi!</p>
    </div>
    <div class="chat-preview" id="chatPreview" hidden>
      <img id="chatPreviewImg" alt="Picture to send">
      <button type="button" class="x" id="chatPreviewX" aria-label="Remove picture"><svg class="ic"><use href="#i-close"/></svg></button>
    </div>
    <div class="chat-as">Chatting as <button type="button" class="linkbtn inline" id="chatNameBtn">…</button></div>
    <form class="chat-form" id="chatForm" autocomplete="off">
      <div class="chat-tools">
        <button type="button" class="ghost" id="chatImg" title="Send a picture" aria-label="Send a picture"><svg class="ic"><use href="#i-image"/></svg></button>
        <button type="button" class="ghost" id="chatShot" title="Send a screenshot" aria-label="Send a screenshot"><svg class="ic"><use href="#i-shot"/></svg></button>
        <button type="button" class="ghost" id="chatCam" title="Take a photo" aria-label="Take a photo"><svg class="ic"><use href="#i-cam"/></svg></button>
      </div>
      <input id="chatText" type="text" maxlength="500" placeholder="Message everyone" aria-label="Message">
      <button type="submit" class="send" id="chatSend" aria-label="Send"><svg class="ic"><use href="#i-send"/></svg></button>
    </form>
    <input type="file" id="chatFile" accept="image/*" hidden>
  </aside>

  <datalist id="hist"></datalist>
  <div id="toast" class="toast" role="status" hidden></div>

  <div class="viewer" id="secret" hidden>
    <img src="/secret.jpg" alt="Secret picture" onerror="this.style.display='none'">
    <button type="button" class="btn" id="secretBack">&larr; Back to menu</button>
  </div>
  <div class="viewer" id="viewer" hidden>
    <img id="viewerImg" alt="Picture from chat">
    <button type="button" class="btn" id="viewerBack">&larr; Back</button>
  </div>

  <dialog id="camDlg">
    <div class="sheet">
      <div class="sheet-head"><h2>Take a photo</h2><button type="button" class="ghost" data-close aria-label="Close"><svg class="ic"><use href="#i-close"/></svg></button></div>
      <video id="camVideo" playsinline muted></video>
      <div class="actions"><button type="button" class="chipbtn" id="camFlip">Switch camera</button><button type="button" class="btn" id="camSnap">Take photo</button></div>
    </div>
  </dialog>
  <dialog id="addDlg">
    <form class="sheet" id="addForm">
      <div class="sheet-head"><h2 id="addTitle">Add shortcut</h2><button type="button" class="ghost" data-close aria-label="Close"><svg class="ic"><use href="#i-close"/></svg></button></div>
      <label class="lbl">Name <input id="addName" class="field" type="text" maxlength="30" required></label>
      <label class="lbl">Address <input id="addUrl" class="field" type="text" spellcheck="false" placeholder="example.com" required></label>
      <div class="actions"><button type="submit" class="btn" id="addSubmit">Add</button></div>
    </form>
  </dialog>
  <dialog id="nameDlg">
    <form class="sheet" id="nameForm">
      <div class="sheet-head"><h2>Your chat name</h2><button type="button" class="ghost" data-close aria-label="Close"><svg class="ic"><use href="#i-close"/></svg></button></div>
      <label class="lbl">Name <input id="nameInput" class="field" type="text" maxlength="24" required></label>
      <div class="actions"><button type="submit" class="btn">Save name</button></div>
    </form>
  </dialog>
</body>
</html>
WIAP_END_OF_FILE
cat > public/style.css <<'WIAP_END_OF_FILE'
/* =========================================================
   Will i am proxy: simple, flat design built on the logo.
   Navy palm, orange sunset, white sky.
   ========================================================= */
:root {
  --bg: #f6f7fa;
  --surface: #ffffff;
  --raised: #eef1f6;
  --field: #f3f5f9;
  --line: #e2e6ee;
  --line2: #cdd4e0;
  --ink: #0a1a33;
  --muted: #55617a;
  --faint: #8b94a7;
  --navy: #0a1a33;
  --accent: #ff8a1f;
  --accent-ink: #0a1a33;
  --soft: color-mix(in srgb, var(--accent) 14%, transparent);
  --err: #c0362c;
  --ok: #16a34a;
  --warn: #d97706;
  --shadow: 0 10px 30px rgba(10, 26, 51, .10);
  --side: 268px;
  --chat: 380px;
  --r: 14px;
  color-scheme: light;
}
:root[data-theme="dark"] {
  --bg: #0a1426;
  --surface: #0f1c34;
  --raised: #16253f;
  --field: #0c172c;
  --line: #1f2d49;
  --line2: #2c3d5f;
  --ink: #f3f5fa;
  --muted: #9ba7c0;
  --faint: #67748f;
  --err: #ff8a80;
  --ok: #34d399;
  --shadow: 0 10px 30px rgba(0, 0, 0, .35);
  color-scheme: dark;
}
:root.side-hidden { --side: 0px; }
.side { grid-column: 1; grid-row: 1; }
.main { grid-column: 2; grid-row: 1; }
.chat { grid-column: 3; grid-row: 1; }

html { font-size: 17px; }
* { box-sizing: border-box; }
html, body { height: 100%; margin: 0; }
body {
  display: grid; grid-template-columns: var(--side) minmax(0, 1fr) auto; overflow: hidden;
  background: var(--bg); color: var(--ink);
  font: 1rem/1.55 Inter, "Google Sans Text", "Segoe UI", Roboto, system-ui, sans-serif;
  -webkit-font-smoothing: antialiased;
}
[hidden] { display: none !important; }
button, select { font: inherit; color: inherit; cursor: pointer; }
:focus-visible { outline: 3px solid color-mix(in srgb, var(--accent) 70%, transparent); outline-offset: 2px; }
.ic { width: 1.3rem; height: 1.3rem; flex: none; fill: none; stroke: currentColor; stroke-width: 1.9; stroke-linecap: round; stroke-linejoin: round; }
.ic.big { width: 3rem; height: 3rem; stroke-width: 1.4; }
.faint { color: var(--faint); }
h1, h2, h3 { font-family: Inter, "Google Sans", "Segoe UI", Roboto, system-ui, sans-serif; }

/* logo always sits on white, so the navy palm shows in dark mode too */
.logo-badge { display: inline-grid; place-items: center; flex: none; border-radius: 12px; background: transparent; }
:root[data-theme="dark"] .logo-badge { background: #fff; }
.logo-badge img { display: block; }
.logo-badge.big { padding: 10px; border-radius: 34px; box-shadow: 0 0 0 1px var(--line); }
:root:not([data-theme="dark"]) .logo-badge.big { box-shadow: none; }

/* ================= sidebar ================= */
.side { position: relative; z-index: 5; display: flex; flex-direction: column; min-height: 0; padding: 1rem .85rem; background: var(--surface); border-right: 1px solid var(--line); }
:root.side-hidden .side { display: none; }
.side-top { display: flex; align-items: center; gap: .35rem; margin-bottom: 1.2rem; }
.brand { display: flex; align-items: center; gap: .7rem; flex: 1; min-width: 0; padding: .35rem; border: 0; border-radius: 12px; background: none; text-align: left; }
.brand:hover { background: var(--raised); }
.brand-name { overflow: hidden; font-size: 1.05rem; font-weight: 800; letter-spacing: -.02em; white-space: nowrap; text-overflow: ellipsis; }
.side-nav { display: flex; flex-direction: column; gap: .25rem; }
.nav-item {
  position: relative; display: flex; align-items: center; gap: .85rem; width: 100%; padding: .78rem .95rem; border: 0; border-radius: 12px;
  background: transparent; color: var(--muted); font-size: 1rem; font-weight: 580; text-align: left;
}
.nav-item:hover { background: var(--raised); color: var(--ink); }
.nav-item .ic { width: 1.4rem; height: 1.4rem; }
.nav-item[aria-current="true"] { background: var(--soft); color: var(--ink); font-weight: 680; }
.nav-item[aria-current="true"] .ic { color: var(--accent); }
.nav-item span { flex: 1; white-space: nowrap; }
.ai-item[aria-current="true"] .ic, .ai-item:hover .ic { color: #eab308; }
.count { min-width: 1.5rem; padding: 0 .45rem; border-radius: 999px; background: var(--raised); color: var(--ink); font-size: .75rem; font-style: normal; font-weight: 700; line-height: 1.45rem; text-align: center; }
.count.hot { background: #e11d48; color: #fff; }
.status-card { display: flex; align-items: center; gap: .75rem; margin-top: auto; padding: .8rem .9rem; border: 1px solid var(--line); border-radius: var(--r); background: var(--bg); text-align: left; }
.status-card:hover { border-color: var(--line2); }
.status-text { display: flex; flex-direction: column; min-width: 0; line-height: 1.3; }
.status-text b { font-size: .9rem; }
.status-text small { color: var(--muted); font-size: .78rem; }
.dot { width: .62rem; height: .62rem; flex: none; border-radius: 50%; background: var(--warn); }
.dot.ok { background: var(--ok); }
.dot.bad { background: var(--err); }
.side-show {
  position: fixed; top: .85rem; left: .85rem; z-index: 20; display: none; place-items: center; width: 2.75rem; height: 2.75rem; padding: 0;
  border: 1px solid var(--line); border-radius: 12px; background: var(--surface); color: var(--ink); box-shadow: var(--shadow);
}
.side-show:hover { border-color: var(--accent); color: var(--accent); }
:root.side-hidden .side-show { display: grid; }
:root.side-hidden .home-bar, :root.side-hidden .page-head, :root.side-hidden .ai-head { padding-left: 3.6rem; }
:root.side-hidden .tabs { padding-left: 4.1rem; }
:root.side-hidden .view-browser .bar { padding-left: 1rem; }

/* ================= main + views ================= */
.main { position: relative; z-index: 1; display: flex; min-width: 0; min-height: 0; }
.view { display: none; flex: 1; flex-direction: column; min-width: 0; min-height: 0; }
body[data-view="home"] .view-home, body[data-view="browser"] .view-browser, body[data-view="games"] .view-games,
body[data-view="ai"] .view-ai, body[data-view="settings"] .view-settings { display: flex; }
.view-home, .view-games, .view-settings { overflow-y: auto; padding: 1.4rem 2.2rem 2.4rem; }
@media (prefers-reduced-motion: no-preference) { .view:not(.view-browser) { animation: fade .25s ease both; } }
@keyframes fade { from { opacity: 0; } }
@keyframes spin { to { transform: rotate(360deg); } }

/* ================= shared controls ================= */
.ghost { display: grid; place-items: center; flex: none; width: 2.5rem; height: 2.5rem; padding: 0; border: 0; border-radius: 10px; background: transparent; color: var(--muted); }
.ghost:hover { background: var(--raised); color: var(--ink); }
.btn { display: inline-flex; align-items: center; justify-content: center; gap: .5rem; padding: .7rem 1.4rem; border: 0; border-radius: 12px; background: var(--accent); color: var(--accent-ink); font-weight: 700; text-decoration: none; }
.btn:hover { filter: brightness(1.06); }
.btn:active { transform: translateY(1px); }
.btn.small { padding: .55rem 1.1rem; font-size: .92rem; }
.chipbtn, .chips button { padding: .42rem 1rem; border: 1px solid var(--line2); border-radius: 10px; background: var(--surface); font-size: .9rem; white-space: nowrap; }
.chipbtn:hover, .chips button:hover { border-color: var(--accent); }
.chipbtn.danger { color: var(--err); }
.chips { display: flex; flex-wrap: wrap; gap: .45rem; margin-top: .65rem; }
.chips button[aria-pressed="true"] { background: var(--navy); border-color: var(--navy); color: #fff; }
:root[data-theme="dark"] .chips button[aria-pressed="true"] { background: var(--accent); border-color: var(--accent); color: var(--accent-ink); }
.linkbtn { margin-top: .6rem; padding: .2rem .5rem; border: 0; background: none; color: var(--muted); font-size: .9rem; text-decoration: underline; text-decoration-color: var(--line2); text-underline-offset: 3px; }
.linkbtn:hover { color: var(--ink); }
.linkbtn.inline { margin: 0; padding: 0; font-size: inherit; font-weight: 650; color: var(--ink); }
.card { border: 1px solid var(--line); border-radius: var(--r); background: var(--surface); }
.field { width: 100%; padding: .65rem .9rem; border: 1px solid var(--line2); border-radius: 10px; background: var(--surface); color: inherit; font: inherit; }
.field:focus { border-color: var(--accent); outline: none; }
.seg { display: flex; gap: 4px; padding: 4px; border-radius: 12px; background: var(--raised); }
.seg button { flex: 1; padding: .5rem .6rem; border: 0; border-radius: 9px; background: transparent; color: var(--muted); font-weight: 620; }
.seg button:hover { color: var(--ink); }
.seg button[aria-checked="true"] { background: var(--surface); color: var(--ink); box-shadow: 0 1px 3px rgba(10, 26, 51, .15); }
:root[data-theme="dark"] .seg button[aria-checked="true"] { background: var(--accent); color: var(--accent-ink); }
.seg button:disabled { opacity: .4; cursor: not-allowed; }
.seg.four { flex-wrap: wrap; }
.seg.four button { flex: 1 1 calc(50% - 4px); }
.seg.small { margin-top: .8rem; }
.seg.small button { padding: .42rem .3rem; font-size: .88rem; }
kbd { padding: .05rem .4rem; border: 1px solid var(--line2); border-bottom-width: 2px; border-radius: 6px; background: var(--surface); color: var(--muted); font: inherit; font-size: .88em; }
.tag-sm { padding: .12rem .6rem; border-radius: 999px; background: var(--raised); color: var(--muted); font-size: .76rem; font-weight: 650; }
.live { display: inline-block; width: .5rem; height: .5rem; border-radius: 50%; background: var(--warn); }
.live.ok { background: var(--ok); }

/* ================= home ================= */
.home-bar { display: flex; align-items: center; justify-content: space-between; gap: 1rem; min-height: 2.75rem; }
.hello { display: flex; align-items: baseline; gap: .75rem; }
.hello b { font-size: 1.1rem; }
.hello span { color: var(--muted); font-variant-numeric: tabular-nums; }
.home-chips { display: flex; align-items: center; gap: .5rem; min-width: 0; }
.chip-btn, .pill { display: inline-flex; align-items: center; gap: .5rem; padding: .4rem .9rem; border: 1px solid var(--line); border-radius: 999px; background: var(--surface); color: var(--muted); font-size: .86rem; white-space: nowrap; }
.chip-btn:hover { border-color: var(--line2); color: var(--ink); }
.pill { max-width: 24rem; }
.pill span { overflow: hidden; text-overflow: ellipsis; }
.pill i { flex: none; width: .52rem; height: .52rem; border-radius: 50%; background: var(--warn); }
.pill[data-state="ok"] i { background: var(--ok); }
.pill[data-state="bad"] i { background: var(--err); }

.hero { display: flex; flex-direction: column; align-items: center; width: 100%; max-width: 50rem; margin: 2rem auto 0; text-align: center; }
.orb { display: block; padding: 0; border: 0; border-radius: 34px; background: none; transition: transform .2s; }
.orb:hover { transform: rotate(-3deg) scale(1.03); }
.wordmark { margin: 1rem 0 0; font-size: clamp(2.8rem, 6.5vw, 4.6rem); font-weight: 850; line-height: 1; letter-spacing: -.05em; color: var(--ink); }
.stripes { display: flex; flex-direction: column; align-items: center; gap: 5px; margin: 1.1rem 0 .2rem; }
.stripes i { display: block; height: 4px; border-radius: 4px; background: var(--accent); }
.stripes i:nth-child(1) { width: 120px; } .stripes i:nth-child(2) { width: 100px; opacity: .85; } .stripes i:nth-child(3) { width: 76px; opacity: .7; } .stripes i:nth-child(4) { width: 48px; opacity: .55; }
.tagline { margin: .9rem 0 1.7rem; color: var(--muted); font-size: 1.12rem; }

.omni { display: flex; flex: 1; align-items: center; min-width: 0; overflow: hidden; border: 1px solid var(--line2); border-radius: 12px; background: var(--surface); }
.omni:focus-within { border-color: var(--accent); box-shadow: 0 0 0 3px var(--soft); }
.omni input { flex: 1; min-width: 0; padding: .6rem 1rem; border: 0; outline: none; background: transparent; color: inherit; font: inherit; }
.omni input::placeholder { color: var(--faint); }
.go { align-self: stretch; margin: 4px; padding: 0 1.4rem; border: 0; border-radius: 9px; background: var(--accent); color: var(--accent-ink); font-weight: 750; }
.go:hover { filter: brightness(1.06); }
.omni.big { flex: none; width: 100%; border-width: 2px; border-radius: 16px; box-shadow: var(--shadow); }
.omni.big .omni-ic { width: 1.45rem; height: 1.45rem; margin-left: 1.2rem; color: var(--faint); }
.omni.big input { padding: 1.15rem .85rem; font-size: 1.15rem; }
.omni.big .go { margin: 6px; padding: 0 2.1rem; border-radius: 11px; font-size: 1.05rem; }
.engine { flex: none; padding: .45rem .6rem; border: 1px solid var(--line); border-radius: 9px; background: var(--raised); color: var(--ink); font-size: .88rem; font-weight: 620; }
.engine:hover, .engine:focus { border-color: var(--accent); outline: none; }

.quick { display: flex; flex-wrap: wrap; justify-content: center; gap: .75rem; margin-top: 1.7rem; }
.tile { position: relative; display: flex; flex-direction: column; align-items: center; gap: .5rem; width: 6.4rem; padding: .9rem .3rem .7rem; border: 1px solid var(--line); border-radius: var(--r); background: var(--surface); color: var(--ink); font-size: .88rem; text-decoration: none; }
.tile:hover { border-color: var(--accent); }
.tile b { display: grid; place-items: center; width: 2.9rem; height: 2.9rem; border-radius: 12px; color: #fff; font-size: 1.15rem; }
.tile span { max-width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.tile .x { position: absolute; top: .25rem; right: .25rem; display: none; background: var(--surface); border: 1px solid var(--line); }
.editing .tile .x { display: grid; }
.tile.add { border-style: dashed; }
.tile.add b { background: transparent !important; border: 1px dashed var(--line2); color: var(--muted); }
.x { display: grid; place-items: center; flex: none; width: 1.5rem; height: 1.5rem; padding: 0; border: 0; border-radius: 50%; background: transparent; color: inherit; }
.x .ic { width: .9rem; height: .9rem; stroke-width: 2.3; }
.x:hover { background: var(--line2); }

.widgets { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 1.1rem; width: 100%; max-width: 72rem; margin: 2.6rem auto 0; }
.widgets .card { display: flex; flex-direction: column; gap: .85rem; padding: 1.2rem 1.25rem; min-height: 12rem; }
.widgets header { display: flex; align-items: center; gap: .6rem; }
.widgets header h2 { flex: 1; margin: 0; font-size: 1.08rem; }
.w-ai { cursor: pointer; border-top: 4px solid #facc15; }
.w-games { border-top: 4px solid var(--accent); }
.w-chat { border-top: 4px solid var(--navy); }
:root[data-theme="dark"] .w-chat { border-top-color: #60a5fa; }
.w-ai header .ic { color: #eab308; }
.mini-ask { display: flex; align-items: center; margin-top: auto; border: 1px solid var(--line2); border-radius: 12px; background: var(--field); }
.mini-ask:focus-within { border-color: #eab308; }
.mini-ask input { flex: 1; min-width: 0; padding: .75rem .9rem; border: 0; outline: none; background: transparent; color: inherit; font: inherit; }
.mini-ask button { display: grid; place-items: center; width: 2.5rem; height: 2.5rem; margin: 4px; border: 0; border-radius: 9px; background: #facc15; color: #111; }
.mini-games { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: .55rem; margin-top: auto; }
.mini-games button { display: flex; flex-direction: column; justify-content: flex-end; aspect-ratio: 1; padding: .5rem; border: 0; border-radius: 12px; color: #fff; font-size: .74rem; font-weight: 700; text-align: left; }
.mini-games button:hover { filter: brightness(1.08); }
.mini-chat { display: flex; flex-direction: column; gap: .4rem; flex: 1; min-height: 0; overflow: hidden; font-size: .9rem; }
.mini-chat p { margin: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.mini-chat b { margin-right: .4rem; }
.w-chat .btn { align-self: flex-start; }
.recent { width: 100%; max-width: 50rem; margin: 2.2rem auto 0; text-align: center; }
.recent h2 { margin: 0 0 .65rem; color: var(--muted); font-size: .9rem; font-weight: 650; }
.recent-list { display: flex; flex-wrap: wrap; justify-content: center; gap: .45rem; }
.recent-list a { max-width: 16rem; padding: .38rem .9rem; overflow: hidden; border: 1px solid var(--line); border-radius: 10px; background: var(--surface); color: var(--ink); font-size: .88rem; text-decoration: none; text-overflow: ellipsis; white-space: nowrap; }
.recent-list a:hover { border-color: var(--accent); }
.keys { margin: 2.4rem 0 0; color: var(--faint); font-size: .82rem; text-align: center; }
.keys kbd + kbd { margin-left: .2rem; }
.keys .sep { display: inline-block; width: 1rem; }

/* ================= browser ================= */
.tabs { display: flex; align-items: flex-end; gap: .3rem; padding: .55rem .7rem 0; overflow-x: auto; scrollbar-width: none; background: var(--raised); }
.tabs::-webkit-scrollbar { display: none; }
.tab { display: flex; align-items: center; gap: .4rem; flex: 0 1 14rem; min-width: 6.5rem; padding: .5rem .4rem .5rem .9rem; border-radius: 11px 11px 0 0; color: var(--muted); font-size: .9rem; cursor: pointer; user-select: none; }
.tab:hover { background: color-mix(in srgb, var(--surface) 60%, transparent); color: var(--ink); }
.tab[aria-selected="true"] { background: var(--surface); color: var(--ink); box-shadow: inset 0 3px 0 var(--accent); }
.tab span { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.tab.loading span::before { content: ""; display: inline-block; width: .6rem; height: .6rem; margin-right: .45rem; border: 2px solid var(--accent); border-right-color: transparent; border-radius: 50%; vertical-align: -1px; animation: spin .8s linear infinite; }
.newtab { display: grid; place-items: center; flex: none; width: 2.2rem; height: 2.1rem; margin-bottom: .2rem; padding: 0; border: 0; border-radius: 9px; background: transparent; color: var(--muted); }
.newtab:hover { background: var(--surface); color: var(--ink); }
.bar { display: flex; align-items: center; gap: .35rem; padding: .55rem .8rem; background: var(--surface); border-bottom: 1px solid var(--line); }
#star.on { color: #f59e0b; }
#star.on .ic { fill: currentColor; }
.loadbar { position: relative; z-index: 4; height: 3px; margin-top: -3px; background: var(--accent); transform-origin: left; animation: load 1.6s ease-in-out infinite; }
@keyframes load { 0% { transform: scaleX(0); } 60% { transform: scaleX(.85); } 100% { transform: scaleX(1); opacity: 0; } }
.frames { position: relative; flex: 1; min-height: 0; background: var(--bg); }
.frames iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; background: #fff; }
.empty-browser { position: absolute; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: .7rem; padding: 1rem; color: var(--faint); text-align: center; }
.status { position: absolute; z-index: 5; top: 1.5rem; left: 50%; width: calc(100% - 2rem); max-width: 36rem; transform: translateX(-50%); padding: 1.05rem 1.35rem; border: 1px solid var(--line); border-radius: var(--r); background: var(--surface); box-shadow: var(--shadow); }
.status.error { border-color: var(--err); color: var(--err); }
.status .row { margin-top: .75rem; }
.status .chipbtn { color: var(--ink); }

/* ================= pages ================= */
.page-head { display: flex; align-items: flex-end; justify-content: space-between; gap: 1rem; flex-wrap: wrap; margin-bottom: 1.3rem; }
.page-head h1 { margin: 0; font-size: 2.3rem; font-weight: 850; letter-spacing: -.04em; }
.page-head p { margin: .2rem 0 0; color: var(--muted); }
.search-field { display: flex; align-items: center; gap: .55rem; width: min(24rem, 100%); padding: 0 1rem; border: 1px solid var(--line2); border-radius: 12px; background: var(--surface); color: var(--faint); }
.search-field:focus-within { border-color: var(--accent); }
.search-field input { flex: 1; min-width: 0; padding: .72rem 0; border: 0; outline: none; background: transparent; color: var(--ink); font: inherit; }
.cats { margin: 0 0 1.3rem; }
.game-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(12.5rem, 1fr)); gap: 1rem; }
.game-card { position: relative; display: flex; flex-direction: column; overflow: hidden; padding: 0; border: 1px solid var(--line); border-radius: var(--r); background: var(--surface); text-align: left; }
.game-card:hover { border-color: var(--accent); }
.game-art { display: grid; place-items: center; aspect-ratio: 16 / 10; }
.game-art b { font-size: 2.5rem; font-weight: 850; letter-spacing: -.05em; color: rgba(255, 255, 255, .95); }
.game-info { display: flex; flex-direction: column; gap: .1rem; padding: .8rem .95rem .9rem; }
.game-info strong { overflow: hidden; font-size: 1rem; text-overflow: ellipsis; white-space: nowrap; }
.game-info small { color: var(--muted); font-size: .82rem; }
.game-card .badge { position: absolute; top: .6rem; left: .6rem; padding: .14rem .6rem; border-radius: 999px; background: var(--accent); color: var(--accent-ink); font-size: .72rem; font-weight: 750; }
.game-card .x { position: absolute; top: .5rem; right: .5rem; background: rgba(0, 0, 0, .45); color: #fff; }
.game-card.add { align-items: center; justify-content: center; gap: .5rem; min-height: 13rem; border-style: dashed; color: var(--muted); }
.game-card.add .ic { width: 2.1rem; height: 2.1rem; }
.fine { margin: 1.7rem 0 0; color: var(--faint); font-size: .84rem; }
.set-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(23rem, 1fr)); gap: 1.1rem; align-items: start; }
.card.set { padding: 1.2rem 1.3rem 1.3rem; }
.card.set h2 { margin: 0 0 .55rem; font-size: 1.12rem; }
.card.set h3 { margin: 1.2rem 0 .55rem; font-size: .98rem; }
.hint { margin: 0 0 .8rem; color: var(--muted); font-size: .9rem; }
.hint.flat { margin: 0; }
.row { display: flex; flex-wrap: wrap; align-items: center; gap: .55rem; margin-top: .8rem; }
.row.between { justify-content: space-between; }
.panic-row { align-items: flex-end; flex-wrap: nowrap; }
.panic-row .chipbtn { margin-bottom: .15rem; }
.panic-row .key { width: 4.6rem; flex: none; }
.panic-row .key .field { text-align: center; }
.panic-row .grow { flex: 1; min-width: 0; }
.lbl { display: flex; flex-direction: column; gap: .35rem; margin-top: .8rem; color: var(--muted); font-size: .88rem; }
.lbl .field { color: var(--ink); font-size: 1rem; }
.swatches { display: flex; flex-wrap: wrap; gap: .6rem; margin: 1rem 0 .75rem; }
.swatches button { width: 2.3rem; height: 2.3rem; border: 3px solid var(--surface); border-radius: 50%; box-shadow: 0 0 0 1px var(--line2); }
.swatches button[aria-pressed="true"] { box-shadow: 0 0 0 2px var(--ink); }
.custom { display: flex; align-items: center; gap: .6rem; color: var(--muted); font-size: .9rem; }
.custom input { width: 2.6rem; height: 2rem; padding: 0; border: 1px solid var(--line2); border-radius: 8px; background: none; }

/* ================= Verity AI (black with fat yellow rain) ================= */
.view-ai { position: relative; background: #000; color: #f5f5f5; }
#rain { position: absolute; inset: 0; width: 100%; height: 100%; display: block; }
.ai-shell { position: relative; z-index: 1; display: flex; flex-direction: column; width: 100%; max-width: 54rem; height: 100%; margin: 0 auto; padding: 1rem 1.3rem .7rem; }
.ai-head { display: flex; align-items: center; gap: .85rem; flex-wrap: wrap; padding-bottom: .9rem; }
.ai-title { display: flex; align-items: center; gap: .6rem; flex: 1; }
.ai-title .ic { width: 1.7rem; height: 1.7rem; color: #facc15; }
.ai-title h1 { margin: 0; font-size: 1.65rem; font-weight: 850; letter-spacing: -.035em; color: #facc15; }
.ai-models { display: flex; gap: 4px; padding: 4px; border: 1px solid rgba(250, 204, 21, .35); border-radius: 12px; background: rgba(0, 0, 0, .8); }
.ai-models button { display: flex; align-items: center; gap: .45rem; padding: .48rem 1rem; border: 0; border-radius: 9px; background: transparent; color: #d4d4d4; font-size: .92rem; font-weight: 680; }
.ai-models button:hover { color: #fff; }
.ai-models button[aria-checked="true"] { background: #facc15; color: #111; }
.ai-models i { width: .45rem; height: .45rem; border-radius: 50%; background: #6b6b6b; }
.ai-models i.ready { background: #22c55e; }
.ai-new { display: flex; align-items: center; gap: .4rem; padding: .48rem 1rem; border: 1px solid rgba(255, 255, 255, .22); border-radius: 12px; background: rgba(0, 0, 0, .75); color: #e5e5e5; font-size: .9rem; }
.ai-new:hover { border-color: #facc15; color: #facc15; }
.ai-log { flex: 1; min-height: 0; overflow-y: auto; display: flex; flex-direction: column; gap: 1rem; padding: .6rem .2rem 1rem; scrollbar-color: #444 transparent; }
.ai-empty { margin: auto; padding: 1rem; text-align: center; }
.ai-empty h2 { margin: 0; font-size: clamp(2rem, 4.5vw, 3rem); font-weight: 850; letter-spacing: -.045em; color: #fff; }
.ai-empty p { margin: .55rem 0 1.5rem; color: #bdbdbd; }
.ai-suggest { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: .6rem; max-width: 38rem; margin: 0 auto; }
.ai-suggest button { padding: .85rem 1rem; border: 1px solid rgba(250, 204, 21, .3); border-radius: 14px; background: rgba(0, 0, 0, .8); color: #e5e5e5; font-size: .92rem; text-align: left; }
.ai-suggest button:hover { border-color: #facc15; }
.ai-msg { display: flex; flex-direction: column; gap: .3rem; max-width: 100%; }
.ai-msg.user { align-items: flex-end; }
.ai-msg .who { color: #a3a3a3; font-size: .8rem; font-weight: 680; }
.ai-msg.bot .who { color: #facc15; }
.ai-bubble { max-width: min(44rem, 92%); padding: .8rem 1.05rem; border: 1px solid rgba(255, 255, 255, .12); border-radius: 18px; background: rgba(12, 12, 12, .92); line-height: 1.6; overflow-wrap: anywhere; }
.ai-msg.user .ai-bubble { background: #facc15; border-color: #facc15; color: #111; border-bottom-right-radius: 6px; white-space: pre-wrap; }
.ai-msg.bot .ai-bubble { border-bottom-left-radius: 6px; }
.ai-bubble p { margin: 0 0 .7rem; }
.ai-bubble p:last-child { margin-bottom: 0; }
.ai-bubble pre { margin: .5rem 0; padding: .8rem .95rem; overflow-x: auto; border: 1px solid rgba(255, 255, 255, .12); border-radius: 12px; background: #050505; font-size: .86rem; }
.ai-bubble code { font-family: "JetBrains Mono", "Cascadia Code", ui-monospace, Menlo, monospace; font-size: .9em; }
.ai-bubble :not(pre) > code { padding: .05rem .35rem; border-radius: 6px; background: rgba(255, 255, 255, .1); }
.ai-bubble a { color: #facc15; }
.ai-bubble ul, .ai-bubble ol { margin: .2rem 0 .7rem; padding-left: 1.3rem; }
.ai-bubble.err { border-color: rgba(255, 120, 110, .5); color: #ffb4ab; }
.ai-bubble.typing::after { content: ""; display: inline-block; width: .5rem; height: 1rem; margin-left: .15rem; vertical-align: -2px; background: #facc15; animation: blink 1s steps(2) infinite; }
@keyframes blink { 50% { opacity: 0; } }
.ai-tools { display: flex; gap: .3rem; }
.ai-tools button { display: flex; align-items: center; gap: .3rem; padding: .18rem .6rem; border: 1px solid rgba(255, 255, 255, .18); border-radius: 999px; background: rgba(0, 0, 0, .7); color: #bdbdbd; font-size: .78rem; }
.ai-tools button:hover { color: #facc15; border-color: #facc15; }
.ai-tools .ic { width: .9rem; height: .9rem; }
.ai-compose { display: flex; align-items: flex-end; gap: .45rem; padding: .45rem; border: 1px solid rgba(250, 204, 21, .45); border-radius: 18px; background: rgba(8, 8, 8, .94); }
.ai-compose:focus-within { border-color: #facc15; box-shadow: 0 0 0 3px rgba(250, 204, 21, .2); }
.ai-compose textarea { flex: 1; min-width: 0; max-height: 12rem; padding: .68rem .85rem; border: 0; outline: none; resize: none; background: transparent; color: #fff; font: inherit; line-height: 1.45; }
.ai-compose textarea::placeholder { color: #8a8a8a; }
.ai-send { display: grid; place-items: center; flex: none; width: 2.8rem; height: 2.8rem; border: 0; border-radius: 13px; background: #facc15; color: #111; }
.ai-send.stop { background: #f5f5f5; }
.ai-fine { margin: .5rem 0 0; color: #7a7a7a; font-size: .78rem; text-align: center; }

/* ================= chat drawer ================= */
.chat { position: relative; z-index: 6; display: flex; flex-direction: column; width: var(--chat); height: 100vh; height: 100dvh; min-height: 0; background: var(--surface); border-left: 1px solid var(--line); }
.chat-head { display: flex; align-items: center; gap: .5rem; padding: 1rem .85rem .8rem 1.15rem; border-bottom: 1px solid var(--line); }
.chat-head > div { flex: 1; min-width: 0; }
.chat-head h2 { margin: 0; font-size: 1.12rem; }
.chat-sub { display: flex; align-items: center; gap: .45rem; margin: .1rem 0 0; color: var(--muted); font-size: .84rem; }
.chat-log { flex: 1; min-height: 0; overflow-y: auto; display: flex; flex-direction: column; gap: .15rem; padding: .9rem .9rem .4rem; }
.chat-empty { margin: auto; color: var(--faint); font-size: .95rem; }
.msg { position: relative; padding: .4rem .55rem; border-radius: 10px; }
.msg:hover { background: var(--raised); }
.msg.cont { padding-top: .05rem; }
.msg.cont .who { display: none; }
.msg .who { display: flex; align-items: baseline; gap: .45rem; margin-bottom: .1rem; }
.msg .who b { font-size: .9rem; }
.msg .who time { color: var(--faint); font-size: .75rem; }
.msg.mine .who b::after { content: " (you)"; color: var(--faint); font-weight: 400; }
.msg p { margin: 0; font-size: .96rem; overflow-wrap: anywhere; white-space: pre-wrap; }
.pic { position: relative; display: block; margin-top: .35rem; padding: 0; overflow: hidden; border: 1px solid var(--line); border-radius: 12px; background: var(--field); cursor: zoom-in; }
.pic img { display: block; max-width: 100%; max-height: 280px; }
.pic.blur img { filter: blur(22px) saturate(.6); transform: scale(1.08); }
.pic.blur::after { content: "Tap to show picture"; position: absolute; inset: 0; display: grid; place-items: center; color: #fff; font-size: .88rem; font-weight: 650; text-shadow: 0 1px 6px rgba(0, 0, 0, .7); cursor: pointer; }
.gone { margin-top: .3rem; color: var(--faint); font-size: .84rem; font-style: italic; }
.mod { position: absolute; top: .3rem; right: .3rem; display: none; gap: .25rem; }
.msg:hover .mod, .msg:focus-within .mod { display: flex; }
.mod button { padding: .12rem .55rem; border: 1px solid var(--line2); border-radius: 999px; background: var(--surface); font-size: .76rem; }
.mod button:hover { border-color: var(--err); color: var(--err); }
.chat-preview { position: relative; align-self: flex-start; margin: .45rem .9rem 0; }
.chat-preview img { display: block; max-width: 170px; max-height: 120px; border: 1px solid var(--line2); border-radius: 10px; }
.chat-preview .x { position: absolute; top: -.5rem; right: -.5rem; background: var(--surface); border: 1px solid var(--line2); }
.chat-as { padding: .55rem 1.15rem 0; color: var(--muted); font-size: .84rem; }
.chat-form { display: flex; align-items: center; gap: .3rem; margin: .5rem .75rem .85rem; padding: .3rem; border: 1px solid var(--line2); border-radius: 14px; background: var(--field); }
.chat-form:focus-within { border-color: var(--accent); }
.chat-tools { display: flex; }
.chat-tools .ghost { width: 2.2rem; height: 2.2rem; }
.chat-form input { flex: 1; min-width: 0; padding: .5rem .3rem; border: 0; outline: none; background: transparent; color: inherit; font: inherit; }
.send { display: grid; place-items: center; flex: none; width: 2.5rem; height: 2.5rem; padding: 0; border: 0; border-radius: 11px; background: var(--accent); color: var(--accent-ink); }
.send:disabled { opacity: .5; cursor: default; }
#camVideo { display: block; width: 100%; max-height: 50vh; margin-top: .6rem; border-radius: 14px; background: #000; transform: scaleX(-1); }
#camVideo.back { transform: none; }

/* ================= overlays ================= */
.viewer { position: fixed; inset: 0; z-index: 40; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 1.4rem; padding: 1.5rem; background: rgba(6, 14, 30, .9); }
.viewer img { max-width: min(64rem, 100%); max-height: calc(100% - 6rem); border-radius: 16px; }
dialog { width: calc(100% - 2rem); max-width: 30rem; max-height: calc(100% - 2rem); padding: 0; overflow: auto; border: 1px solid var(--line); border-radius: 18px; background: var(--surface); color: var(--ink); box-shadow: var(--shadow); }
dialog::backdrop { background: rgba(6, 14, 30, .55); }
.sheet { padding: 1.2rem 1.45rem 1.45rem; }
.sheet-head { display: flex; align-items: center; justify-content: space-between; }
.sheet h2 { margin: 0; font-size: 1.3rem; letter-spacing: -.02em; }
.actions { display: flex; justify-content: flex-end; align-items: center; gap: .5rem; margin-top: 1.15rem; }
.toast { position: fixed; left: 50%; bottom: 1.3rem; z-index: 60; max-width: calc(100% - 2rem); transform: translateX(-50%); padding: .72rem 1.15rem; border-radius: 12px; background: var(--navy); color: #fff; box-shadow: var(--shadow); }
:root[data-theme="dark"] .toast { background: #f3f5fa; color: var(--navy); }
.plain { display: flex; overflow: auto; }
.plain .center { margin: auto; padding: 2rem; text-align: center; }

/* ================= responsive ================= */
@media (max-width: 1150px) { .widgets { grid-template-columns: repeat(2, minmax(0, 1fr)); } .w-chat { grid-column: 1 / -1; } }
@media (max-width: 960px) {
  :root:not(.side-hidden) { --side: 84px; }
  .brand-name, .nav-item span, .status-text, .nav-item .count:not(.hot) { display: none; }
  .side-top { flex-direction: column; }
  .nav-item { justify-content: center; padding: .8rem 0; }
  .nav-item .count.hot { position: absolute; top: .3rem; right: .4rem; min-width: 1.1rem; line-height: 1.1rem; font-size: .64rem; }
  .status-card { justify-content: center; padding: .85rem 0; }
  .brand { justify-content: center; }
}
@media (max-width: 720px) {
  html { font-size: 16px; }
  body { grid-template-columns: minmax(0, 1fr); grid-template-rows: minmax(0, 1fr) auto; }
  .main { grid-column: 1; grid-row: 1; }
  .side { grid-column: 1; grid-row: 2; flex-direction: row; align-items: center; padding: .35rem .5rem; border-right: 0; border-top: 1px solid var(--line); }
  .side-top { flex-direction: row; margin: 0; }
  .side-top .brand { display: none; }
  .side-nav { flex-direction: row; justify-content: space-around; flex: 1; }
  .nav-item { width: auto; padding: .6rem; }
  .status-card { margin: 0; width: auto; padding: .6rem; border: 0; background: none; }
  .side-show { top: auto; bottom: .8rem; }
  :root.side-hidden .home-bar, :root.side-hidden .page-head, :root.side-hidden .ai-head { padding-left: 0; }
  :root.side-hidden .tabs { padding-left: .7rem; }
  .chat { position: fixed; inset: 0; width: 100%; border-left: 0; }
  .view-home, .view-games, .view-settings { padding: 1rem; }
  .widgets { grid-template-columns: 1fr; }
  .keys, #fullscreen, #forward, .engine, .pill, .hello span { display: none; }
  .ai-suggest { grid-template-columns: 1fr; }
  .set-grid { grid-template-columns: 1fr; }
}
WIAP_END_OF_FILE
cat > public/app.js <<'WIAP_END_OF_FILE'
"use strict";
// Will i am proxy: dashboard, tabs and proxy engines (Scramjet 2 with Ultraviolet as backup).

const $ = (id) => document.getElementById(id);
const DEFAULT_NAME = "Will i am proxy";
const ORIGIN = location.origin;
const wispUrl = (location.protocol === "https:" ? "wss" : "ws") + "://" + location.host + "/wisp/";
const SEARCH = {
  google: { name: "Google", url: "https://www.google.com/search?q=%s" },
  bing: { name: "Bing", url: "https://www.bing.com/search?q=%s" },
  duckduckgo: { name: "DuckDuckGo", url: "https://duckduckgo.com/?q=%s" },
  brave: { name: "Brave", url: "https://search.brave.com/search?q=%s" },
};
const ENGINE_NAMES = { scramjet: "Scramjet", uv: "Ultraviolet" };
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
if (store.get("design", 0) < 3) {
  try { ["accent", "mode", "collapsed"].forEach((k) => localStorage.removeItem("wiap:" + k)); } catch {}
  delete document.documentElement.dataset.theme;
  document.documentElement.style.removeProperty("--accent");
  store.set("design", 3);
}
const isHex = (v) => typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v);
const isHttp = (v) => typeof v === "string" && /^https?:\/\//i.test(v);
const pick = (v, ok, d) => (ok(v) ? v : d);

const settings = {
  engine: pick(store.get("engine", "scramjet"), (v) => !!ENGINE_NAMES[v], "scramjet"),
  transport: pick(store.get("transport", "libcurl"), (v) => !!TRANSPORT_NAMES[v], "libcurl"),
  search: pick(store.get("search", store.get("engineSearch", "duckduckgo")), (v) => !!SEARCH[v], "duckduckgo"),
  accent: pick(store.get("accent", SWATCHES[0]), isHex, SWATCHES[0]),
  mode: store.get("mode", "light") === "dark" ? "dark" : "light",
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
  $("accent").value = settings.accent;
  document.querySelectorAll("#swatches button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.color === settings.accent)));
}


/* ================= views ================= */
let view = "home";
function setView(v) {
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
  $("engineName").textContent = ENGINE_NAMES[engine.current || settings.engine];
  $("connName").textContent = TRANSPORT_NAMES[settings.transport] + (state === "ok" ? " · connected" : state === "bad" ? " · offline" : " · connecting");
}

/* ================= proxy engines ================= */
const engine = { current: null, ready: null, available: null, sj: null, uvConn: null, keepalive: null };

async function getAvailable() {
  if (!engine.available) {
    try { engine.available = await (await fetch("/engines.json", { cache: "no-store" })).json(); }
    catch { engine.available = { scramjet: true, uv: true, transports: { scramjet: { libcurl: true, epoxy: true }, uv: { libcurl: true, epoxy: true } } }; }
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
  const scramjetConfig = self.$scramjet && self.$scramjet.defaultConfig;
  const paths = { scramjetPath: "/scramjet/scramjet.js", wasmPath: "/scramjet/scramjet.wasm", injectPath: "/controller/controller.inject.js" };
  const opts = { serviceworker: navigator.serviceWorker.controller, transport, config: paths, ...paths };
  if (scramjetConfig) opts.scramjetConfig = scramjetConfig;
  engine.sj = new Controller(opts);
  if (typeof engine.sj.wait === "function") await withTimeout(engine.sj.wait(), 20000, "Scramjet didn't start in time");
  await sleep(150);
  // Browsers put idle service workers to sleep; a small ping keeps Scramjet's routes alive.
  clearInterval(engine.keepalive);
  engine.keepalive = setInterval(() => { try { navigator.serviceWorker.controller?.postMessage("keepalive"); } catch {} }, 15000);
}

async function startUV() {
  await loadScript("/uv/uv.bundle.js");
  await loadScript("/uv-config.js");
  await registerSW("/uv-sw.js", "/service/");
  let mod;
  try { mod = await import("/baremux/index.mjs"); } catch { await loadScript("/baremux/index.js"); mod = self.BareMux; }
  if (!engine.uvConn) engine.uvConn = new mod.BareMuxConnection("/baremux/worker.js");
  await setUVTransport();
}
async function setUVTransport() {
  if (settings.transport === "epoxy") await engine.uvConn.setTransport("/epoxy/index.mjs", [{ wisp: wispUrl }]);
  else await engine.uvConn.setTransport("/libcurl/index.mjs", [{ wisp: wispUrl, websocket: wispUrl }]);
}

function ensureReady() {
  if (engine.ready) return engine.ready;
  engine.ready = (async () => {
    const av = await getAvailable();
    const order = settings.engine === "uv" ? ["uv", "scramjet"] : ["scramjet", "uv"];
    let lastErr = null;
    for (const name of order) {
      if (!av[name]) continue;
      if (av.transports && av.transports[name] && !av.transports[name][settings.transport]) {
        const other = settings.transport === "libcurl" ? "epoxy" : "libcurl";
        if (av.transports[name][other]) settings.transport = other;
      }
      engine.current = name;
      setStatus("wait", `Starting ${ENGINE_NAMES[name]}…`);
      try {
        await (name === "scramjet" ? startScramjet() : startUV());
        setStatus("ok", `Connected with ${ENGINE_NAMES[name]} + ${TRANSPORT_NAMES[settings.transport]}`);
        if (name !== settings.engine && lastErr) toast(`${ENGINE_NAMES[settings.engine]} couldn't start (${lastErr.message}). Using ${ENGINE_NAMES[name]} for now.`);
        paintEngine();
        return name;
      } catch (e) {
        console.warn("[wiap]", name, e);
        lastErr = e;
      }
    }
    throw lastErr || new Error("no proxy engine is installed on the server");
  })().catch((e) => {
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
    const name = await ensureReady();
    setStatus("wait", "Switching connection…");
    if (name === "uv") await setUVTransport();
    else if (engine.sj && typeof engine.sj.setTransport === "function") await engine.sj.setTransport(await makeScramjetTransport(v));
    else { saveTabs(); location.reload(); return; }
    setStatus("ok", `Connected with ${ENGINE_NAMES[name]} + ${TRANSPORT_NAMES[v]}`);
    toast("Switched to " + TRANSPORT_NAMES[v]);
    tabs.forEach((t) => { if (t.url && t.loaded) loadInto(t, t.url, false); });
  } catch (e) {
    toast("Couldn't switch: " + e.message);
  }
}
function switchEngine(v) {
  if (!ENGINE_NAMES[v] || v === settings.engine) return;
  settings.engine = v;
  store.set("engine", v);
  saveTabs();
  toast("Switching to " + ENGINE_NAMES[v] + "…");
  setTimeout(() => location.reload(), 400);
}

/* ---------- reading the real address out of a proxied one ---------- */
function decodeProxied(href) {
  if (typeof href !== "string" || !href.startsWith(ORIGIN)) return null;
  const rest = href.slice(ORIGIN.length);
  if (rest.startsWith("/service/") && self.__uv$config) {
    try { return __uv$config.decodeUrl(rest.slice("/service/".length)); } catch { return null; }
  }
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

function frameFor(t) {
  if (!t.frame) {
    const f = document.createElement("iframe");
    f.title = "Page";
    f.hidden = true;
    f.setAttribute("allow", "fullscreen; autoplay; clipboard-read; clipboard-write; encrypted-media; picture-in-picture; camera; microphone; display-capture; gamepad; gyroscope; accelerometer");
    f.addEventListener("load", () => onFrameLoad(t));
    $("frames").appendChild(f);
    t.frame = f;
  }
  return t.frame;
}

function newTab(url, background) {
  const t = { id: ++seq, url: null, title: "", frame: null, sj: null, btn: null, loading: false, loaded: false, tries: 0 };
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
  tabs.forEach((x) => { if (x.frame) x.frame.hidden = !(x === t && x.url); });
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
    const other = engine.current === "scramjet" ? "uv" : "scramjet";
    if (engine.available && engine.available[other]) {
      const sw = document.createElement("button");
      sw.type = "button";
      sw.className = "chipbtn";
      sw.textContent = "Use " + ENGINE_NAMES[other];
      sw.onclick = () => switchEngine(other);
      row.appendChild(sw);
    }
    s.appendChild(row);
  }
  s.hidden = false;
}

function loadInto(t, url, record) {
  const f = frameFor(t);
  t.loading = true;
  t.loaded = true;
  if (engine.current === "scramjet") {
    if (!t.sj) t.sj = engine.sj.createFrame(f);
    t.sj.go(url);
  } else {
    f.src = __uv$config.prefix + __uv$config.encodeUrl(url);
  }
  if (record) addVisit(url, hostOf(url));
  if (t === active) { f.hidden = false; $("loadbar").hidden = false; }
  renderTabs();
}

async function navigate(input, t) {
  const url = toUrl(input);
  if (!url) return;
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
    if (real && real !== t.url) { t.url = real; addVisit(real, hostOf(real)); saveTabs(); }
    const title = (w.document.title || "").trim();
    if (title && title !== t.title) { t.title = title; retitleVisit(t.url, title); }
  } catch {}
  if (t === active) { if (document.activeElement !== $("address")) $("address").value = t.url; updateStar(); }
}

// Keep new windows and "open in new tab" links (like sign-in pop-ups) inside the proxy.
function hookFrame(t) {
  let w;
  try { w = t.frame.contentWindow; if (!w || w.__wiapHooked) return; w.__wiapHooked = true; } catch { return; }
  try {
    w.document.addEventListener("click", (e) => {
      const a = e.target && e.target.closest && e.target.closest("a[target]");
      if (!a) return;
      const target = (a.getAttribute("target") || "").toLowerCase();
      if (!target || target === "_self" || target === "_parent" || target === "_top") return;
      const real = realUrl(a.href, t);
      if (!real) return;
      e.preventDefault();
      e.stopImmediatePropagation();
      newTab(real, e.ctrlKey || e.metaKey);
    }, true);
  } catch {}
  try {
    const original = w.open;
    w.open = function (u) {
      const real = u ? realUrl(String(u), t) : null;
      if (!real) return original ? original.apply(this, arguments) : null;
      const nt = newTab(real);
      return nt.frame ? nt.frame.contentWindow : null;
    };
  } catch {}
}

function onFrameLoad(t) {
  if (!t.url || !t.loaded) return;
  // Scramjet can briefly miss the very first request; if we landed on our own 404, try again.
  try {
    if (t.frame.contentDocument && t.frame.contentDocument.querySelector('meta[name="wiap-404"]') && t.tries < 3) {
      t.tries++;
      setTimeout(() => loadInto(t, t.url, false), 500 * t.tries);
      return;
    }
  } catch {}
  t.loading = false;
  if (t === active) $("loadbar").hidden = true;
  sync(t);
  hookFrame(t);
  renderTabs();
}

setInterval(() => { tabs.forEach(sync); renderTabs(); }, 1000);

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
  paintSeg("engineSeg", settings.engine);
  paintSeg("transportSeg", settings.transport);
  const av = engine.available;
  if (av) {
    $("engineSeg").querySelectorAll("button").forEach((b) => { b.disabled = !av[b.dataset.v]; b.title = av[b.dataset.v] ? "" : "Not installed on the server"; });
    const tr = av.transports && av.transports[engine.current || settings.engine];
    if (tr) $("transportSeg").querySelectorAll("button").forEach((b) => { b.disabled = !tr[b.dataset.v]; });
  }
  $("engineName").textContent = ENGINE_NAMES[engine.current || settings.engine];
}
seg("engineSeg", settings.engine, switchEngine);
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
$("homeOnline").onclick = () => window.WIAP.toggleChat && window.WIAP.toggleChat(true);

document.addEventListener("keydown", (e) => {
  if (e.altKey && !e.ctrlKey && !e.metaKey) {
    const k = e.key.toLowerCase();
    if (k === "t") { e.preventDefault(); newTab(); setView("browser"); $("address").focus(); }
    else if (k === "w") { e.preventDefault(); if (active) closeTab(active); }
    else if (k === "c") { e.preventDefault(); window.WIAP.toggleChat && window.WIAP.toggleChat(); }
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
function tick() {
  const d = new Date();
  const h = d.getHours();
  $("greet").textContent = h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
  $("clock").textContent = d.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" }) + " · " + d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
}
tick();
setInterval(tick, 10_000);

/* ================= picture viewers ================= */
function openViewer(id, focusId) { $(id).hidden = false; $(focusId).focus(); }
function closeViewers() { document.querySelectorAll(".viewer").forEach((v) => (v.hidden = true)); }
$("heroLogo").onclick = () => openViewer("secret", "secretBack");
$("secretBack").onclick = () => { closeViewers(); $("heroLogo").focus(); };
$("viewerBack").onclick = closeViewers;
document.querySelectorAll(".viewer").forEach((v) => v.addEventListener("click", (e) => { if (e.target === v) closeViewers(); }));
document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeViewers(); });

/* ================= shared API for chat.js, ai.js, games.js ================= */
window.WIAP = {
  toast, store, isTyping, uid, gradientFor, hueOf, setView, openAdd,
  open(url) { navigate(url); },
  showPicture(src) { $("viewerImg").src = src; openViewer("viewer", "viewerBack"); },
};

/* ================= start ================= */
applyTheme();
paintEngine();
setSearch(settings.search);
renderShortcuts();
renderVisits();
setStatus("wait", "Starting up…");

(function restore() {
  let saved = null;
  try { saved = JSON.parse(sessionStorage.getItem("wiap:tabs") || "null"); } catch {}
  const q = new URLSearchParams(location.search).get("q");
  if (saved && Array.isArray(saved.urls) && saved.urls.some(Boolean)) {
    saved.urls.forEach((u) => {
      const t = { id: ++seq, url: isHttp(u) ? u : null, title: isHttp(u) ? hostOf(u) : "", frame: null, sj: null, btn: null, loading: false, loaded: false, tries: 0 };
      tabs.push(t);
    });
    active = tabs[Math.min(saved.active || 0, tabs.length - 1)];
    renderTabs();
    if (active.url) { select(active); setView("browser"); } else setView("home");
  } else {
    newTab();
    setView("home");
  }
  if (q) navigate(q);
})();
getAvailable().then(() => { paintEngine(); ensureReady().catch(() => {}); });
WIAP_END_OF_FILE
cat > public/chat.js <<'WIAP_END_OF_FILE'
"use strict";
// Public chat client. Live updates over WebSocket, plus a poll every few seconds as a safety net,
// so messages always arrive within ~3 seconds even on networks that interfere with live connections.
(() => {
  const $ = (id) => document.getElementById(id);
  const { toast, store, uid } = window.WIAP;
  const panel = $("chat"), log = $("chatLog"), input = $("chatText"), sendBtn = $("chatSend");
  const MAX_DATA_URL = 850_000;

  let name = store.get("chatName", "");
  if (typeof name !== "string" || !name.trim()) { name = "Guest" + (1000 + Math.floor(Math.random() * 9000)); store.set("chatName", name); }
  let blur = store.get("chatBlur", true) !== false;
  let modKey = "";
  try { modKey = sessionStorage.getItem("wiap:modKey") || ""; } catch {}

  const mine = new Set();
  const rendered = new Map();
  const recent = [];
  let lastId = 0, isOpen = false, unread = 0, pending = null, ws = null, wsAlive = false, online = 0, pollTimer = null, firstLoad = true;

  /* ---------- panel ---------- */
  function setOpen(v) {
    isOpen = v;
    panel.hidden = !v;
    $("railChat").setAttribute("aria-current", String(v));
    if (v) { unread = 0; paintBadge(); scrollDown(true); input.focus(); }
  }
  function paintBadge() { const b = $("chatBadge"); b.hidden = !unread; b.textContent = unread > 9 ? "9+" : String(unread); }
  window.WIAP.toggleChat = (force) => setOpen(typeof force === "boolean" ? force : !isOpen);
  $("railChat").onclick = () => setOpen(!isOpen);
  $("chatClose").onclick = () => setOpen(false);
  $("openChatWidget").onclick = () => setOpen(true);

  function paintName() { $("chatNameBtn").textContent = name; $("chatNameBtn").title = "Change your name"; }
  const openName = () => { $("nameInput").value = name; $("nameDlg").showModal(); $("nameInput").select(); };
  $("chatNameBtn").onclick = openName;
  $("chatNameBtn2").onclick = openName;
  $("nameForm").addEventListener("submit", (e) => {
    e.preventDefault();
    const v = $("nameInput").value.replace(/[<>]/g, "").replace(/\s+/g, " ").trim().slice(0, 24);
    if (!v) return;
    name = v;
    store.set("chatName", v);
    paintName();
    $("nameDlg").close();
    toast("You're now " + v);
  });

  /* ---------- rendering ---------- */
  const nearBottom = () => log.scrollHeight - log.scrollTop - log.clientHeight < 120;
  function scrollDown(force) { if (force || nearBottom()) log.scrollTop = log.scrollHeight; }
  const timeOf = (t) => new Date(t).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });

  function picButton(m) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = "pic";
    if (blur && !mine.has(m.id)) b.classList.add("blur");
    const img = document.createElement("img");
    img.src = m.image;
    img.alt = "Picture from " + m.name;
    img.loading = "lazy";
    img.addEventListener("load", () => scrollDown(false));
    b.appendChild(img);
    b.onclick = () => { if (b.classList.contains("blur")) b.classList.remove("blur"); else window.WIAP.showPicture(m.image); };
    return b;
  }
  function modButtons(m) {
    const wrap = document.createElement("div");
    wrap.className = "mod";
    for (const [label, action] of [["Delete", "delete"], ["Ban", "ban"]]) {
      const b = document.createElement("button");
      b.type = "button";
      b.textContent = label;
      b.onclick = () => admin(action, m.id);
      wrap.appendChild(b);
    }
    return wrap;
  }
  function build(m, prev) {
    const el = document.createElement("div");
    el.className = "msg";
    el.dataset.id = m.id;
    el.dataset.name = m.name;
    el.dataset.t = m.t;
    if (mine.has(m.id)) el.classList.add("mine");
    if (prev && prev.dataset.name === m.name && m.t - Number(prev.dataset.t) < 180_000) el.classList.add("cont");
    const who = document.createElement("div");
    who.className = "who";
    const b = document.createElement("b");
    b.textContent = m.name;
    b.style.color = m.color;
    const time = document.createElement("time");
    time.textContent = timeOf(m.t);
    who.append(b, time);
    el.appendChild(who);
    if (m.text) { const p = document.createElement("p"); p.textContent = m.text; el.appendChild(p); }
    if (m.image) el.appendChild(picButton(m));
    else if (m.imageGone) { const g = document.createElement("div"); g.className = "gone"; g.textContent = "Picture expired"; el.appendChild(g); }
    if (modKey) el.appendChild(modButtons(m));
    return el;
  }
  function add(m, quiet) {
    if (!m || rendered.has(m.id)) return;
    const stick = nearBottom() || mine.has(m.id);
    // Insert in id order, in case a poll and the live connection race each other.
    let before = null, prev = null;
    for (const el of log.querySelectorAll(".msg")) { if (Number(el.dataset.id) > m.id) { before = el; break; } prev = el; }
    const el = build(m, prev);
    log.insertBefore(el, before);
    rendered.set(m.id, el);
    lastId = Math.max(lastId, m.id);
    $("chatEmpty").hidden = true;
    recent.push(m);
    recent.sort((x, y) => x.id - y.id);
    if (recent.length > 3) recent.shift();
    paintMini();
    if (stick) scrollDown(true);
    if (!quiet && !isOpen && !mine.has(m.id)) { unread++; paintBadge(); }
  }
  function removeMsg(id) {
    const el = rendered.get(id);
    if (el) { el.remove(); rendered.delete(id); }
    const i = recent.findIndex((m) => m.id === id);
    if (i >= 0) recent.splice(i, 1);
    paintMini();
    $("chatEmpty").hidden = rendered.size > 0;
  }
  function resetLog() {
    rendered.forEach((el) => el.remove());
    rendered.clear();
    recent.length = 0;
    lastId = 0;
    paintMini();
    $("chatEmpty").hidden = false;
  }
  function paintMini() {
    const box = $("miniChat");
    if (!recent.length) { box.innerHTML = '<p class="faint">No messages yet. Be the first!</p>'; return; }
    box.replaceChildren(...recent.slice(-3).map((m) => {
      const p = document.createElement("p");
      const b = document.createElement("b");
      b.textContent = m.name;
      b.style.color = m.color;
      p.append(b, document.createTextNode(m.text || "sent a picture"));
      return p;
    }));
  }
  function setOnline(count) {
    if (typeof count === "number") online = count;
    const label = online <= 1 ? "Just you online" : online + " people online";
    $("chatOnline").textContent = label;
    $("chatWidgetOnline").textContent = online <= 1 ? "1 online" : online + " online";
    $("homeOnline").querySelector("span").textContent = online <= 1 ? "Chat" : online + " in chat";
  }
  function setLive(ok) {
    $("chatLive").className = "live" + (ok ? " ok" : "");
    $("homeOnline").querySelector(".live").className = "live" + (ok ? " ok" : "");
    if (!ok) $("chatOnline").textContent = "Reconnecting…";
  }

  /* ---------- connection ---------- */
  async function poll() {
    try {
      const r = await fetch("/chat/poll?after=" + lastId + "&uid=" + uid, { cache: "no-store" });
      const j = await r.json();
      j.messages.forEach((m) => add(m, firstLoad));
      firstLoad = false;
      const keep = new Set(j.ids);
      [...rendered.keys()].forEach((id) => { if (!keep.has(id)) removeMsg(id); });
      setOnline(j.online);
      setLive(true);
    } catch {
      setLive(false);
    }
  }
  function schedulePoll() {
    clearTimeout(pollTimer);
    // With a healthy live connection a slow safety poll is enough; otherwise poll fast.
    pollTimer = setTimeout(async () => { await poll(); schedulePoll(); }, wsAlive ? 3000 : 1500);
  }
  function connectWS() {
    try { ws = new WebSocket((location.protocol === "https:" ? "wss" : "ws") + "://" + location.host + "/chat/ws?uid=" + uid); }
    catch { ws = null; return; }
    let lastBeat = Date.now();
    const beat = setInterval(() => {
      if (!ws || ws.readyState !== 1) return;
      try { ws.send("here"); } catch {}
      if (Date.now() - lastBeat > 25_000) { try { ws.close(); } catch {} }
    }, 8000);
    ws.onopen = () => { wsAlive = true; setLive(true); };
    ws.onmessage = (e) => {
      lastBeat = Date.now();
      let msg;
      try { msg = JSON.parse(e.data); } catch { return; }
      const { event, data } = msg;
      if (event === "message") add(data);
      else if (event === "delete") removeMsg(data.id);
      else if (event === "clear") resetLog();
      else if (event === "online" || event === "hello") setOnline(data.count ?? data.online);
    };
    ws.onclose = () => {
      clearInterval(beat);
      wsAlive = false;
      ws = null;
      setTimeout(connectWS, 4000);
    };
    ws.onerror = () => {};
  }

  /* ---------- sending ---------- */
  async function send(e) {
    e.preventDefault();
    const text = input.value.trim();
    if (!text && !pending) return;
    sendBtn.disabled = true;
    try {
      const r = await fetch("/chat/send", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ uid, name, text, image: pending }),
      });
      const j = await r.json().catch(() => ({}));
      if (!r.ok) { toast(j.error || "Couldn't send that."); return; }
      mine.add(j.message.id);
      const existing = rendered.get(j.message.id);
      if (existing) { existing.classList.add("mine"); existing.querySelector(".pic")?.classList.remove("blur"); }
      else add(j.message, true);
      input.value = "";
      clearPending();
      scrollDown(true);
    } catch {
      toast("Couldn't send. Check your connection.");
    } finally {
      sendBtn.disabled = false;
      input.focus();
    }
  }
  $("chatForm").addEventListener("submit", send);

  /* ---------- pictures ---------- */
  function setPending(dataUrl) {
    pending = dataUrl;
    $("chatPreviewImg").src = dataUrl;
    $("chatPreview").hidden = false;
    if (!isOpen) setOpen(true);
    input.focus();
  }
  function clearPending() { pending = null; $("chatPreview").hidden = true; $("chatPreviewImg").removeAttribute("src"); }
  $("chatPreviewX").onclick = clearPending;

  function toDataUrl(source, w, h) {
    let max = 1280, q = 0.82, out = "";
    for (let i = 0; i < 6; i++) {
      const scale = Math.min(1, max / Math.max(w, h));
      const c = document.createElement("canvas");
      c.width = Math.max(1, Math.round(w * scale));
      c.height = Math.max(1, Math.round(h * scale));
      const ctx = c.getContext("2d");
      ctx.fillStyle = "#fff";
      ctx.fillRect(0, 0, c.width, c.height);
      ctx.drawImage(source, 0, 0, c.width, c.height);
      out = c.toDataURL("image/jpeg", q);
      if (out.length <= MAX_DATA_URL) return out;
      max *= 0.8;
      q = Math.max(0.5, q - 0.08);
    }
    return out.length <= MAX_DATA_URL ? out : null;
  }
  const readAsDataUrl = (blob) => new Promise((ok, fail) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = fail; r.readAsDataURL(blob); });
  async function useFile(file) {
    if (!file || !/^image\//.test(file.type)) return toast("That isn't a picture.");
    try {
      if (file.type === "image/gif" && file.size < MAX_DATA_URL * 0.7) return setPending(await readAsDataUrl(file));
      const url = URL.createObjectURL(file);
      const img = new Image();
      img.src = url;
      await img.decode();
      const data = toDataUrl(img, img.naturalWidth, img.naturalHeight);
      URL.revokeObjectURL(url);
      if (!data) return toast("That picture is too big.");
      setPending(data);
    } catch { toast("Couldn't open that picture."); }
  }
  $("chatImg").onclick = () => $("chatFile").click();
  $("chatFile").addEventListener("change", (e) => { useFile(e.target.files[0]); e.target.value = ""; });
  input.addEventListener("paste", (e) => {
    const item = [...(e.clipboardData?.items || [])].find((i) => i.type.startsWith("image/"));
    if (item) { e.preventDefault(); useFile(item.getAsFile()); }
  });
  panel.addEventListener("dragover", (e) => { if ([...e.dataTransfer.types].includes("Files")) e.preventDefault(); });
  panel.addEventListener("drop", (e) => {
    const f = [...(e.dataTransfer?.files || [])].find((x) => x.type.startsWith("image/"));
    if (f) { e.preventDefault(); useFile(f); }
  });
  $("chatShot").onclick = async () => {
    if (!navigator.mediaDevices?.getDisplayMedia) return toast("Screenshots aren't supported in this browser.");
    let media;
    try {
      media = await navigator.mediaDevices.getDisplayMedia({ video: true, audio: false });
      const v = document.createElement("video");
      v.muted = true;
      v.srcObject = media;
      await v.play();
      await new Promise((r) => setTimeout(r, 300));
      const data = toDataUrl(v, v.videoWidth, v.videoHeight);
      if (!data) return toast("That screenshot is too big.");
      setPending(data);
    } catch (e) {
      if (e && e.name !== "NotAllowedError" && e.name !== "AbortError") toast("Couldn't take a screenshot.");
    } finally { media?.getTracks().forEach((t) => t.stop()); }
  };

  /* ---------- camera ---------- */
  const camDlg = $("camDlg"), video = $("camVideo");
  let camStream = null, facing = "user";
  function stopCam() { camStream?.getTracks().forEach((t) => t.stop()); camStream = null; video.srcObject = null; }
  async function startCam() {
    stopCam();
    try {
      camStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: facing }, audio: false });
      video.srcObject = camStream;
      video.classList.toggle("back", facing !== "user");
      await video.play();
      return true;
    } catch (e) {
      toast(e && e.name === "NotAllowedError" ? "Camera access is blocked. Allow it in your browser's site settings." : "No camera was found.");
      return false;
    }
  }
  $("chatCam").onclick = async () => {
    if (!navigator.mediaDevices?.getUserMedia) return toast("The camera isn't supported in this browser.");
    camDlg.showModal();
    if (!(await startCam())) camDlg.close();
  };
  $("camFlip").onclick = () => { facing = facing === "user" ? "environment" : "user"; startCam(); };
  $("camSnap").onclick = () => {
    if (!video.videoWidth) return;
    const data = toDataUrl(video, video.videoWidth, video.videoHeight);
    camDlg.close();
    if (!data) return toast("That photo is too big.");
    setPending(data);
  };
  camDlg.addEventListener("close", stopCam);

  /* ---------- blur and moderation ---------- */
  function paintBlur() { $("blurSeg").querySelectorAll("button").forEach((b) => b.setAttribute("aria-checked", String(b.dataset.v === (blur ? "on" : "off")))); }
  $("blurSeg").querySelectorAll("button").forEach((b) => {
    b.onclick = () => {
      blur = b.dataset.v === "on";
      store.set("chatBlur", blur);
      paintBlur();
      rendered.forEach((el) => {
        const pic = el.querySelector(".pic");
        if (pic && !el.classList.contains("mine")) pic.classList.toggle("blur", blur);
      });
    };
  });
  async function admin(action, id) {
    try {
      const r = await fetch("/chat/admin", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ key: modKey, action, id }) });
      const j = await r.json().catch(() => ({}));
      if (!r.ok) { toast(j.error || "That didn't work."); return false; }
      if (action === "ban") toast("Banned. Their messages were removed.");
      poll();
      return true;
    } catch { toast("Couldn't reach the server."); return false; }
  }
  function redraw() { resetLog(); firstLoad = true; poll(); }
  function paintMod() { $("chatClear").hidden = !modKey; $("modLogin").textContent = modKey ? "Log out" : "Log in"; }
  $("modLogin").onclick = async () => {
    if (modKey) {
      modKey = "";
      try { sessionStorage.removeItem("wiap:modKey"); } catch {}
      paintMod();
      redraw();
      return toast("Logged out of moderation.");
    }
    const key = $("modKey").value;
    if (!key) return toast("Enter the moderator key.");
    modKey = key;
    if (await admin("check")) {
      try { sessionStorage.setItem("wiap:modKey", key); } catch {}
      $("modKey").value = "";
      toast("You're a moderator now. Hover a message to delete it or ban its sender.");
      paintMod();
      redraw();
    } else modKey = "";
  };
  $("chatClear").onclick = (e) => {
    const b = e.currentTarget;
    if (!b.dataset.armed) {
      b.dataset.armed = "1";
      b.textContent = "Click to confirm";
      setTimeout(() => { delete b.dataset.armed; b.textContent = "Clear chat"; }, 3000);
      return;
    }
    admin("clear");
  };

  /* ---------- start ---------- */
  paintName();
  paintBlur();
  paintMod();
  paintMini();
  setOnline(0);
  poll().then(schedulePoll);
  connectWS();
})();
WIAP_END_OF_FILE
cat > public/ai.js <<'WIAP_END_OF_FILE'
"use strict";
// Verity AI: chat with Claude, ChatGPT or Gemini through this server, over a black page with fat yellow rain.
(() => {
  const $ = (id) => document.getElementById(id);
  const { toast, store, uid } = window.WIAP;
  const LABELS = { claude: "Claude", chatgpt: "ChatGPT", gemini: "Gemini" };
  const logEl = $("aiLog"), input = $("aiInput"), sendBtn = $("aiSend");

  let provider = store.get("aiProvider", "claude");
  if (!LABELS[provider]) provider = "claude";
  let convo = store.get("aiChat", []);
  if (!Array.isArray(convo)) convo = [];
  convo = convo.filter((m) => m && (m.role === "user" || m.role === "assistant") && typeof m.content === "string").slice(-40);
  let status = {}, busy = null;

  /* ---------- rain ---------- */
  const canvas = $("rain"), ctx = canvas.getContext("2d");
  const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
  let drops = [], splashes = [], raf = 0, W = 0, H = 0, dpr = 1;
  function resize() {
    dpr = Math.min(1.5, window.devicePixelRatio || 1);
    W = canvas.clientWidth; H = canvas.clientHeight;
    canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const n = Math.round(Math.min(140, W / (reduce ? 40 : 13)));
    drops = Array.from({ length: n }, () => newDrop(true));
  }
  function newDrop(anywhere) {
    const z = Math.random();
    return {
      x: Math.random() * W, y: anywhere ? Math.random() * H : -Math.random() * 200 - 40,
      w: 2.5 + z * 5.5, len: 26 + z * 70, v: (reduce ? 1.2 : 7) + z * (reduce ? 1 : 12), a: 0.25 + z * 0.65,
    };
  }
  function frame() {
    ctx.clearRect(0, 0, W, H);
    ctx.lineCap = "round";
    for (const d of drops) {
      ctx.strokeStyle = `rgba(250, 204, 21, ${d.a * 0.22})`;
      ctx.lineWidth = d.w * 2.6;
      ctx.beginPath(); ctx.moveTo(d.x, d.y); ctx.lineTo(d.x - d.len * 0.06, d.y + d.len); ctx.stroke();
      ctx.strokeStyle = `rgba(253, 224, 71, ${d.a})`;
      ctx.lineWidth = d.w;
      ctx.beginPath(); ctx.moveTo(d.x, d.y); ctx.lineTo(d.x - d.len * 0.06, d.y + d.len); ctx.stroke();
      d.y += d.v; d.x -= d.v * 0.06;
      if (d.y > H) {
        if (!reduce && d.w > 4.5 && splashes.length < 60) splashes.push({ x: d.x, y: H - 2, r: 2, a: d.a });
        Object.assign(d, newDrop(false));
      }
    }
    for (let i = splashes.length - 1; i >= 0; i--) {
      const s = splashes[i];
      ctx.strokeStyle = `rgba(250, 204, 21, ${s.a})`;
      ctx.lineWidth = 2;
      ctx.beginPath(); ctx.ellipse(s.x, s.y, s.r, s.r * 0.3, 0, Math.PI, 2 * Math.PI); ctx.stroke();
      s.r += 1.4; s.a -= 0.04;
      if (s.a <= 0) splashes.splice(i, 1);
    }
    raf = requestAnimationFrame(frame);
  }
  function startRain() { if (raf) return; resize(); raf = requestAnimationFrame(frame); }
  function stopRain() { cancelAnimationFrame(raf); raf = 0; }
  window.addEventListener("resize", () => { if (raf) resize(); });
  window.addEventListener("wiap:view", (e) => {
    if (e.detail === "ai") { startRain(); refreshStatus(); setTimeout(() => input.focus(), 0); scrollDown(); }
    else stopRain();
  });
  document.addEventListener("visibilitychange", () => { if (document.hidden) stopRain(); else if (document.body.dataset.view === "ai") startRain(); });

  /* ---------- markdown-lite (escaped first, so it's safe) ---------- */
  const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  function inline(s) {
    return esc(s)
      .replace(/`([^`\n]+)`/g, "<code>$1</code>")
      .replace(/\*\*([^*\n]+)\*\*/g, "<strong>$1</strong>")
      .replace(/(^|[\s(])\*([^*\n]+)\*/g, "$1<em>$2</em>")
      .replace(/\[([^\]\n]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="#" data-url="$2">$1</a>');
  }
  function render(md) {
    const out = [];
    const parts = md.split(/```/);
    parts.forEach((part, i) => {
      if (i % 2) {
        const nl = part.indexOf("\n");
        const code = nl >= 0 ? part.slice(nl + 1) : part;
        out.push("<pre><code>" + esc(code.replace(/\n$/, "")) + "</code></pre>");
        return;
      }
      for (const block of part.split(/\n{2,}/)) {
        const lines = block.split("\n").filter((l) => l.trim());
        if (!lines.length) continue;
        if (lines.every((l) => /^\s*[-*•]\s+/.test(l))) out.push("<ul>" + lines.map((l) => "<li>" + inline(l.replace(/^\s*[-*•]\s+/, "")) + "</li>").join("") + "</ul>");
        else if (lines.every((l) => /^\s*\d+[.)]\s+/.test(l))) out.push("<ol>" + lines.map((l) => "<li>" + inline(l.replace(/^\s*\d+[.)]\s+/, "")) + "</li>").join("") + "</ol>");
        else if (/^#{1,4}\s/.test(lines[0]) && lines.length === 1) out.push("<p><strong>" + inline(lines[0].replace(/^#{1,4}\s/, "")) + "</strong></p>");
        else out.push("<p>" + lines.map(inline).join("<br>") + "</p>");
      }
    });
    return out.join("");
  }
  logEl.addEventListener("click", (e) => {
    const a = e.target.closest("a[data-url]");
    if (a) { e.preventDefault(); window.WIAP.open(a.dataset.url); }
  });

  /* ---------- conversation ---------- */
  const scrollDown = () => { logEl.scrollTop = logEl.scrollHeight; };
  function save() { store.set("aiChat", convo.slice(-40)); }
  function bubble(m) {
    const wrap = document.createElement("div");
    wrap.className = "ai-msg " + (m.role === "user" ? "user" : "bot");
    const who = document.createElement("span");
    who.className = "who";
    who.textContent = m.role === "user" ? "You" : "Verity · " + (LABELS[m.provider] || "AI");
    const b = document.createElement("div");
    b.className = "ai-bubble" + (m.error ? " err" : "");
    if (m.role === "user" || m.error) b.textContent = m.content;
    else b.innerHTML = render(m.content);
    wrap.append(who, b);
    if (m.role === "assistant" && !m.error) {
      const tools = document.createElement("div");
      tools.className = "ai-tools";
      const copy = document.createElement("button");
      copy.type = "button";
      copy.innerHTML = '<svg class="ic"><use href="#i-copy"/></svg>Copy';
      copy.onclick = async () => { try { await navigator.clipboard.writeText(m.content); toast("Copied"); } catch { toast("Couldn't copy."); } };
      tools.appendChild(copy);
      wrap.appendChild(tools);
    }
    return { wrap, b };
  }
  function renderAll() {
    logEl.querySelectorAll(".ai-msg").forEach((x) => x.remove());
    $("aiEmpty").hidden = convo.length > 0;
    convo.forEach((m) => logEl.appendChild(bubble(m).wrap));
    scrollDown();
  }

  function setProvider(v) {
    provider = v;
    store.set("aiProvider", v);
    $("aiModels").querySelectorAll("button").forEach((b) => b.setAttribute("aria-checked", String(b.dataset.v === v)));
    $("aiWidgetModel").textContent = LABELS[v];
    paintHint();
  }
  function paintHint() {
    const s = status[provider];
    $("aiEmptyHint").textContent = !s ? "Pick a model above, then ask anything."
      : s.ready ? `You're talking to ${LABELS[provider]}. Ask anything.`
      : `${LABELS[provider]} isn't set up on this server yet. The owner adds an API key in the .ai-keys.json file.`;
  }
  $("aiModels").querySelectorAll("button").forEach((b) => (b.onclick = () => setProvider(b.dataset.v)));
  async function refreshStatus() {
    try {
      const j = await (await fetch("/ai/status", { cache: "no-store" })).json();
      status = j.providers || {};
      $("aiModels").querySelectorAll("button").forEach((b) => {
        const s = status[b.dataset.v];
        b.querySelector("i").className = s && s.ready ? "ready" : "";
        b.title = s ? (s.ready ? `${LABELS[b.dataset.v]} (${s.model})` : `${LABELS[b.dataset.v]} isn't set up yet`) : "";
      });
      paintHint();
    } catch {}
  }

  function setBusy(ctl) {
    busy = ctl;
    sendBtn.classList.toggle("stop", !!ctl);
    sendBtn.innerHTML = ctl ? '<svg class="ic"><use href="#i-stop"/></svg>' : '<svg class="ic"><use href="#i-send"/></svg>';
    sendBtn.setAttribute("aria-label", ctl ? "Stop" : "Send");
  }

  async function ask(text) {
    text = String(text || "").trim();
    if (!text || busy) return;
    $("aiEmpty").hidden = true;
    const userMsg = { role: "user", content: text };
    convo.push(userMsg);
    logEl.appendChild(bubble(userMsg).wrap);
    const botMsg = { role: "assistant", content: "", provider };
    const view = bubble(botMsg);
    view.b.classList.add("typing");
    logEl.appendChild(view.wrap);
    view.wrap.querySelector(".ai-tools").hidden = true;
    scrollDown();
    save();

    const ctl = new AbortController();
    setBusy(ctl);
    const history = convo.filter((m) => !m.error).map((m) => ({ role: m.role, content: m.content }));
    try {
      const r = await fetch("/ai/chat", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ provider, uid, messages: history }),
        signal: ctl.signal,
      });
      if (!r.ok) {
        const j = await r.json().catch(() => ({}));
        throw new Error(j.error || "Verity couldn't answer right now.");
      }
      const reader = r.body.getReader();
      const dec = new TextDecoder();
      let pendingPaint = false;
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        botMsg.content += dec.decode(value, { stream: true });
        if (!pendingPaint) {
          pendingPaint = true;
          requestAnimationFrame(() => { pendingPaint = false; view.b.innerHTML = render(botMsg.content); scrollDown(); });
        }
      }
      if (!botMsg.content.trim()) throw new Error("Verity didn't send anything back. Try again.");
      convo.push(botMsg);
    } catch (e) {
      if (e.name === "AbortError") {
        if (botMsg.content.trim()) convo.push(botMsg);
      } else {
        botMsg.error = true;
        botMsg.content = e.message || "Something went wrong.";
        convo.push(botMsg);
      }
    } finally {
      setBusy(null);
      save();
      const fresh = bubble(botMsg).wrap;
      view.wrap.replaceWith(fresh);
      scrollDown();
      input.focus();
    }
  }

  $("aiForm").addEventListener("submit", (e) => {
    e.preventDefault();
    if (busy) { busy.abort(); return; }
    const t = input.value;
    input.value = "";
    autosize();
    ask(t);
  });
  input.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); $("aiForm").requestSubmit(); }
  });
  function autosize() { input.style.height = "auto"; input.style.height = Math.min(input.scrollHeight, 176) + "px"; }
  input.addEventListener("input", autosize);
  $("aiSuggest").querySelectorAll("button").forEach((b) => (b.onclick = () => ask(b.textContent)));
  $("aiNew").onclick = () => { if (busy) busy.abort(); convo = []; save(); renderAll(); input.focus(); };
  $("clearAI").onclick = () => { convo = []; save(); renderAll(); toast("Verity chats cleared"); };
  $("miniAsk").addEventListener("submit", (e) => {
    e.preventDefault();
    const t = $("miniAskInput").value;
    $("miniAskInput").value = "";
    window.WIAP.setView("ai");
    ask(t);
  });

  setProvider(provider);
  renderAll();
  refreshStatus();
})();
WIAP_END_OF_FILE
cat > public/games.js <<'WIAP_END_OF_FILE'
"use strict";
// Games: a launcher. Each game opens from its official site, through the proxy, in a tab.
(() => {
  const $ = (id) => document.getElementById(id);
  const { store, toast, gradientFor } = window.WIAP;

  const GAMES = [
    { name: "Super Liquid Soccer", url: "https://poki.com/en/g/super-liquid-soccer", cat: "Sports", by: "Punyrobot", featured: true },
    { name: "Retro Bowl", url: "https://poki.com/en/g/retro-bowl", cat: "Sports", by: "New Star Games", featured: true },
    { name: "Basketball Stars", url: "https://poki.com/en/g/basketball-stars", cat: "Sports", by: "Madpuffers" },
    { name: "Football Legends", url: "https://poki.com/en/g/football-legends", cat: "Sports", by: "Madpuffers" },
    { name: "Subway Surfers", url: "https://poki.com/en/g/subway-surfers", cat: "Action", by: "SYBO", featured: true },
    { name: "Temple Run 2", url: "https://poki.com/en/g/temple-run-2", cat: "Action", by: "Imangi Studios" },
    { name: "Stickman Hook", url: "https://poki.com/en/g/stickman-hook", cat: "Action", by: "Madbox" },
    { name: "Moto X3M", url: "https://poki.com/en/g/moto-x3m", cat: "Racing", by: "MadPuffers", featured: true },
    { name: "Drive Mad", url: "https://poki.com/en/g/drive-mad", cat: "Racing", by: "Fancade" },
    { name: "Smash Karts", url: "https://smashkarts.io/", cat: "Racing", by: "Tall Team" },
    { name: "Krunker", url: "https://krunker.io/", cat: "Shooter", by: "Yendis" },
    { name: "Shell Shockers", url: "https://shellshock.io/", cat: "Shooter", by: "Blue Wizard Digital" },
    { name: "Bloxd.io", url: "https://bloxd.io/", cat: "Multiplayer", by: "Bloxd" },
    { name: "Slither.io", url: "https://slither.io/", cat: "Multiplayer", by: "Lowtech Studios" },
    { name: "Agar.io", url: "https://agar.io/", cat: "Multiplayer", by: "Miniclip" },
    { name: "Paper.io 2", url: "https://paper-io.com/", cat: "Multiplayer", by: "Voodoo" },
    { name: "2048", url: "https://play2048.co/", cat: "Puzzle", by: "Gabriele Cirulli" },
    { name: "Little Alchemy 2", url: "https://littlealchemy2.com/", cat: "Puzzle", by: "Recloak" },
    { name: "Wordle", url: "https://www.nytimes.com/games/wordle/index.html", cat: "Puzzle", by: "The New York Times" },
    { name: "Tetris", url: "https://tetris.com/play-tetris", cat: "Classic", by: "The Tetris Company" },
    { name: "Lichess", url: "https://lichess.org/", cat: "Classic", by: "Lichess" },
    { name: "Chess.com", url: "https://www.chess.com/play/online", cat: "Classic", by: "Chess.com" },
    { name: "Poki", url: "https://poki.com/", cat: "Portals", by: "Thousands of free games" },
    { name: "CrazyGames", url: "https://www.crazygames.com/", cat: "Portals", by: "Thousands of free games" },
  ];
  const CATS = ["All", "Sports", "Action", "Racing", "Shooter", "Multiplayer", "Puzzle", "Classic", "Portals", "Your games"];
  let custom = store.get("games", []);
  if (!Array.isArray(custom)) custom = [];
  custom = custom.filter((g) => g && typeof g.name === "string" && /^https?:\/\//.test(g.url));
  let cat = "All", query = "";

  function art(g) {
    const d = document.createElement("div");
    d.className = "game-art";
    d.style.background = gradientFor(g.name + g.cat);
    const b = document.createElement("b");
    b.textContent = g.name.replace(/[^A-Za-z0-9 ]/g, "").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase() || "?";
    d.appendChild(b);
    return d;
  }
  function card(g, isCustom) {
    const c = document.createElement("button");
    c.type = "button";
    c.className = "game-card";
    c.title = "Play " + g.name;
    c.appendChild(art(g));
    if (g.featured) { const s = document.createElement("span"); s.className = "badge"; s.textContent = "Featured"; c.appendChild(s); }
    const info = document.createElement("div");
    info.className = "game-info";
    const strong = document.createElement("strong");
    strong.textContent = g.name;
    const small = document.createElement("small");
    small.textContent = (isCustom ? "Your game" : g.cat) + (g.by ? " · " + g.by : "");
    info.append(strong, small);
    c.appendChild(info);
    if (isCustom) {
      const x = document.createElement("span");
      x.className = "x";
      x.setAttribute("role", "button");
      x.setAttribute("aria-label", "Remove " + g.name);
      x.innerHTML = '<svg class="ic"><use href="#i-close"/></svg>';
      x.onclick = (e) => {
        e.stopPropagation();
        custom = custom.filter((y) => y !== g);
        store.set("games", custom);
        draw();
        toast("Removed " + g.name);
      };
      c.appendChild(x);
    }
    c.onclick = () => window.WIAP.open(g.url);
    return c;
  }
  function draw() {
    const q = query.trim().toLowerCase();
    const list = [...custom.map((g) => [g, true]), ...GAMES.map((g) => [g, false])]
      .filter(([g, mine]) => (cat === "All" || (cat === "Your games" ? mine : g.cat === cat)))
      .filter(([g]) => !q || (g.name + " " + (g.cat || "") + " " + (g.by || "")).toLowerCase().includes(q));
    const nodes = list.map(([g, mine]) => card(g, mine));
    if (!q && (cat === "All" || cat === "Your games")) {
      const add = document.createElement("button");
      add.type = "button";
      add.className = "game-card add";
      add.innerHTML = '<svg class="ic"><use href="#i-plus"/></svg><span>Add a game</span>';
      add.onclick = () => window.WIAP.openAdd("game");
      nodes.push(add);
    }
    if (!nodes.length) {
      const p = document.createElement("p");
      p.className = "faint";
      p.textContent = "No games match that. Try another search.";
      nodes.push(p);
    }
    $("gameGrid").replaceChildren(...nodes);
  }
  $("gameCats").replaceChildren(...CATS.map((c) => {
    const b = document.createElement("button");
    b.type = "button";
    b.textContent = c;
    b.setAttribute("aria-pressed", String(c === cat));
    b.onclick = () => { cat = c; $("gameCats").querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x.textContent === c))); draw(); };
    return b;
  }));
  $("gameSearch").addEventListener("input", (e) => { query = e.target.value; draw(); });
  window.addEventListener("wiap:addgame", (e) => {
    custom.unshift({ name: e.detail.name.slice(0, 40), url: e.detail.url, cat: "Your games" });
    store.set("games", custom.slice(0, 60));
    draw();
    toast("Added " + e.detail.name);
  });

  // Home widget: four featured games
  $("miniGames").replaceChildren(...GAMES.filter((g) => g.featured).slice(0, 4).map((g) => {
    const b = document.createElement("button");
    b.type = "button";
    b.style.background = gradientFor(g.name + g.cat);
    b.textContent = g.name;
    b.title = "Play " + g.name;
    b.onclick = () => window.WIAP.open(g.url);
    return b;
  }));
  draw();
})();
WIAP_END_OF_FILE
cat > public/sw.js <<'WIAP_END_OF_FILE'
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
WIAP_END_OF_FILE
cat > public/uv-sw.js <<'WIAP_END_OF_FILE'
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
WIAP_END_OF_FILE
cat > public/uv-config.js <<'WIAP_END_OF_FILE'
self.__uv$config = {
  prefix: "/service/",
  encodeUrl: Ultraviolet.codec.xor.encode,
  decodeUrl: Ultraviolet.codec.xor.decode,
  handler: "/uv/uv.handler.js",
  client: "/uv/uv.client.js",
  bundle: "/uv/uv.bundle.js",
  config: "/uv-config.js",
  sw: "/uv/uv.sw.js",
};
WIAP_END_OF_FILE
cat > public/404.html <<'WIAP_END_OF_FILE'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="wiap-404" content="1">
<title>Page not found</title><link rel="stylesheet" href="/style.css"></head>
<body class="plain"><main class="center"><h1>Page not found</h1><p>That address doesn't exist here.</p><a class="btn" href="/">Back to start</a></main></body></html>
WIAP_END_OF_FILE
base64 -d > public/logo.png <<'WIAP_END_OF_FILE'
iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAMAAABrrFhUAAAWfmNhQlgAABZ+anVtYgAAAB5qdW1k
YzJwYQARABCAAACqADibcQNjMnBhAAAAFlhqdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3Vy
bjpjMnBhOmRlNzVlOTU1LTE2ZDYtNGNkMS04MTQ3LTYwZjFkZWVhMWExNgAAAAOTanVtYgAAAClq
dW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAuGp1bWIAAABEanVtZGNib3IA
EQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNonH2ThEfSqOptBjXPO+mzAQAA
AGxjYm9yo2lkYzpmb3JtYXRpaW1hZ2UvcG5namluc3RhbmNlSUR4LHhtcDppaWQ6NjM0YjYxZTEt
MjRjYi00ZjJmLTk1YWMtZThlYjEwYzdhNTVibHJlbGF0aW9uc2hpcGhwYXJlbnRPZgAAAeJqdW1i
AAAAQWp1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuYWN0aW9ucy52MgAAAAAYYzJzaCfB5TPv7XvC
kZMcZKd1b54AAAGZY2JvcqJnYWN0aW9uc4KiZmFjdGlvbmtjMnBhLm9wZW5lZGpwYXJhbWV0ZXJz
oWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdy
ZWRpZW50LnYzZGhhc2hYIIZx23Dd3xW+de5dYwNHBkx4eoi/yQd/swU7ADDfEZ8MpGZhY3Rpb254
HWNvbS5hbnRocm9waWMuY2xhdWRlLnByb3ZpZGVkanBhcmFtZXRlcnOheB9jb20uYW50aHJvcGlj
Lm9yaWdpbi1jb25maWRlbmNlZ3Vua25vd25rZGVzY3JpcHRpb254ZkNsYXVkZSBwcm92aWRlZCB0
aGlzIGZpbGUgYXQgdGhlIHJlcXVlc3Qgb2YgYSB1c2VyIGFuZCBtYXkgaGF2ZSBjcmVhdGVkIG9y
IG1vZGlmaWVkIHRoZSBmaWxlIGNvbnRlbnRzLm1zb2Z0d2FyZUFnZW50oWRuYW1lZkNsYXVkZXJh
bGxBY3Rpb25zSW5jbHVkZWT1AAAAyGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5o
YXNoLmRhdGEAAAAAGGMyc2g++gNhVFXlAryc6aUtopCVAAAAgGNib3KlY2FsZ2ZzaGEyNTZjcGFk
TQAAAAAAAAAAAAAAAABkaGFzaFgg+S5cC03+EdTW0+PWFVdhFvsIwnpgkZQZoL106t95TLVkbmFt
ZW5qdW1iZiBtYW5pZmVzdGpleGNsdXNpb25zgaJlc3RhcnQYIWZsZW5ndGgZFooAAAI+anVtYgAA
ACdqdW1kYzJjbAARABCAAACqADibcQNjMnBhLmNsYWltLnYyAAAAAg9jYm9ypWNhbGdmc2hhMjU2
aXNpZ25hdHVyZXhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTpkZTc1ZTk1NS0xNmQ2LTRjZDEt
ODE0Ny02MGYxZGVlYTFhMTYvYzJwYS5zaWduYXR1cmVqaW5zdGFuY2VJRHgseG1wOmlpZDozYzZi
NmQ2Mi1mOTQyLTQ5OTUtYmY3My05MmIzNzhiYjk3ZjByY3JlYXRlZF9hc3NlcnRpb25zg6JjdXJs
eC1zZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNkaGFzaFgghnHb
cN3fFb517l1jA0cGTHh6iL/JB3+zBTsAMN8RnwyiY3VybHgqc2VsZiNqdW1iZj1jMnBhLmFzc2Vy
dGlvbnMvYzJwYS5hY3Rpb25zLnYyZGhhc2hYILIR4gOe5uszh9q9fTL8PK/aT20Jp8//ZSz5XJUG
tzibomN1cmx4KXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhZGhhc2hY
ICMZ7IkyhzfhENlb5lTrHd5Qb2nupaT6VZqUV5O2sTzBdGNsYWltX2dlbmVyYXRvcl9pbmZvo2Ru
YW1lb0FudGhyb3BpYyBGaWxlc2d2ZXJzaW9uZTEuMC4wa3NwZWNWZXJzaW9uZTIuNC4wAAAQOGp1
bWIAAAAoanVtZGMyY3MAEQAQgAAAqgA4m3EDYzJwYS5zaWduYXR1cmUAAAAQCGNib3LShFkCEqIB
JhghWQIKMIICBjCCAY2gAwIBAgIUQOWgCu7COdC+uIP6BkIFPWdVEwAwCgYIKoZIzj0EAwMwSTEX
MBUGA1UEChMOQW50aHJvcGljLCBQQkMxLjAsBgNVBAMTJUFudGhyb3BpYyBDb250ZW50IENyZWRl
bnRpYWxzIFJvb3QgQ0EwHhcNMjYwODA3MTg0MzU2WhcNMjgwODA2MTk0MzU2WjBEMRcwFQYDVQQK
Ew5BbnRocm9waWMsIFBCQzEpMCcGA1UEAxMgQW50aHJvcGljIENsYXVkZSBDb250ZW50IFNpZ25p
bmcwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAASYegpry1AYBRTVNL1CpTlbROnY3dey+UrsF9C3
phYrATN3ZHf93Mo8RQN0KOUuOn19P4oWNFWe5n2/She9N7eTo1gwVjAOBgNVHQ8BAf8EBAMCB4Aw
FQYDVR0lBA4wDAYKKwYBBAGD6F4CATAMBgNVHRMBAf8EAjAAMB8GA1UdIwQYMBaAFM5R4gSBTmRb
I/jjxM+aPpzB11zCMAoGCCqGSM49BAMDA2cAMGQCMDFzHRSeAXrSy1WOzkbhPZ6Km2wGTmZ/2gK1
8k8BQGXyqz88Rdrz6CTX9flAnYNVxgIwcF9c3fVhqmJKpi+UhasNUMko69cyX6STPfta3Q8EjyzD
jzoyrol46FP6VFHhvUcJoWNwYWRZDZ4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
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
WIAP_END_OF_FILE
base64 -d > public/secret.jpg <<'WIAP_END_OF_FILE'
/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAcFBQYFBAcGBgYIBwcICxILCwoKCxYPEA0SGhYbGhkW
GRgcICgiHB4mHhgZIzAkJiorLS4tGyIyNTEsNSgsLSz/2wBDAQcICAsJCxULCxUsHRkdLCwsLCws
LCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCz/wAARCAIOA1ADASIA
AhEBAxEB/8QAGgABAQEBAQEBAAAAAAAAAAAAAAEEAwIFB//EAC0QAQACAQEGBAcBAQEBAAAAAAAB
AgMRBBITITFRQVJxkRQiMjNhgaFCYiOx/8QAGQEBAQEBAQEAAAAAAAAAAAAAAAEDAgQF/8QAJREB
AQACAQQDAQADAQEAAAAAAAECERIDITFREyJBMjNCYUMj/9oADAMBAAIRAxEAPwD8AFR9B5QBAAAA
FAANEUQQBQRUQAAAAAAAAAAEURURQARQEVNAAAAAAAAAAEAAABBBUABAAAAAAAAAAAAAEVABUFAA
AAAAAEAAAAAAAAAAAEAAAAAAAAAAAAAAAAAABpRRs4QXREAAAAUAACZiI1mdIcbbVjjprb0c3KTy
slvh1Gads7U/qfFz5P65+TFeFak0Z/i+9P69RtVJ6xMLzxv6ca7DzW9L/TaJelcgCgAAAAAAACCo
igAAAIGgAAAigAigAAAIACAACAAIqAAAAAAAAAAAAaAgqAACgAAAACAAAAAAAAAAAACCoAAAAAAA
AAAAAAAAADSA2cCKgACAAA4ZNqrXlX5p/jlnz787tZ+X/wCvGLBbLzjlHdhl1LbrFrMf2vN8l8k/
NOv4e6bNkvGv0x+WrHgpj6RrPeXQnS33yLn6Zo2Pvf8Ah8JHnn2aUd/Hj6c8qzfCf9/x4nZbx0mJ
bBPjxOdfOtW2O3OJiWnZ8trzNbc9PF3tEWjSYiY/KVrWsfLEQk6dxvarctxQGrgAAAAAAAARURQA
AABFTQAAAAEUAAAAEABAAATRUARQEAFABAAAAAAAAEF0QAVBQAAAAAABAAAAAAAAAAAABAAAAAAA
AAAAAAAAAaQGzgRQEAQGfasmlYpHWerQ+dkvv5Jt3ZdXLU07wm69YMPFtz+mOrfEREaRGkQ8YacP
FEePWXtcMeMMrugDRyGgAgCCCiiAIAAAAAAAACKIqBoAAAAAgAAAAAAAAAACAAgIoCaIpIIKgo88
Su9pvRqmW+5Xl1llZ5Z67Oscdto847b2OJemk7uAAAAAABFNAQCZisazOkCg5fERr9PJ1iYmImOk
pMpfC2WACoAAAAAIAAAAAAAAAACCggAAAAAAAAAAAAANIDZwAAgqIOW033MM955MuCm/miPCOcu2
2T9EeqbHH1z+nny+2ems7Y7agHoZAAoABoiogAKJoKiAAAAAAAAAAAipoiglpitZmekOWPaIvfd0
016ObZOy6tdgHSJoKgAAAAAAAAACAAgAAhKoAkzFYmZ8FZ89/wDEftMrqbdSbcrWm9te63pNNNfG
HvBTW29PSHvaI1pE9pY8d47rTffRs8645jtLqz7POl5jvDQ1wu4zyncAdOQAAAAAEZsuTftpHSHr
Nk1ndr0ecWPfnWejLLLldRpjNd68NOH7UOGX7ktGKNMVUwmsly8PQDZmAAAAAIAAAAAAAAAAAAIA
AAAAAAAAAAAADVoio2cAACKSDHtk/wDpWPw97HH/AJTP5ctr+9+nfZY/8P28+P8AkrW/w7AN2QAK
AAAAgCCSaKAgAAAAAAAAAACK8ZftW9GPFOmWvq23jWlvRhpyvX1YdTzGmHhvAbsxNFAQNAAAABAE
VQAAAQAEAEmYrEzPSAeMl9yuvjPRlrWb208ZXJeb218PB3w492us9ZY/3Wv8x7rWK1iI8HnNGuKz
o8ZPt29GtnZxPLPh+7VqZMc6ZK+rW46fh1n5AGjMAAAmdI1kBny5t75a9O/dMubf5R0/+mLFN51n
lVllly7RpJrvUx45vPaO7TpFa9ohYiIjSOUPGadMU/nk6k4xzbyrL9VvzLZEaREdmbFGuSPxzaXP
Tn66zv4ANXAAAAAAgAAAAAAAAAAAAAAgAAAAAAAAAAANRoDZwgAAAMO1/f8A077L9iPVy2yumSs9
4e9ktrSa9pefHt1K1v8ADQA3ZAAAAoACBoIBIKIGggAAAAAAAAAAk9JfPr9Uer6E9JfPj6oefq/j
XB9ABuzAQFRU0AAAAAAAAAAQAEBlz5N6d2OkOmfJuxux1lwx45yW08PFlnd/WNMZrvXTBj1nfnpH
RoIiIjSOg0xx1HFuxLc6z6KikY6/XHq2MXSW1l0/13mANXADxfLWn5nsW68pJt6taKxrM6M2TLN+
XSHm1rXtrLrjweN/Zjbc+0aSTHvXnFh3+c8o/wDrTEaRpANMcZi4t2OO0T9Mft2Zs865fROpey4+
XrZ46y7PGCumPXu6LhNQy8oA6QAAAAAAAQAAAAAAAAAAAAEUBAAAAAAAAAAagGzhBdEAABy2jHxM
XLrHOGLFknHki3u+kybVg0niVjlPVh1Mb/UaYX8rTW0WrFonWJVhwZ5xTpPOstnErw5vE6xEau8c
5lHOWNlcs+0bk7tfq79mWcuSZ137e6c737zaW+mGla6bsT+ZhjOXUrTtgxxnyx/uXuu13j6oizTO
DHP+Ic77JSfpmayvDOeKnLGvWPaKX5a7s9pdXz8mK2K2lmrZrzfFpPOYnR3hnbdVMsZJuOyKjRwA
AJooCAAAAPNr1p9Voh6ZMuG85ZmI1iXGVsnZ1jJfLrO1UjpEy8/F/wDH9eK7LeesxD18J/3/ABnv
qV1rE+L/AOP6vxceSfdPhP8Av+Hwn/f8P/ofRfiq6fTLNHKYd52WfNHs4Rzlnly/2d46/Gr4mn59
l+Ix9/44/DX/AAnw+TtHu75Z+nOsWmM2Of8AULF6T/qPdk4OSP8AMpw7x/i3sc8vRxnts36+aPcn
JTzV92Lcv5bey8O/kt7HyX0cJ7a+JTzR7pxKeaPdl4V/JPscO/ln2Pky9HGe2viU89fdOJTzQy8O
/ln2OFfyyfJl6OM9tkTExrHRXPFSaY9J6ujaeGdAFABAeb3ilJmVmdI1ZMuScltfCOjjPLjHWM28
8737zLXjpGOmnu8YMe7G9PWejs5wx13q5X8EUaOEDQBit9U+rZHSGTJGmS3q71zUikazz0Y4WS3b
XKbdCZisazOjhbaJn6Y0cpm1p56zLq9SfiTH263zzPKnL8uVa2vOkc3SmCZ525R2aK1isaRGkOZj
cu9NzHw8Y8UU59Z7vYNpNeHFuwAQY7TvXme8tOW27jn88mfFXeyRH7ZdTvZGmHabaqRu0iO0KGjV
mgAAAoAAAAAAAgAAAAAAAAAAAAIqAAAAAAAAA1ANnAioAAATGsADJm2WYmbU6dmeLTWJiJmNesPp
yybZFYmukc58Xn6mEneNccre1csE1jNE2nSIb4mJjWJ1h86uO14ma1mYhOdZ8Ylxhnxnh1ljyr6S
WtFKza06RD5/Ev57e6Ta1p5zMu/m9Rz8a5LzkyTaf024MfDxRE9Z5y5bPs8xMXvHpDSvTxv9Uyv5
BNFGzNAEBFFE0FRAAAAAAAABJ6S+fX6o9X0J6SwV+qPVh1fxph+t+gqNnAAAioCpoqagAAAAAAA8
3tFKzMoOW0X0rux1nq54Kb99Z6Q8TM3vr1mWvHTcpEePiwn3y20v1mnsBszAAEVAccuGbTvV6ucY
Lz4aftqRxcJbt3Mq412fzT7OtaVrHKNFHUxk8JbaAKgAIAA4bRbnFf2uz162/TnmnXLLvhjTFHuy
nfPbS9sXsBqzQAAAUAAAAAAAQAAAAAAAAAAAAAAQAAAAAAAGoBs4DQAQAAABh2qdc+naG58/POue
/qx638tMPLTstdMOveXbSJ6w8YI0wU9Ht3jNSOMvLzuU8tfZYrEdIiPRRdJsAVQADRFRAAUE0UQQ
AAAAAAAEnpLBX6o9W+eksFfqj1YdX8aYfr6CaKNnCAAAAJooCBoAAAAAkzERrPRky5OJbl0jo97R
k1ncjpHVMOLfnenpH9YZ25XjGmM1N172fHpG/P6d0VrMdTTi3YAIAAAAiLoAgAoAAAABPKJkRjtO
tpnvLZEaViOzHWNbRH5bGXT/AFpmANWZoimgIAKAAAAAAAIAAAAAAAAAAAAAAIKAgAAAAANQDZwA
AaIqAAAPm5eeW/rL6T5l+d7erDreI16b6GONMVY/EPSVjSsR+FaxlQBQAFAAEU0BAEAAE0FQAAAA
AAEnpLBX6o9W+07tJmfCGCka3rHeWHV8xph+voANnCAAAAAAIqaABoAOWbJuV5dZdWLJbfyTPh4M
88tR1jN1KVm9tIba1itYiOkPGGm5T8y6GGOpsyuwB25AAAEAABFQBFQUAAAAS/27eivOT7dvQvgZ
afcr6tjJj+5X1a2fT8OswBo4AAQAAAUAAAAAAAQAAAAAAAAAAAAAAQAAAAAGoBu4AEBFNAQAB8ue
UzD6j5+eu5mtH51YdadpWnTfQ6wjxgtv4Kz25OmjWXc24sQBUAAABQAEF0RAAUSTRk2jNNr7tZ0i
Ozvs82nDE2/TOZy3Tq46m3QB25AAAActpnTDP5cNnjXNH4jV22n7P7ctl+7+mGX9xpP5awG7NNBU
RQAAAAAE1DQBLfTPoxVjW8R3lueK4qVtvRHNnnjysdY3T2A0cgAACAAgAAAAiKAgAoAAl/t29FAZ
Mf3K+rWkUrWdYiIlXOGPGLldgDpyAAaAaAgAAAoAAAAAAAgAAAAAAAAAAAAIoCCoAADUKjdwAIAA
ILogDJttedbfprctppv4J7xzZ5zeNdY3VctitytX9tT5+z33M0T4Tyl9Bz0rvF1nO6C6I1ZgAAAo
AAiogOWfJuY+XWeUOrDmycTJr4RyhxnlqOsZupix8TJFfDxbtIiNI6OWzY9zHrPWzsnTx1Fzu6ga
DRwAAAA55sfEx6RPPq84MM45mbTGvTk7DnjN7Xd1oAdIJooioAAAAAAmigIAAAAAAAgAIAAAAIKg
IAKAAAAAAACAAAAILogAAoAAAAAAAgAAAAAAAAAAAAAAgqAAA1opo3cIAAAgIqAHUAfOzY5xZJr4
eDXs+aMlIrM/NH9es2KMtNOkx0lhmLYr9rQ81308t/jafePpI54c8Za6dLeMOujeWXvGVmkAVAAU
AANB5yZIx03p/SW6HHasm7XcjrPVwwY+Jfn9MdXiZnJfXrMy3YscY8cV8fF5598ttb9Zp7AehkIq
AAAAAAAAAAIqBoAAAAAIqABoAAAiiAoAACAAgAAJqqaAIqAACgAAAAAAAgAAioAAKAAAAAAAIAAA
AAAAAAAAAAAAGgIADYgN3CC6IAAgSaACAAOWbBGWNelo6S6iWSzVWXT5tq2xX0nWJhoxbX/nJ7tF
6VyV0tGrJl2W1Odfmj+vPccsLvFruZeWuJi0axOsK+bFrUnlM1l1jasseMT6w6nVn65vTv42jJG2
T40j3X4z/j+uvkxThWoZvjI8n9ebbZaY+WsR/T5MThWnJkrjrraf0wZMlst9Z/UJM2yX562tLXg2
fc+a/wBXbsytvUup4d6mPlNnw7sb1vqnp+Hc0G8kx7RnbsAVAAE0FQAAAAAAAABFRFAAAAAAE0UB
AAAAAAAEABAAAABNBUBABQAAAAAAAAAQNABAAABQAAAAAABAAAAAAAAAAAAAABBQGtFG7hEU0BAE
AADRFQAAABFebY6X+qsS5TsuKekTHpLujm4y+TdjPOx18LSnwf8A3/Gkc/Hj6XnWX4P/AL/ixsdf
G8z6Q0h8ePpedeaYqY/pj9vQO5NORFQAAAABFTQAAAAAAAABNFEVAAAAAAAATQVAEUAAAAQAEAAA
ABFQBFQAAUAAAAAAAEAAQXRAABQAAAAAABAAAAAAAAAAAAAAAABrAbuEABAEAABFQAAAeb5aY9N6
2mpGXHMa79fdNzwuq9Gjzxcfnr7pxcfnr7puGq9Dzxcfnr7nFx+evubiar0PHFx+evucXH56+5uL
qvY8cXH56+5xcfnr7m4ar2mjzxcfnr7nFx+evubhqvQ8cXH56+5xcfnr7puGq9jxxcfnr7nFx+ev
ubhqvY8cXH56+68XH56+5uGqo88Wnnr7nEp56+5uGq9DxxaeevuTmxx/uDcXVexynaMfm/iTtVO1
pc88fZxrsOHxVfLJ8VXyyc8fa8a7jh8VXyyfFV8spzx9nGu2g4fFV8snxVfLJzx9rxruOHxVfLJ8
VXyyc8fZxruOHxVfLJ8VXyyc8fZxruOHxVfLK/E07WOePs412TRy+Jp2k+Ix/n2OePtONdRy+Ix9
59l4+Pv/ABeU9mq6Dnx8fm/hxsfmOU9mq6DxxaeaDi080G4ar2PHEp5o9136z/qPc3E09Cax3UAA
BNFAQAEAFAAAAAAAAABA0AEAAAFAAAAAAAEAAAAAAAAAAAAAAGsBu4EVANEVEAAA0AEABm2nBa9t
+vPlpozcLJ5Lez6Qyy6Ut27mdnZ83hZPJb2XhZPJb2fRHPwz265187g5PJb2OFk8lvZ9FE+Ge0+S
vn8HJ5Lexwcnkt7PoC/DD5K+fwcnkt7HByeS3s+gHwxfkr5/ByeS3scHJ5Lez6AfDDnXz+Fk8lvY
4WTyW9n0NET4oc6wcLJ5Lexwsnkt7N4vww518/hZPJb2OFk8lvZ9AT4oc6+fwsnkt7HCv5Lez6CH
xQ51g4WTyT7Lwck/4luD4oc6xxs+SfCI/axst+9WsX4sU51l+Et5oX4SfPHs0i/HinOs3wk+ePZP
hJ80ezUHx4nOsvws+aPY+FnzQ1Jonx4ryrN8LPmg+FnzQ0h8eJyrN8LPmg+Ft5oaQ+PE5Vm+Ft5o
T4W/eGoPjxOVZfhr96p8Nf8AHu1h8eK86x/D3/HucDJ2j3a9BPjhzrJwMnl/qcHJ5WwPihzrHwcn
llOFfyy2h8UOdYuHfyz7JuX8s+zcJ8UObBNZjrEmsx0mW9NI7J8f/V5sW/bzT7rxbx/qWvdrP+Y9
k4dPLHscL7OU9M3FyeaTjZPM08Knlg4VPLBwy9nKembjZPMcbJ5v40cHH5YODTynDL2cp6Z+Nk83
8ONk7/x34OPy/wBODj8v9OOXs5YuPHv3/hx7949nbg4+39OBTt/Tjn7N4uPHv+Dj3/DrwKdv6cCn
afc45+zeLlx7/g49/wAOvAp2n3OBTtPucc/ZvFy49/wce/4deBTtPucCnafc45+zeLlOe/ePZ4m9
p62lp4FO39eopWvSsHDK+aco8YN6cfzfp0BrJqacU0RUEVAAAFAAAAAEAAAAAAAAAAAAAAGsBu4E
UBEU0QQAAAEF0QAAABFDQBEAAAFAAEVEABQAQE0UBAAAAAAAAAEVAAAAAAAAEVAAAAAAAAEABAAA
RU0BBQEAFAAAAAAAAAAABEVAAAUAAAAAAAQAAAAAAAAAAAAaw0G7gABAAQXREAABFQAAAAABFQLT
Wv1WiPUEABQABNFAQBAAAABNBUAAAAAAAARUDQAAAAAAAABAAAAAAAEABAAAABAAQVBQAAAAAAAA
AAHjLfcpM+M9C9u5rbnlyzFtKz08UjPMRzjWXOlZvaIdfh/+v4wlyveNLMZ2p8R/z/XumWt506S8
Ts//AF/HK1LVtppzXllPJqXw1iV13Y16q2ZgAAAACAAAAAAAAAAAADWEjdmACgIAj0miCAAGgAgA
AAACKw7XOuf0ho2adcFdWfa/vz6NGy/Yj9sMf7rTL+Y6gN2QAKAAgCAAAAAipIAAAAAAAACKiKAA
AAAAAAgAAAAAACAAgAAAAmgqAIqAACgAAAAAAADNntrfTwhotO7WZ7MkRNraeMyz6l/HeM/XfBTS
s27rbLWttJ1dIjSIiPBmzUmt5nwkv1nZJ9r3aPyM1ct6xpE8vy7Y8m/E8tJhcc5S46ewHbkAAAAA
AAQAAAAAAAAAAaxUbswAURUBUVEEFQAAEAAAAARWLbI/9o9HbZOeGfxLntsfPWfw97H9u0flhP8A
I0v8u4DdkACjxly1xRz69nPNtMU+WnO3fsxzM2nWZ1mWOfU12jvHDfl2narzPKIiGnDk4mPenr0l
giJtMRHOZfQx04eOKuencre65ySPQDdmAAAAgAAAAAAACaKIqAAAAAAPN8lafVOhe8UrrLFa05L6
z1lnnnxdY47bq2i1dYnWJHjFTcx6T1e3c8d0oDza1a/VMQIqufGxz/p7JZfBpQAAEAAAABNFARBQ
QAUAAAAAAABzzzpi9ZcsEa5NezRasXrpKUx1xxOn9cXG3LbqXtp6OvVxnaOfKvL1PiY8a/054nGv
c4aT4aehTHFI5eLz8RXtLpW0XjWCcd9i7/VQcpz6W0iNdHVyk8pJb4dR5peLxrD0vlAACZiOsxBE
6xyZLWm1tZaMVZrTSWcz5V1cdR7AduQAAAAAAAAAGxJUbs0AFAAQFQTRFAQADRFQABAAUZdt/wAf
s2Lpf9G2/wCP2bF0v+nn/wDRt/o0io3YjLn2j/FJ9ZTaNo3vkpPy+M92ePy8+fU/I2xx/asRrznl
HdJ5zyjkszNpiPaIasGz7ulr9fCOzPHG5do6t15Nnwbkb9vqnpHZ3TJkrjrvWY8me955Tux2hvbM
Jpnq5d2yZiOs6G9XvHu+fETPSJk3LeWfZx8t9Lw/6+iPnRa1ekzDtj2q1eV/mj+rOrP1LhWsStov
XerOsK1cCaKKIAAy588701rOkR1lpnlD58fNb1lj1MrO0d4Tfd6jJeJ5Wn3dqbVPKLxr+YdpxUmu
7NY0c/ha72u9OnZOGWPheWN8u4DZwgaAAAAOea+5j5dZ5QluptZNs+fJv30jpDrs+LSN+evg4Y6b
94jw8W3pDHCcryrvK6mooPGXJw6a+Pg2t13ZvOXLGONOtuzLM2vbvMkRbJfvMtWPFGOO892HfqX/
AI17YuEYMnl0/bTWN2sR2h6GuOEx8OLlsAduQBAAQAAAATRHpAQAUAAAAAAAAABynZ6zPKZh5+G/
6/juObhHXKuHw8+aHXHj4ddNdZl6EmMiW2jPmxxWN6O7Q55o1xSZTcJe7lgn55j8NDNhnTLDSdPw
uXkAduWS0btpjs1UtvViXLPTX5o/bzhvu208JYz65aaXvGgBqzAAAAAAAAAAbAG7NAAABUABUEQA
AEU0BAAAAZNt60/b1sX039Xnbfqp6PWxzEY7zM6Rq8//AKNf9Gliz7Rv60pPy+M912jaN/5KT8vj
PdnTqdTfaLjj+0eqUtktpWNXXFs1r87fLH9a61rSulY0hzj07fK5Z68OeLBXHznnbu6zOkayOG1X
3ce7HWz0dsIy75VmzZJy318PB3wbPGkXvGs+EOWz49/Lz6RzluY9PHl9q7yuu0Tl2Abs0tStvqrE
sufBGOItXprpo1WtFY1tOkMefNxJ0j6YZdTjp3hvb3slvmtXw01ambZKTETefHlDSvT/AJTPyIo0
coACW51lgrOl4n8voMGSu5ktH5YdX8rTD03jnhvv44nxjlJx6b+7rza8prbjVdAFBFQAABjzX38k
9o5Q0Zr7mOe88oZcdN/JEeHix6l39Y0xn60bPTdpvT1s7A0k1NOLdjFlvv3mfCOjTmtu4rT+mbFX
fyxHgz6l3Zi7w9u+DHu13p6y6qNJNTUcW7RFFQAUAEABAAAAARUBBUFAAAAAAAAAAAAAEBLRvVmO
8KAx1nS0T2lrZckaZLR+WnHO9jifwz6f7HeXtQGrg6slo3bzHZrcM9dLxPdn1J227xvd2pO9SJVy
wW1rMdnV1jdzbmzVAFQAAAAAAABsAbs0FQAAURUANFEHkVAAAQAAAGfa8c3pFojWases6aeDbtGf
hxu1+qf4y48dst9I/cvL1JLl2b49p3XDhtlty5RHWWzHgpj6RrPeXulIpSK16QrXDCYs8stoA0cu
W02tXFrXlz5yxTa1vqmZ9ZfSYNoru57RppDz9WXy0wv480y3x67s6a/h7+Jy+b+O2HHiyYomaxM9
Je/hsXl/spMMtdqtym+8Zvicvm/ifEZfN/IavhsXl/p8Pi8v9Xhn7Tlj6Ypta885mZd8WzTM635R
2aK0rX6axD06x6X7UufoiNI0gBq4AAQVAHHaMe9XejrDsObNzSy67sGPJOOZmPGDHXfyRHdc0VjL
aK9HvZrVjJMT1no80nfVbXxuNYD1sBFTRFAc819zHy6zyS3U2sm2fPffycukcodtnpu03p6yz46b
94jw8W7oxwm7yrvK6mgBuzcNpn/zj1cMd+HMzEazo0bTMcOI8ZllebqXWTXHw6TtGSfHT9EZ8keO
v6IwXtWJiOqxs15nnpB96v1d8d+JTXT8PaUpFK7sK3njuyqWmK1mZ8GS2a9p66ejvn+1LjhrFssa
xqzztt1HeOtbKZr1nnOsflqc5wUm2un6dXWMs8ucrL4AHbkcMmfcvNYjXR3cr4a3nXnEuMt67LNf
pTPW06T8sujJkxWxzz5x3TiW3NzXk4mdnau+MvhqjLSbab3N60ZMWKbzr0iPFsd423y5ykiAOnKA
CgAAAAAA8Xy1py6z2cp2i+vLSHNzkdTG1oHCu0Tr80cvw7xMTGsc4WZS+EssAFQAmYrEzPSEGbPH
/p6w64PtOOW8XtExHg64I/8AP9ssb9uzS+HQVGzMc80a4/R0S8a0mPwlm4s8s+GdMkflpZKcr19W
tx0/DrPyAO3AAAAAAAADYA9DMSVRAAFAAQBBBdEAABAAHPPmjFT/AKnpD1kyRjpNpfPve2W+s85n
wZdTPj2jvDHZEWy5NI52lvxY4xU3Y6+MvOz4YxV1n6p6uqdPDXe+Vyy32gA1cCKgDPtWLervx1jr
6NA5ynKaWXXdgw5ZxX/5nrDbS9bxrWdWfLsvPex+zP8ANjt41mGEyy6fatLJl3j6SMddqvXrpaHa
u1UnrrVrOpjXFxsdh44uOf8Adfd6i9Z6Wj3dyxzpQ1juAAa6AI8Wz46/619Objbapn6a6eri5yOp
ja0uGbaIiJrSdZ79me2S9/qtMvLLLq78O5h7esdJyX0j9yXpOO+k/qWjDkxVrpHyz+XvJSuammsf
iSYS49vJcrK84Mu/G7b6o/rs+fMWx37TDdjvv44s76eW+1c5Y67x6AaOUY899/Jy6Ryd8+TcppHW
WbFTiXiPDxY9S7+saYz9aNnpu03p6y7HQaSamnFuwB0jLtM65IjtD3s9ImmsxE6z4uWf71mjB9mr
DHvnWl7YugDdmIqIOWf7MuOD7sO+f7MuGD70Mcv7jTH+a1gN2YAgA82tFazM+CDnnybtd3xlm0lb
Wm99Z6y148cUppPj1Ya51r/MZ8WWacp51aomJjWJ1hny4JrzrGsdnOmS1Ok/pZlce1SyZd42aDlx
/wDyi2nOZ00XFk4musaTDXlPDjVe0tetesxDzlvuU1jqzRFr25c5c5Z67R1MdtcXrbpaFY7VtSec
aNGC82rpPWExz3dVbjru6ANHA5Zcu78sdf8A495L7lJn2ZYib27zLPPLXaO8Z+laze2kO9cFYjnr
MulKRSukKY4SeUuXpny4tyN6vRdntOs18OrvMRMaTzhK0rT6Y0XhrLcOXbVUB25EtWLVmJ8VEHD4
edfq5O1YisRER0USYyeFttEUdIjze9axOs8+zPe1ptOsz6JFLW6RLK9T8kdzH2UjW8erW548W7zn
q6OsMdTumV2AO3IAgAAAAAA2BoPQzEUQQAUABFAERUQAANEmYrEzM6RCsW05t+dyv0x1/LjPLjNr
jN1zzZpy3/5jpDvs2Dd/9LRz8Ic9mw7879o+WP62sunju8smmV19YAPQyAEURTQEAAS1a2jS0RPq
oDhfZKT9MzVxts2SOmlvRtTRnenjXUzsYJw5I/xPs87l4/zb2fRHHxT265vm6THhJrMPpCfD/wBP
kfN1nvJpM9IfS0D4v+nyMFcOS3Ssx6u1dk89v1DSOp05EudrnXFSnSserzlwRknXXSXUd3GWac7v
litgyV8NfR4mJr1iYfQGd6U/HczfPiJtPKJmWzDSaY9J69XQdY4cbtMsthPKBw2nJpXcjrPV1ldT
bmTbPlvxLzPh4NODHuU1nrLjgx799Z6Q1sunN/atMr+ADZmAAx7RH/tLvs8/+MPG00mdLx4cpcse
Wcc947MN8c+7Xzi2jjG008YmHjLtEWru1iY166tLnNOONdIz0tfdjX1dGTBTfyRPhHNsTC2zdMpJ
4cs/2ZcMH3Ye9oyTrNIjk5Yp0y19WeV+zuT6toD0MgBBGXNk37aR9MOm0ZNPkj9ueHHv259IY53d
4xpjNd694Mf+5/TQitJNTTi3Y8WxUtOsxzexbNo53xROLdry06MutqW8YmG55mlbdYiXGWG/DqZa
ZLXtfTenXQpkmmumnNc1YpfSsaRo94sVb01nXqyku9NNzTnfJa8aS6bPHzTb9OkYadv69xERGkcm
mOF3uublNagA0cM+0W1vFez1s9eU278nG863tP5a6Ru0iPwyx75baXtNKA1ZgAAAACAAAACaQKKI
AAAAAgAAAAAA2BI9DMAQQAAAURUANFRBAZcu2aWmKRExHjLnLKY+Vkt8PW1Z9yNys/NPX8MuHFOW
+nSI6ykRbLk062lvxY4xUisfue7CS9TLd8NLeE09ViK1iIjSIUHpZAAACKAAgAAAAAIAgAAAAAAI
qAAAAAkzERMz0hgvab3m3d32q/SkesvOz49629PSGGd5XjGuPabrRipw8cR4+L0qNZNMwBQAAcb7
PW061nddhzZL5WXTLOzX7wtdltr81oj0aRz8eK8681rFK6RHJ6B25c8mKMn4nu502fdvEzOujuOb
jLdru+BFR2igIOGTBNsk2iY0nu60rFKxWHoczGS7W23sAKgAAADJnn/1/Trg+1Djm+9Z3w/aqyx/
qtMv5j2A1cAAOM7PrfXXk7Akxk8LbsAVAAAAAAABAAARQEAUAAAAAEAAAAGw0UehmgCCAAACiKgK
iogy7ZlmtYpHj1ZK1m9orWNZl9DNs9c2kzMxMLiw1xRpXr4ywy6dyy7+GkykjzgwRir3tPWXXQG0
kk1Gdu0AUAAAEUABBUAAAABA0EAAAAAABFQAAAAGbNgvbJvV56u+Om5jivZ6HExku13bNCaKOhAA
AAAAAAAEBFRARR0ACAAAAgAAAAx5vvWd8M64qvOfHNvmrGs+LhEzXpMwx3xya65RsHLBa1qzrzju
6tZdzbPWgBQAAAAAAAAAAAQAAAAQVFAAAAABAAAABtBHoZgACSqSgACgAAioIioASEggAACAAKAA
IqAAAAAIqIAAAAAAAAIAAAAAAAioGgAAAAAAAAAiiCAAigoAIACAAAAA8zET1iJenkDooAgAoAAA
AAAAAAAAgAAAAIKCAKAAACAAAADaij0M0DQASVRAAFAARUUERUQAANEVAAEABQARQ0AEAAAARU0A
AQAAAAAAQVAAAAAAEVNQ0AAAAAAAAAAEEFQABQAQAEAAAABNFATQNQEAFAAAAAAAAAAAAAEAAAAE
FRQAAAAAQAAbQHoZiAAiiCAAACoogCKaIIAAimgIAAAAAigAIAAAAACAIAAAAAACKgAAAAAAoiog
AAAAAAAAAICKgAAAAACAAAAAACaCoAioKAAAAAAAAAAAAAIAAEgAIqAAKAAACAADaA9DNAAAEECQ
AAURQBFRAQAAAQAAAABFAAQAAAAAEDQQAAAAAAAAQAUAEAAE0URUAAAAAAAAAQEVJQAFAAAAABAA
AAATRQERUAAFAAAAAAAAAAAEAAAAANQEAAAUAEAAH//Z
WIAP_END_OF_FILE
ok=1; for f in src/*.js public/app.js public/chat.js public/ai.js public/games.js; do node --check "$f" || ok=0; done
[ "$ok" = 1 ] && echo "All files written and checked."
echo "Files in public:"; ls public
git add -A && git commit -q -m "Restore all project files" && git push -q && echo "Saved to GitHub."
npm install --legacy-peer-deps
npm start
fi