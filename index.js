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
