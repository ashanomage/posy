// Counts visits for the owner's panel: which page, from which site, phone or computer. No cookie, no address, no wallet: the server keeps sums only.
import { deployed } from "./wallet"; let first = true, last = "";
const go = (b: object) => { deployed.then((d) => { if (d.launcher) navigator.sendBeacon?.(d.api + "/api/hit", JSON.stringify(b)); }).catch(() => {}); };
export const seen = (p: string) => { if (p === last || p.startsWith("/panel") || p.startsWith("/manage")) return; last = p; go({ p, ...(first ? { n: 1, r: document.referrer } : {}) }); first = false; };
export const did = (e: "wallet" | "launch" | "launched" | "buy" | "sell" | "stake" | "claim" | "ask") => go({ e });
