const cut = (n: number, d: number) => n.toLocaleString("en-US", { maximumFractionDigits: d });
/** Short, honest numbers: enough digits to tell two apart, never a row of zeros. */
export function num(n: number | null | undefined, sig = 4): string {
  if (n == null || !isFinite(n)) return "–"; const a = Math.abs(n); if (a === 0) return "0";
  if (a >= 1e15) return n.toExponential(1).replace("e+", "e"); for (const [v, s] of [[1e12, "T"], [1e9, "B"], [1e6, "M"], [1e4, "K"]] as const) if (a >= v) return cut(n / (s === "K" ? 1e3 : v), a / v >= 100 && s !== "K" ? 0 : a / (s === "K" ? 1e3 : v) >= 100 ? 0 : 1) + s;
  if (a >= 1) return cut(n, a >= 1000 ? 0 : a >= 100 ? 1 : 2);
  if (a >= 0.001) return String(+n.toPrecision(sig - 1)); const z = Math.floor(-Math.log10(a)); const d = Math.round(a * 10 ** (z + 3)); return (n < 0 ? "-" : "") + "0.0" + [...String(z)].map((c) => "₀₁₂₃₄₅₆₇₈₉"[+c]).join("") + String(d).slice(0, 3).replace(/0+$/, "");
}
export const usd = (n: number | null | undefined) => (n == null || !isFinite(n) ? "–" : (n < 0 ? "-$" : "$") + (Math.abs(n) >= 0.01 && Math.abs(n) < 1000 ? Math.abs(n).toFixed(2) : num(Math.abs(n))));
export const pct = (n: number | null | undefined, sign = true) => ((n = n != null && Math.abs(n) < 0.05 ? 0 : n) == null || !isFinite(n) ? "–" : (sign && n > 0 ? "+" : "") + (Math.abs(n) >= 1000 ? num(n) : n.toFixed(Math.abs(n) >= 100 ? 0 : 1)) + "%");
/** Amounts in cents that add up to the total shown, the way a receipt does. */
export const cents = (v: number[]) => { const all = Math.round(v.reduce((a, b) => a + b, 0) * 100), low = v.map((x) => Math.floor(x * 100 + 1e-9)), left = all - low.reduce((a, b) => a + b, 0); [...v.keys()].sort((a, b) => (v[b] * 100 - low[b]) - (v[a] * 100 - low[a])).slice(0, Math.max(0, left)).forEach((i) => low[i]++); return low.map((x) => x / 100); };
export const short = (a: string) => a.slice(0, 6) + "…" + a.slice(-4);
export const ago = (t: number) => { const s = Math.max(0, (Date.now() - t) / 1000); return s < 60 ? "now" : s < 3600 ? `${Math.floor(s / 60)}m` : s < 86400 ? `${Math.floor(s / 3600)}h` : `${Math.floor(s / 86400)}d`; };
export const sym = (s: string) => ({ "xyz:NVDA3L": "NVDA3L", "xyz:ANT3L": "ANT3L" })[s] ?? s;
