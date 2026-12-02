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
      // A request that hangs after sleep would freeze the safety poll forever, so give up after 8 s.
      const ctl = new AbortController();
      const stop = setTimeout(() => ctl.abort(), 8000);
      const r = await fetch("/chat/poll?after=" + lastId + "&uid=" + uid, { cache: "no-store", signal: ctl.signal }).finally(() => clearTimeout(stop));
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
    // In a background tab, check rarely so a sleeping Chromebook isn't woken up for nothing.
    pollTimer = setTimeout(async () => { await poll(); schedulePoll(); }, document.hidden ? 10000 : wsAlive ? 3000 : 1500);
  }
  let reconnectTimer = null, killSock = null;
  function connectWS() {
    clearTimeout(reconnectTimer);
    if (ws) return;
    let sock;
    try { sock = new WebSocket((location.protocol === "https:" ? "wss" : "ws") + "://" + location.host + "/chat/ws?uid=" + uid); }
    catch { reconnectTimer = setTimeout(connectWS, 4000); return; }
    ws = sock;
    let lastBeat = Date.now(), dead = false;
    const beat = setInterval(() => {
      if (sock.readyState !== 1) return;
      try { sock.send("here"); } catch {}
      if (Date.now() - lastBeat > 25_000) drop();
    }, 8000);
    // Forget this socket right away (don't wait for a slow close on a dead connection).
    function drop() {
      if (dead) return;
      dead = true;
      clearInterval(beat);
      sock.onopen = sock.onmessage = sock.onclose = null;
      try { sock.close(); } catch {}
      if (ws === sock) { ws = null; wsAlive = false; }
    }
    killSock = drop;
    sock.onopen = () => { lastBeat = Date.now(); wsAlive = true; setLive(true); };
    sock.onmessage = (e) => {
      lastBeat = Date.now();
      let msg;
      try { msg = JSON.parse(e.data); } catch { return; }
      const { event, data } = msg;
      if (event === "message") add(data);
      else if (event === "delete") removeMsg(data.id);
      else if (event === "clear") resetLog();
      else if (event === "online" || event === "hello") setOnline(data.count ?? data.online);
    };
    sock.onclose = () => { drop(); reconnectTimer = setTimeout(connectWS, 4000); };
    sock.onerror = () => {};
  }
  // After sleep the old connection is usually dead without knowing it: start a new one now.
  window.addEventListener("wiap:wake", () => {
    if (killSock) killSock();
    connectWS();
    poll();
    schedulePoll();
  });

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
