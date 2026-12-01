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
