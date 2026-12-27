// Which flower a token is. The colour comes from its logo, matched to the nearest of ten dyes; the kind of flower comes from its address. The same launch is therefore always the same bunch.
import { useEffect, useState } from "react";
export type Hue = "rose" | "coral" | "gold" | "violet" | "plum" | "magenta" | "azure" | "teal" | "lime" | "ink";
export const BLOOM: Record<Hue, string> = { rose: "#c9303a", coral: "#e0662f", gold: "#d9a41c", violet: "#6a4fd0", plum: "#8f3fa8", magenta: "#c3126f", azure: "#2f74d0", teal: "#1799a5", lime: "#5a9a1f", ink: "#4a5a8c" };
/** How a photograph is dyed: the hue it goes to, how much stronger the colour gets, how much lighter. The same numbers as brand/real/build.py. */
export const DYE: Record<Hue, [number, number, number]> = { rose: [20, 1, 0], coral: [43, 1.08, 0.11], gold: [84, 1.02, 0.27], lime: [141, 1.02, 0.09], teal: [196, 0.78, 0.13], azure: [256, 1.05, 0.06], violet: [292, 1.05, 0.02], plum: [322, 0.95, -0.01], magenta: [356, 1.18, -0.02], ink: [272, 0.42, -0.1] };
/** Each photograph: width over height, where the stem meets the ground, where the bloom's middle is, half its width, all as shares of it. */
export const KIND = { parrot: { w: 0.5577, bx: 0.5024, hx: 0.5032, hy: 0.2032, r: 0.2475, neck: 0.4064 }, lily: { w: 0.3688, bx: 0.5213, hx: 0.5236, hy: 0.1587, r: 0.1399, neck: 0.3173 }, cup: { w: 0.3738, bx: 0.385, hx: 0.4044, hy: 0.1584, r: 0.1376, neck: 0.3167 }, flame: { w: 0.4323, bx: 0.4948, hx: 0.5041, hy: 0.1742, r: 0.1769, neck: 0.3485 }, macro: { w: 0.9539, bx: 0.5652, hx: 0.4972, hy: 0.4099, r: 0.4335, neck: 0.8197 } } as const;
export type Kind = keyof typeof KIND; const KINDS = ["lily", "cup", "parrot", "lily", "cup", "flame"] as Kind[]; // the close-up is only for the first screen
export const hash = (s: string) => { let h = 2166136261; for (const c of s.toLowerCase()) h = Math.imul(h ^ c.charCodeAt(0), 16777619); h ^= h >>> 13; h = Math.imul(h, 0x5bd1e995); return (h ^ (h >>> 15)) >>> 0; };
/** Which kind the best known tokens are, so they look the same in every bunch. */
const SHAPE: Record<string, Kind> = { wNVDAx: "cup", wSPYx: "lily", UBTC: "flame", EQTSLA: "flame", BLOB: "cup", EQSPCX: "lily", wQQQx: "cup", MONTRA: "parrot", KNTQ: "lily", USDC: "cup", WHYPE: "lily" };
const KNOWN: Record<string, Hue> = { BLOB: "teal", wNVDAx: "lime", EQNVDA: "lime", "xyz:NVDA3L": "lime", wSPYx: "azure", EQSPY: "azure", wQQQx: "violet", EQQQQ: "violet", KNTQ: "teal", UBTC: "coral", USDC: "azure", EQTSLA: "coral", EQANT: "coral", "xyz:ANT3L": "coral", WHYPE: "teal", kHYPE: "teal", MONTRA: "ink", EQMETA: "azure", EQGOOG: "gold", EQAMZN: "coral", EQAAPL: "ink", EQMSFT: "lime", EQSPCX: "ink", EQMU: "violet" };
const cache = new Map<string, Hue>(), wait = new Map<string, Promise<Hue>>(), KEY = "posy.bloom3"; try { for (const [k, v] of Object.entries(JSON.parse(localStorage.getItem(KEY) ?? "{}"))) cache.set(k, v as Hue); } catch { /* a fresh start */ }
const FREE: Hue[] = ["rose", "coral", "gold", "magenta", "azure", "teal", "lime"], any = (id: string) => FREE[hash(id) % FREE.length];
function look(im: HTMLImageElement, id: string): Hue {
  const c = document.createElement("canvas"); c.width = c.height = 28; const g = c.getContext("2d", { willReadFrequently: true })!; g.drawImage(im, 0, 0, 28, 28); const d = g.getImageData(0, 0, 28, 28).data, bin = Array(36).fill(0) as number[]; let n = 0, lit = 0;
  for (let i = 0; i < d.length; i += 4) { if (d[i + 3] < 128) continue; n++; lit += d[i] + d[i + 1] + d[i + 2]; const r = d[i], gg = d[i + 1], b = d[i + 2], M = Math.max(r, gg, b), C = M - Math.min(r, gg, b); if (C < 34) continue; const h = (M === r ? ((gg - b) / C + 6) % 6 : M === gg ? (b - r) / C + 2 : (r - gg) / C + 4) * 6; bin[Math.min(35, Math.floor(h))] += C; }
  const top = bin.indexOf(Math.max(...bin)); if (!n || bin[top] < n * 4) return n && lit / n < 330 ? "ink" : any(id); const deg = top * 10 + 5; return deg < 15 || deg >= 345 ? "rose" : deg < 40 ? "coral" : deg < 68 ? "gold" : deg < 160 ? "lime" : deg < 196 ? "teal" : deg < 242 ? "azure" : deg < 284 ? "violet" : deg < 308 ? "plum" : "magenta";
}
function hueOf(id: string, symbol: string, image: string | null | undefined, name: string): Promise<Hue> {
  if (KNOWN[symbol]) return Promise.resolve(KNOWN[symbol]); if (!image) return Promise.resolve(any(name)); const k = id.toLowerCase() + image, c = cache.get(k); if (c) return Promise.resolve(c); const w = wait.get(k); if (w) return w;
  const p = new Promise<Hue>((ok) => { const im = new Image(); im.crossOrigin = "anonymous"; im.onload = () => { try { ok(look(im, name)); } catch { ok(any(name)); } }; im.onerror = () => ok(any(name)); im.src = image; }).then((v) => { wait.delete(k); cache.set(k, v); try { localStorage.setItem(KEY, JSON.stringify(Object.fromEntries([...cache].filter(([x]) => !/blob:|data:/.test(x)).slice(-300)))); } catch { /* full */ } return v; });
  wait.set(k, p); return p;
}
export type Leg = { address: string; symbol: string; image?: string | null; weight: number | null; own?: boolean; speck?: boolean; kind?: string };
export type Flower = { id: string; symbol: string; image: string | null; weight: number; own: boolean; hue: Hue; kind: Kind; color: string };
/** A launch's legs as flowers, its own coin first. A token has one colour everywhere: its flower, its slider, its bar. */
export function useFlowers(legs: Leg[] | null | undefined): Flower[] {
  const real = (legs ?? []).filter((l) => !l.speck), key = real.map((l) => l.address + (l.image ?? "")).join(), [hues, set] = useState<Record<string, Hue>>(() => Object.fromEntries(real.map((l) => [l.address.toLowerCase(), KNOWN[l.symbol] ?? cache.get(l.address.toLowerCase() + (l.image ?? "")) ?? any(l.own ? l.symbol.toUpperCase() : l.address)])));
  useEffect(() => { let on = true; Promise.all(real.map((l) => hueOf(l.address, l.symbol, l.image, l.own ? l.symbol.toUpperCase() : l.address).then((h) => [l.address.toLowerCase(), h] as const))).then((x) => on && set(Object.fromEntries(x))); return () => { on = false; }; }, [key]);
  const sorted = [...real].sort((a, b) => Number(!!b.own) - Number(!!a.own) || (b.weight ?? 0) - (a.weight ?? 0));
  const taken = new Set(sorted.filter((l) => !l.own).map((l) => hues[l.address.toLowerCase()]));
  return sorted.map((l) => { const id = l.address.toLowerCase(), name = l.own ? l.symbol.toUpperCase() : id; let hue = hues[id] ?? any(name); if (l.own && taken.has(hue)) hue = [...FREE].sort((a, b) => hash(name + a) - hash(name + b)).find((x) => !taken.has(x)) ?? hue; /* its own order of second choices, so it changes only when it has to */ const kind = l.own ? (["parrot", "parrot", "flame", "cup"] as const)[hash(name) % 4] : SHAPE[l.symbol] ?? KINDS[hash(id + "k") % KINDS.length]; return { id, symbol: l.symbol, image: l.image ?? null, weight: Math.max(0.5, l.weight ?? 100 / real.length), own: !!l.own, hue, kind, color: BLOOM[hue] }; });
}
export type Placed = Flower & { angle: number; h: number; z: number };
/** Fans a bunch out from one tie: the first flower stands tallest in the middle, the rest lean out, heavier ones larger. */
export function arrange(f: Flower[], squeeze = 1): Placed[] {
  const n = f.length; if (!n) return []; if (n === 1) return [{ ...f[0], angle: 0, h: 0.9, z: 50 }]; const rest = f.slice(1), rows = Math.ceil(rest.length / 2), top = Math.max(...f.map((x) => x.weight)), size = (x: Flower) => 0.5 + 0.5 * Math.sqrt(x.weight / top), wide = Math.min(54, 17 + rest.length * 7.5), flip = hash(f[0].own ? f[0].symbol.toUpperCase() : f[0].id) % 2 ? 1 : -1, fat = f[0].kind === "parrot" ? 1.24 : 1; // a wide bloom in the middle pushes the others out
  const big = 0.9 * Math.max(0.74, size(f[0])) * (fat > 1 ? 0.95 : 1); return [{ ...f[0], angle: rest.length === 1 ? -9 * flip : rest.length % 2 ? 3 * flip : 0, h: big, z: 50 }, ...rest.map((x, i) => { const step = Math.floor(i / 2) + 1, near = step === 1 ? fat : 1 + (fat - 1) * 0.4, side = (i % 2 ? -1 : 1) * flip, a = side * (rest.length === 1 ? 15 : (step / rows) * wide * (rows === 1 ? 0.9 : 1)); return { ...x, angle: (a * near + ((hash(x.id) % 7) - 3) * 0.6) * squeeze, h: (0.93 - 0.2 * (step / rows) * (rows > 1 ? 1 : 0.4)) * size(x), z: 40 - step * 2 + (i % 2) }; })];
}
export type Bloom = { f: Placed; x: number; y: number; r: number };
/** Where each bloom's middle is, and how wide it is, for a bunch standing at x, foot. */
export const blooms = (b: Placed[], o: { x: number; foot: number; tall: number }): Bloom[] => b.map((f) => { const k = KIND[f.kind], H = f.h * o.tall, a = (f.angle * Math.PI) / 180, x = (k.hx - k.bx) * k.w * H, y = (0.99 - k.hy) * H; return { f, x: o.x + x * Math.cos(a) + y * Math.sin(a), y: o.foot - (y * Math.cos(a) - x * Math.sin(a)), r: H * k.r }; });
export type NoteAt = Bloom & { side: 1 | -1; nx: number; ny: number; line: string };
/** A name for every bloom, in a column on its own side, with a thin line to it. Lines never cross: names stand in the order of their blooms. */
export function notes(b: Bloom[], w: number, h: number, row = 62, reach = 46, room = 150): NoteAt[] {
  if (!b.length) return []; const mid = b.reduce((a, m) => a + m.x, 0) / b.length, sides: Record<string, Bloom[]> = { "1": [], "-1": [] }; const byX = [...b].sort((p, q) => p.x - q.x), left = Math.floor(b.length / 2); byX.forEach((m, i) => sides[i < left || (b.length === 1 && m.x < mid) ? "-1" : "1"].push(m));
  return ([1, -1] as const).flatMap((side) => { const L = sides[String(side)].sort((p, q) => p.y - q.y); if (!L.length) return []; const edge = side > 0 ? Math.max(...L.map((m) => m.x + m.r)) + reach : Math.min(...L.map((m) => m.x - m.r)) - reach, nx = side > 0 ? Math.min(w - room, edge) : Math.max(room, edge), ys = L.map((m) => m.y); for (let i = 1; i < ys.length; i++) ys[i] = Math.max(ys[i], ys[i - 1] + row); const over = ys[ys.length - 1] - (h - 40); if (over > 0) for (let i = ys.length - 1, cap = h - 40; i >= 0; i--, cap -= row) ys[i] = Math.min(ys[i], cap);
    return L.map((m, i) => { const ny = Math.max(28, ys[i]), tx = m.x + side * m.r * 0.82, ty = m.y, knee = nx - side * 22; return { ...m, side, nx, ny, line: `M${nx} ${ny}H${knee}L${tx} ${ty}` }; }); });
}
export const src = (f: { kind: Kind; hue: Hue }, small = false) => `/real/${small ? "s/" : ""}${f.kind}-${f.hue}.webp`;
/** What people call a token, where there is only room for one name. */
const CALL: Record<string, string> = { wNVDAx: "NVIDIA", wSPYx: "S&P 500", wQQQx: "Nasdaq-100", UBTC: "Bitcoin", WHYPE: "HYPE", EQTSLA: "Tesla", EQSPCX: "SpaceX", EQANT: "Anthropic", EQNVDA: "NVIDIA", EQMU: "Micron", EQSPY: "S&P 500", EQMETA: "Meta", EQQQQ: "Nasdaq-100", EQAMZN: "Amazon", EQGOOG: "Alphabet", EQAAPL: "Apple", EQMSFT: "Microsoft", "xyz:NVDA3L": "NVIDIA 3x", "xyz:ANT3L": "Anthropic 3x" };
export const call = (s: string) => CALL[s] ?? s;
