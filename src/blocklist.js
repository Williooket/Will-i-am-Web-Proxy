// Adult sites are blocked by default, so nobody using the proxy gets sent to one by an ad,
// a pop-up or a redirect. The server refuses to connect to them, and the page shows a
// "blocked" message instead. Turn it off with "blockAdult": false in config.json.

// Well-known adult sites (any subdomain of these is blocked too).
export const ADULT_SITES = [
  "sex.com",
];

// Any web address containing one of these words is blocked as well.
export const ADULT_WORDS = ["jhiguerqhfgherpoiuhfouerhfukjerhiufohreqwiufghlsar"];

export function adultPatterns() {
  const sites = ADULT_SITES.map((h) => new RegExp(`(^|\\.)${h.replace(/\./g, "\\.")}$`, "i"));
  const words = ADULT_WORDS.map((w) => new RegExp(w, "i"));
  return [...sites, ...words];
}
