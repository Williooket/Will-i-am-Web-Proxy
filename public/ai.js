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
    dpr = 1; // full-resolution rain looks the same but costs a lot more on Chromebooks
    W = canvas.clientWidth; H = canvas.clientHeight;
    canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const n = Math.round(Math.min(75, W / (reduce ? 40 : 20)));
    drops = Array.from({ length: n }, () => newDrop(true));
  }
  function newDrop(anywhere) {
    const z = Math.random();
    return {
      x: Math.random() * W, y: anywhere ? Math.random() * H : -Math.random() * 200 - 40,
      w: 2.5 + z * 5.5, len: 26 + z * 70, v: (reduce ? 1.2 : 7) + z * (reduce ? 1 : 12), a: 0.25 + z * 0.65,
    };
  }
  let odd = false;
  function frame() {
    // Draw every other screen refresh (30 frames a second): smooth enough, half the work.
    odd = !odd;
    if (odd) { raf = requestAnimationFrame(frame); return; }
    ctx.clearRect(0, 0, W, H);
    ctx.lineCap = "round";
    for (const d of drops) {
      ctx.strokeStyle = `rgba(250, 204, 21, ${d.a * 0.22})`;
      ctx.lineWidth = d.w * 2.6;
      ctx.beginPath(); ctx.moveTo(d.x, d.y); ctx.lineTo(d.x - d.len * 0.06, d.y + d.len); ctx.stroke();
      ctx.strokeStyle = `rgba(253, 224, 71, ${d.a})`;
      ctx.lineWidth = d.w;
      ctx.beginPath(); ctx.moveTo(d.x, d.y); ctx.lineTo(d.x - d.len * 0.06, d.y + d.len); ctx.stroke();
      d.y += d.v * 2; d.x -= d.v * 0.12;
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
      s.r += 2.8; s.a -= 0.08;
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
