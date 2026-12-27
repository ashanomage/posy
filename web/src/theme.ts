// Day and night. Switching is a sunset, not a swap: the whole page travels one clock from noon to midnight, through peach
// and violet, and every colour, every point of light and the little sun in the header read that same clock. It can be
// turned back half way. The first visit follows the visitor's own time of day; after that, their choice.
import { useSyncExternalStore } from "react";
export type Mode = "day" | "night"; type C = [number, number, number, number?];
const hex = (h: string): C => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)], mix = (a: C, b: C, t: number): C => [0, 1, 2, 3].map((i) => (a[i] ?? 1) + ((b[i] ?? 1) - (a[i] ?? 1)) * t) as unknown as C, css = (c: C) => `rgb(${c[0].toFixed(1)} ${c[1].toFixed(1)} ${c[2].toFixed(1)}${c[3] != null && c[3] !== 1 ? ` / ${c[3].toFixed(3)}` : ""})`;
export const DAY: Record<string, string> = { "--bg": "#ffffff", "--well": "#f5f5f3", "--well2": "#ebebe8", "--ink": "#111112", "--mute": "#676764", "--accent": "#111112", "--up": "#08824a", "--down": "#cf3036", "--warn": "#8f5200", "--azure": "#2563c9" }, NIGHT: Record<string, string> = { "--bg": "#0b0b0c", "--well": "#161617", "--well2": "#252527", "--ink": "#f4f4f2", "--mute": "#989894", "--accent": "#f4f4f2", "--up": "#22c177", "--down": "#f2595e", "--warn": "#edb35a", "--azure": "#7ba6f5" };
export const colorsOf = (m: Mode) => (m === "day" ? DAY : NIGHT);
const SKY: Record<string, [number, C][]> = { "--bg": [[0, hex(DAY["--bg"])], [0.3, hex("#f3e6da")], [0.52, hex("#97877f")], [0.76, hex("#2c2827")], [1, hex(NIGHT["--bg"])]], "--well": [[0, hex(DAY["--well"])], [0.3, hex("#ebdbcd")], [0.52, hex("#8a7a72")], [0.76, hex("#383332")], [1, hex(NIGHT["--well"])]], "--well2": [[0, hex(DAY["--well2"])], [0.3, hex("#dfcdbd")], [0.52, hex("#7d6e67")], [0.76, hex("#45403e")], [1, hex(NIGHT["--well2"])]] };
const at = (s: [number, C][], u: number) => { let i = 0; while (i < s.length - 2 && u > s[i + 1][0]) i++; const [a, x] = s[i], [b, y] = s[i + 1]; return mix(x, y, Math.max(0, Math.min(1, (u - a) / (b - a)))); };
/** The page's colours at any moment between noon (0) and midnight (1). The words turn from ink to cream quickly, just before dusk, so they never sink into the ground. */
function light(u: number) { const k = Math.max(0, Math.min(1, (u - 0.36) / 0.12)), o: Record<string, string> = {}; for (const n in DAY) o[n] = css(n in SKY ? at(SKY[n], u) : n === "--accent" ? mix(hex(DAY[n]), hex(NIGHT[n]), u) : mix(hex(DAY[n]), hex(NIGHT[n]), k)); const ink = mix(hex(DAY["--ink"]), hex(NIGHT["--ink"]), k); o["--line"] = css([ink[0], ink[1], ink[2], 0.11 + 0.01 * k]); return o; }
const KEY = "posy.mode", hour = (): Mode => { const h = new Date().getHours(); return h >= 7 && h < 19 ? "day" : "night"; }, saved = (): Mode => { const v = localStorage.getItem(KEY); return v === "day" || v === "night" ? v : hour(); };
let mode: Mode = saved(), u = mode === "night" ? 1 : 0, raf = 0, face: Mode = mode; const subs = new Set<() => void>(), flips = new Set<(m: Mode) => void>(), root = document.documentElement;
/** Where the sun is: 0 full day, 1 dusk, 2 full night. */
export const hourOfSky = () => u * 2;
const names = ["--line", ...Object.keys(DAY)], turn = (m: Mode) => { face = m; root.dataset.mode = m; document.querySelector('meta[name="theme-color"]')?.setAttribute("content", colorsOf(m)["--bg"]); flips.forEach((f) => f(m)); }, rest = () => { for (const n of names) root.style.removeProperty(n); root.style.setProperty("--n", String(u)); };
root.dataset.mode = mode; root.style.background = ""; rest(); export const LONG = 1700; const ease = (x: number) => (x < 0.5 ? 2 * x * x : 1 - (-2 * x + 2) ** 2 / 2);
export function setMode(m: Mode) {
  if (m === mode) return; mode = m; localStorage.setItem(KEY, m); subs.forEach((f) => f()); const to = m === "night" ? 1 : 0, from = u; cancelAnimationFrame(raf);
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) { u = to; turn(m); rest(); return; }
  root.dataset.turning = ""; const t0 = performance.now(), span = LONG * Math.max(0.4, Math.abs(to - from));
  const step = (n: number) => { const k = Math.min(1, Math.max(0, (n - t0) / span)); u = from + (to - from) * ease(k); const c = light(u); for (const x in c) root.style.setProperty(x, c[x]); root.style.setProperty("--n", u.toFixed(4)); const f: Mode = u > 0.42 ? "night" : "day"; if (f !== face) turn(f); if (k < 1) raf = requestAnimationFrame(step); else { rest(); requestAnimationFrame(() => delete root.dataset.turning); } }; raf = requestAnimationFrame(step);
}
export const useMode = () => useSyncExternalStore((f) => { subs.add(f); return () => subs.delete(f); }, () => mode);
/** Called once, at dusk, when things that cannot fade (a canvas chart) should change their colours. */
export const onFlip = (f: (m: Mode) => void) => { flips.add(f); return () => { flips.delete(f); }; };
