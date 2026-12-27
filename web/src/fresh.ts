// A tab left open keeps the site as it was that day, old fees and old faults included. This notices a newer one and moves to it when nothing can be lost.
let old = false, last = Date.now(), away = 0; export const stale = () => old;
const mine = () => [...document.scripts].map((s) => s.src).find((s) => /\/assets\/index-/.test(s))?.split("/").pop();
async function look() {
  const m = mine(); if (!m || old || Date.now() - last < 60000) return; last = Date.now();
  try { const t = await (await fetch("/", { cache: "no-store" })).text(), n = /assets\/(index-[^"']+\.js)/.exec(t)?.[1]; old = !!n && n !== m; } catch { /* no network: later */ }
}
/** Not while a form is being filled, a window is open or something is on its way to the chain. */
const free = () => !/^\/launch/.test(location.pathname) && !document.querySelector("dialog[open], [aria-busy=true]") && ![...document.querySelectorAll<HTMLInputElement>("main input")].some((i) => i.value && i.value !== "0");
export function watch() {
  document.addEventListener("visibilitychange", async () => { if (document.hidden) { away = Date.now(); return; } const long = Date.now() - away > 60000; await look(); if (old && long && free()) location.reload(); });
  setInterval(() => { if (!document.hidden) look(); }, 300000);
}
