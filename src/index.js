import { createServer } from "node:http";
import zlib from "node:zlib";
import { readFileSync, existsSync, readdirSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import Fastify from "fastify";
import fastifyStatic from "@fastify/static";
import fastifyCompress from "@fastify/compress";
import * as wispServer from "@mercuryworkshop/wisp-js/server";
const { server: wisp } = wispServer;
import { createAI } from "./ai.js";
import { ADULT_SITES, ADULT_WORDS, adultPatterns } from "./blocklist.js";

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
  scramjet: firstDir([["@mercuryworkshop/scramjet", "scramjet.wasm"], ["@mercuryworkshop/scramjet", "scramjet.js"]]),
  controller: firstDir([["@mercuryworkshop/scramjet-controller", "controller.api.js"], ["@mercuryworkshop/scramjet", "controller.api.js"]]),
  sjLibcurl: findDir("sj-libcurl", "index.mjs"),
  sjEpoxy: firstDir([["sj-epoxy", "index.js"], ["sj-epoxy", "index.mjs"]]),
};
const engines = {
  scramjet: !!(dirs.scramjet && dirs.controller && (dirs.sjLibcurl || dirs.sjEpoxy)),
  transports: { libcurl: !!dirs.sjLibcurl, epoxy: !!dirs.sjEpoxy },
};

// Wisp prints a line for every connection a website opens, which floods the terminal and
// slows the server down. Only show warnings and errors.
const wispLog = wispServer.logging;
if (wispLog && typeof wispLog.set_level === "function") wispLog.set_level(wispLog.WARN ?? wispLog.ERROR ?? 2);

Object.assign(wisp.options, {
  allow_udp_streams: false,
  dns_servers: ["1.1.1.1", "1.0.0.1"],
  // The server refuses to connect to blocked sites, whatever the page in the browser does.
  hostname_blacklist: [
    ...(config.blockedHosts || []).map((h) => new RegExp(`(^|\\.)${h.replace(/\./g, "\\.")}$`, "i")),
    ...(config.blockAdult === false ? [] : adultPatterns()),
  ],
});

const ai = createAI({ keyFile: join(root, ".ai-keys.json") });

const app = Fastify({
  logger: false,
  serverFactory: (handler) =>
    createServer((req, res) => {
      if (ai.handle(req, res)) return;
      handler(req, res);
    }).on("upgrade", (req, socket, head) => {
      if (req.url.endsWith("/wisp/")) wisp.routeRequest(req, socket, head);
      else socket.end();
    }),
});

// Brotli's default setting is its slowest one: compressing Scramjet's big files with it took
// seconds of server CPU for every visitor. Level 5 is almost as small and many times faster.
await app.register(fastifyCompress, {
  global: true,
  threshold: 1024,
  brotliOptions: { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 5 } },
  zlibOptions: { level: 6 },
});

let first = true;
async function mount(prefix, dir, cache) {
  if (!dir) return;
  await app.register(fastifyStatic, {
    root: dir,
    prefix,
    decorateReply: first,
    setHeaders(res, path) {
      // Scramjet's files only change when you update it, so browsers keep them for a day
      // instead of asking the server again on every page load.
      res.setHeader("Cache-Control", cache ? "public, max-age=86400" : "no-cache");
      if (path.endsWith(".wasm")) res.setHeader("Content-Type", "application/wasm");
    },
  });
  first = false;
}

await mount("/", join(root, "public"), false);
await mount("/scramjet/", dirs.scramjet, true);
await mount("/scram/", dirs.scramjet, true);
await mount("/controller/", dirs.controller, true);
await mount("/sj-libcurl/", dirs.sjLibcurl, true);
await mount("/sj-epoxy/", dirs.sjEpoxy, true);

// The page uses the same list to show a clear "blocked" message instead of a broken page.
const blockedInfo = {
  sites: [...(config.blockedHosts || []), ...(config.blockAdult === false ? [] : ADULT_SITES)],
  words: config.blockAdult === false ? [] : ADULT_WORDS,
};
app.get("/blocked.json", (_req, reply) => reply.header("Cache-Control", "no-store").send(blockedInfo));
app.get("/engines.json", (_req, reply) => reply.header("Cache-Control", "no-store").send(engines));
app.setNotFoundHandler((_req, reply) => reply.code(404).sendFile("404.html"));

const close = async () => { await app.close(); process.exit(0); };
process.on("SIGINT", close);
process.on("SIGTERM", close);

await app.listen({ port, host: "0.0.0.0" });
console.log(`Will i am proxy is running on http://localhost:${port}`);
console.log(`Scramjet: ${engines.scramjet ? "ready" : "MISSING (run npm install --legacy-peer-deps)"}`);
for (const [k, v] of Object.entries(dirs)) if (!v) console.log(`  (not found: ${k})`);
