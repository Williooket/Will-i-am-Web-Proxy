# Verity AI: Auto mode + automatic fallback between AIs.
if [ ! -f package.json ]; then echo "Run this in the project folder (the one with package.json)."; else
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
    let upstream = null, id = null, lastError = "";
    for (const candidate of order) {
      const cfg = s.providers[candidate];
      const r = buildRequest(candidate, cfg, messages);
      try {
        const attempt = await fetch(r.url, { method: "POST", headers: r.headers, body: JSON.stringify(r.body), signal: ctl.signal });
        if (attempt.ok) { upstream = attempt; id = candidate; break; }
        let msg = "";
        try { const t = await attempt.text(); const j = JSON.parse(t); msg = (j.error && (j.error.message || j.error)) || t; } catch {}
        const hint = attempt.status === 401 || attempt.status === 403 ? " The API key may be wrong." : attempt.status === 404 ? ` The model "${cfg.model}" may not exist; change it in .ai-keys.json.` : "";
        lastError = `${PROVIDERS[candidate].label} said: ${String(msg).slice(0, 300) || attempt.status}.${hint}`;
        console.warn("[verity]", lastError);
      } catch (e) {
        if (ctl.signal.aborted) return;
        lastError = `Couldn't reach ${PROVIDERS[candidate].label}.`;
      }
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
WIAP_END_OF_FILE
cat > public/ai.js <<'WIAP_END_OF_FILE'
"use strict";
// Verity AI: chat with Claude, ChatGPT or Gemini through this server, over a black page with fat yellow rain.
(() => {
  const $ = (id) => document.getElementById(id);
  const { toast, store, uid } = window.WIAP;
  const LABELS = { auto: "Auto", claude: "Claude", chatgpt: "ChatGPT", gemini: "Gemini" };
  const logEl = $("aiLog"), input = $("aiInput"), sendBtn = $("aiSend");

  let provider = store.get("aiProvider2", "auto");
  if (!LABELS[provider]) provider = "auto";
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
    store.set("aiProvider2", v);
    $("aiModels").querySelectorAll("button").forEach((b) => b.setAttribute("aria-checked", String(b.dataset.v === v)));
    $("aiWidgetModel").textContent = LABELS[v];
    paintHint();
  }
  function paintHint() {
    const any = Object.values(status).some((x) => x && x.ready);
    if (provider === "auto") {
      $("aiEmptyHint").textContent = !Object.keys(status).length ? "Ask anything." : any ? "Auto picks whichever AI is working. Ask anything." : "Verity isn't set up on this server yet. The owner adds an API key in the .ai-keys.json file.";
      return;
    }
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
      const anyReady = Object.values(status).some((x) => x && x.ready);
      $("aiModels").querySelectorAll("button").forEach((b) => {
        if (b.dataset.v === "auto") { b.querySelector("i").className = anyReady ? "ready" : ""; b.title = "Uses whichever AI is working"; return; }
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
      const used = r.headers.get("X-Verity-Provider");
      if (used && LABELS[used]) { botMsg.provider = used; view.wrap.querySelector(".who").textContent = "Verity · " + LABELS[used]; }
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
          <header><svg class="ic"><use href="#i-spark"/></svg><h2>Verity AI</h2><span class="tag-sm" id="aiWidgetModel">Auto</span></header>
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
            <button type="button" role="radio" data-v="auto">Auto<i></i></button>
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
node --check src/ai.js && node --check public/ai.js && echo "Verity updated and checked."
git add src/ai.js public/ai.js public/index.html && git commit -q -m "Verity AI: Auto mode and fallback" && git push -q && echo "Saved to GitHub."
fi