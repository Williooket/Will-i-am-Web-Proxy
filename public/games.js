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
