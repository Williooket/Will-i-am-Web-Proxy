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
// If a model is busy, Verity tries these lighter models from the same AI before giving up.
const BACKUP_MODELS = { gemini: ["gemini-flash-latest", "gemini-flash-lite-latest"], chatgpt: [], claude: ["claude-haiku-5-5"] };
const BUSY = new Set([429, 500, 502, 503, 504, 529]);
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
    const wanted = String(body.provider || "auto");
    const s = settings();
    // Try the chosen AI first, then any other AI that has a key, so Verity keeps working.
    const order = [wanted, "gemini", "chatgpt", "claude"].filter((p, i, a) => PROVIDERS[p] && a.indexOf(p) === i && s.providers[p].key);
    if (!order.length) return json(res, 503, { error: "Verity isn't set up on this server yet. The owner needs to add an API key." });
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

    const ctl = new AbortController();
    req.on("close", () => { if (!res.writableEnded) ctl.abort(); });
    let upstream = null, id = null, lastError = "", lastBusy = false;
    const wait = (ms) => new Promise((r) => setTimeout(r, ms));
    outer: for (const candidate of order) {
      const base = s.providers[candidate];
      const models = [base.model, ...BACKUP_MODELS[candidate]].filter((m, i, a) => m && a.indexOf(m) === i);
      for (const model of models) {
        const cfg = { ...base, model };
        for (let tryNo = 0; tryNo < 2; tryNo++) {
          const r = buildRequest(candidate, cfg, messages);
          let attempt;
          try {
            attempt = await fetch(r.url, { method: "POST", headers: r.headers, body: JSON.stringify(r.body), signal: ctl.signal });
          } catch {
            if (ctl.signal.aborted) return;
            lastError = `Couldn't reach ${PROVIDERS[candidate].label}.`;
            continue outer;
          }
          if (attempt.ok) { upstream = attempt; id = candidate; break outer; }
          let msg = "";
          try { const t = await attempt.text(); const j = JSON.parse(t); msg = (j.error && (j.error.message || j.error)) || t; } catch {}
          const hint = attempt.status === 401 || attempt.status === 403 ? " The API key may be wrong." : attempt.status === 404 ? ` The model "${model}" may not exist; change it in .ai-keys.json.` : "";
          lastError = `${PROVIDERS[candidate].label} said: ${String(msg).slice(0, 300) || attempt.status}.${hint}`;
          lastBusy = BUSY.has(attempt.status);
          console.warn("[verity]", model, attempt.status, String(msg).slice(0, 120));
          if (attempt.status === 401 || attempt.status === 403) continue outer; // bad key: this AI won't work at all
          if (!BUSY.has(attempt.status)) break; // e.g. unknown model: try the next model
          if (tryNo === 0) await wait(900); // busy: wait a moment and retry once
        }
      }
    }
    if (!upstream && lastBusy) {
      lastError = "Every AI Verity can use is busy right now. Try again in a minute.";
    }
    if (!upstream) return json(res, 502, { error: lastError || "Verity couldn't answer right now." });

    res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store", "X-Accel-Buffering": "no", "X-Verity-Provider": id });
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
