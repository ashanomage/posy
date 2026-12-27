import { stale } from "../fresh"; import { Component, useEffect, useId, useRef, useState, type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode } from "react";
import { flushSync } from "react-dom"; import { motion } from "motion/react";
import { X } from "@phosphor-icons/react"; import { BubbleSlider } from "@/components/motion/range-slider-bubble"; import { Explain, type MEANS } from "./Explain";

export function Button({ kind = "plain", size = "", wide, children, className = "", ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { kind?: "main" | "plain" | "ink" | "buy" | "sell"; size?: "" | "big" | "little"; wide?: boolean }) {
  return <button type="button" className={`btn ${kind} ${size} ${wide ? "wide" : ""} ${className}`} {...p}>{children}</button>;
}
export function LinkButton({ to, kind = "plain", size = "", children, className = "" }: { to: string; kind?: "main" | "plain" | "ink" | "buy" | "sell"; size?: "" | "big" | "little"; children: ReactNode; className?: string }) {
  return <Go to={to} className={`btn ${kind} ${size} ${className}`}>{children}</Go>;
}

// ---- pages: a few lines instead of a router
const nav = (to: string, replace: boolean) => { if (stale() && !replace) { location.assign(to); return; } history[replace ? "replaceState" : "pushState"]({}, "", to); dispatchEvent(new Event("go")); if (!replace) scrollTo(0, 0); };
/** Goes to a page. With `art`, a small bunch in a list, that very bunch travels into the page it opens. */
export const go = (to: string, replace = false, art?: HTMLElement | null) => {
  if (!art || !document.startViewTransition || matchMedia("(prefers-reduced-motion: reduce)").matches) return nav(to, replace); art.style.viewTransitionName = "art";
  document.startViewTransition(async () => { flushSync(() => nav(to, replace)); art.style.viewTransitionName = ""; for (let i = 0; i < 30 && !document.querySelector("canvas[style*='view-transition-name']"); i++) await new Promise((r) => setTimeout(r, 16)); });
};
/** What to fetch before a link is followed; the app fills this in. */
export const ahead: { of: (to: string) => void } = { of: () => {} };
export function useRoute() { const [p, set] = useState(location.pathname + location.search); useEffect(() => { const f = () => set(location.pathname + location.search); addEventListener("popstate", f); addEventListener("go", f); return () => { removeEventListener("popstate", f); removeEventListener("go", f); }; }, []); return new URL(p, location.origin); }
export function Go({ to, children, onClick, art, ...p }: { to: string; children: ReactNode; onClick?: () => void; art?: boolean } & Omit<React.AnchorHTMLAttributes<HTMLAnchorElement>, "href" | "onClick">) {
  return <a href={to} {...p} onPointerEnter={() => ahead.of(to)} onFocus={() => ahead.of(to)} onTouchStart={() => ahead.of(to)} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button) return; e.preventDefault(); onClick?.(); go(to, false, art ? e.currentTarget.querySelector<HTMLElement>(".still") : null); }}>{children}</a>;
}

export function Field({ label, why, note, error, hint, children, id }: { label: string; /** A word that needs explaining. */ why?: keyof typeof MEANS; note?: ReactNode; error?: string | null; hint?: ReactNode; children: ReactNode; id?: string }) {
  return <div className="field" id={id}><div className="lab"><span><label htmlFor={id ? id + "-in" : undefined}>{label}</label>{why && <Explain k={why} />}</span>{note && <span className="dim">{note}</span>}</div>{children}{error ? <p className="err" role="alert">{error}</p> : hint ? <p className="hint">{hint}</p> : null}</div>;
}
export function Text({ unit, bad, pre, ...p }: InputHTMLAttributes<HTMLInputElement> & { unit?: ReactNode; bad?: boolean; pre?: ReactNode }) { return <span className={`box ${bad ? "bad" : ""}`}>{pre}<input aria-invalid={bad || undefined} autoComplete="off" {...p} />{unit && <span className="unit">{unit}</span>}</span>; }
/** A number typed as text, so "0." and an empty box behave; reports a number, or 0. */
export function Num({ value, onValue, max = 1e9, dp = 6, ...p }: { value: number; onValue: (n: number) => void; max?: number; dp?: number; unit?: ReactNode; bad?: boolean; id?: string; "aria-label"?: string; placeholder?: string }) {
  const [s, set] = useState(value ? String(value) : ""); const typed = useRef(value);
  useEffect(() => { if (value !== typed.current) { typed.current = value; set(value ? String(+value.toFixed(dp)) : ""); } }, [value, dp]);
  return <Text {...p} inputMode="decimal" className="num" placeholder={p.placeholder ?? "0"} value={s} onChange={(e) => { let t = e.target.value.replace(",", ".").replace(/[^\d.]/g, ""); const i = t.indexOf("."); if (i >= 0) t = t.slice(0, i + 1) + t.slice(i + 1).replace(/\./g, "").slice(0, dp); let n = parseFloat(t) || 0; if (n > max) { n = max; t = String(+max.toFixed(dp)); } typed.current = n; set(t); onValue(n); }} />;
}
export function Tabs<T extends string>({ value, onChange, items, full, cap, big, tiny, seg, sides, label }: { cap?: boolean; seg?: boolean; sides?: boolean; big?: boolean; tiny?: boolean; value: T; onChange: (v: T) => void; items: [T, ReactNode][]; full?: boolean; label: string }) {
  const id = useId(); return <div className={`tabs ${full ? "full" : ""} ${big ? "big" : ""} ${tiny ? "tiny" : ""} ${seg ? "seg" : ""} ${sides ? "sides" : ""}`} role="group" aria-label={label}>{items.map(([k, t]) => <button key={k} type="button" style={cap ? { maxWidth: 132 } : undefined} aria-pressed={k === value} onClick={() => onChange(k)}>{k === value && <motion.span layoutId={id} className="on" transition={{ type: "spring", duration: 0.32, bounce: 0.12 }} />}<span>{t}</span></button>)}</div>;
}
/** beUI's slider: its value shows in a bubble while it is dragged. */
export function Thread({ value, onValue, color, min = 0, max = 100, step = 1, label, text }: { value: number; onValue: (n: number) => void; color?: string; min?: number; max?: number; step?: number; label: string; text?: string }) {
  void text; return <div className="slide-row" style={{ "--c": color ?? "var(--ink)" } as React.CSSProperties}><BubbleSlider value={value} onValueChange={onValue} min={min} max={max} step={step} aria-label={label} format={(v) => `${v}%`} className="h-8 px-2.5 pb-3" /></div>;
}
export function Sheet({ open, onClose, title, children }: { open: boolean; onClose: () => void; title: string; children: ReactNode }) {
  const r = useRef<HTMLDialogElement>(null), h = useId();
  useEffect(() => { const d = r.current!; if (open && !d.open) { d.showModal(); /* the search box, not the close button; on a phone the keyboard waits for a tap */ if (matchMedia("(pointer: fine)").matches) d.querySelector<HTMLElement>("input:not([type=range])")?.focus(); } else if (!open && d.open) d.close(); }, [open]);
  return <dialog ref={r} className="sheet" aria-labelledby={h} onClose={onClose} onClick={(e) => { if (e.target === r.current) onClose(); }}>{open && <><div className="flex items-center justify-between px-6 pt-5 pb-3"><h3 id={h} className="text-xl!">{title}</h3><button type="button" aria-label="Close" onClick={onClose} className="grid size-11 place-items-center rounded-lg -mr-2.5"><X size={20} weight="bold" /></button></div>{children}</>}</dialog>;
}
export function Tok({ src, sym, size = 36 }: { src: string | null | undefined; sym: string; size?: number }) {
  const [bad, set] = useState(false); useEffect(() => set(false), [src]);
  return <span className="tok" style={{ width: size, height: size, fontSize: size * 0.36 }} aria-hidden="true">{src && !bad ? <img src={src} alt="" loading="lazy" decoding="async" width={size} height={size} onError={() => set(true)} /> : (sym.replace(/^(EQ|w|xyz:|\$)/, "").slice(0, 2) || "?").toUpperCase()}</span>;
}
export const Bone = ({ w = "100%", h = 16 }: { w?: number | string; h?: number }) => <span className="bone block" style={{ width: w, height: h }} />;
/** Words that roll to the next ones instead of jumping: a button that says what it is doing. */
export const Roll = ({ children }: { children: string }) => <span className="roll" aria-live="polite"><span key={children}>{children}</span></span>;
/** A number whose digits turn over when it changes. */
export function Tick({ children }: { children: string }) { return <span className="tick"><span className="sr-only" style={{ height: "auto" }}>{children}</span>{[...children].map((c, i, a) => /\d/.test(c) ? <span key={a.length - i} aria-hidden="true"><u>{c}</u><i style={{ transform: `translateY(${-1.1 * +c}em)`, transitionDelay: `${Math.min(6, i) * 24}ms` }}>{[..."0123456789"].map((d) => <b key={d}>{d}</b>)}</i></span> : <span key={"s" + (a.length - i)} aria-hidden="true" style={{ overflow: "visible" }}>{c}</span>)}</span>; }

let push: ((t: { text: string; bad?: boolean }) => void) | null = null;
export const toast = (text: string, bad = false) => push?.({ text, bad });
/** One plain line at the foot of the screen; the next one takes its place. */
export function Toaster() {
  const [t, set] = useState<{ text: string; bad?: boolean; k: number } | null>(null); useEffect(() => { let n = 0, h = 0; push = (x) => { clearTimeout(h); set({ ...x, k: ++n }); h = window.setTimeout(() => set(null), x.bad ? 7000 : 4200); }; return () => { push = null; clearTimeout(h); }; }, []);
  return <div className="toasts" aria-live="polite">{t && <div key={t.k} role="status" className={`toast ${t.bad ? "bad" : ""}`}>{t.text}</div>}</div>;
}

/** Keeps a fault in one part from taking the page with it. Scenery simply goes; a page says what to do. */
export class Safe extends Component<{ children: ReactNode; quiet?: boolean }, { bad: boolean }> {
  state = { bad: false }; static getDerivedStateFromError() { return { bad: true }; } componentDidCatch(e: unknown) { console.error("part failed:", e); }
  render() { return !this.state.bad ? this.props.children : this.props.quiet ? null : <main className="wrap min-h-[60vh] pt-40"><h1>Something broke here</h1><p className="mt-4 mb-8 max-w-[52ch] text-lg">Nothing was sent and nothing was spent. Reload to carry on; what you typed is kept in this browser.</p><Button kind="main" onClick={() => location.reload()}>Reload</Button></main>; }
}
