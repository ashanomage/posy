import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import type { Address } from "viem";
import { CHAIN_ID, type Deployed } from "./chain/core";
import { connect as ask, deployed, forget, pub, resume, toElysium, type Session, type WalletInfo } from "./chain/wallet";
import type { Token } from "./chain/plan";

export type LegView = { address: string; symbol: string; name: string; image: string | null; kind: string; decimals: number; own: boolean; speck: boolean; per?: number; birth?: number; hype?: number | null; weight: number | null };
export type Flag = { hidden: boolean; note: string; featured: boolean } | null;
export type Card = { spark?: number[] | null; id: number; t: number; creator: string; /** What the creator promised of the fees, in hundredths of a percent. */ plan?: { burn: number; hold: number } | null; flag?: Flag; coin: { address: string; name: string; symbol: string; image: string | null; price: number | null; hype: number | null; cap: number | null; change: number | null; vol24: number; trades: number; holders: number; burned: number; burnedPct: number; supply: number } | null; basket: { address: string; name: string; symbol: string; pool: number | null; change: number | null; vol24: number; trades: number; holders: number; value: number | null; supply?: number | null } | null; legs: LegView[] | null; fee: number | null; earned: { creator: number; holders: number; burn: number; floor?: number; posy: number; montra: number; poolHype: number; poolShares: number } };
type Hop = import("./chain/core").Hop;
export type Detail = Card & { steward?: import("./chain/steward").Steward | null; coin: (NonNullable<Card["coin"]> & { description: string; news?: string | null; changed?: number | null; links: Record<"x" | "telegram" | "website" | "discord", string | null>; inBasket: number | null }) | null; basket: (NonNullable<Card["basket"]> & { supply: number; poolHype: number; routes: (Hop[] | null)[] }) | null; split: { to: string; bps: number }[] | null; splitter: string | null; pool: string | null; quote: { address: string; symbol: string; decimals: number; route: Hop[] | null; hype: number | null } | null; tx: string; pending: { hype: number; shares: number }; holders: { coin: { who: string; v: number }[] | null; basket: { who: string; v: number }[] | null }; usedIn: { address: string; symbol: string; name: string; image: string | null }[]; /** The coin's one market, against a composite of many tokens. */ one: { /** Whether the other side has a HYPE pool of its own. */ pool: boolean; /** Whether the launch put locked money in it. */ funded: boolean; /** What the tokens inside charge in their own pools on one trade, as a part of it. */ inside: number; /** The basket on the other side, when it is one that people already have and not one made for this coin. */ basket: { symbol: string; image: string | null } | null; /** Whether other sites can trade it too, and any token inside can pay for it. */ door: boolean; pair: string; symbol: string; name: string; fee: number; opening: number; value: number | null; /** What a share was worth at launch, HYPE. */ start: number | null; routes: (Hop[] | null)[] } | null; parents: { address: string; symbol: string; name: string; image: string | null; posy: boolean }[]; burns: { a: number; b: number; n: number; t: number | null }; hypeUsd: number; floorBps: number; floor: { shares: number; waiting: number; spent: number; each: number } | null; rules: Rules | null };
export type Rules = { address: string; fee: number; toHolders: number; cap: number; opensAt: number; left: number | null; streaming: number; fedTotal: number; feeders: { address: string; symbol: string; name: string; image: string | null; share: number; fed: number }[] };
export type History = { t: number; base: number; fees: number; pool: number | null }[];
export type Activity = { step: number; slots: { t: number; burned: number; traded: number }[]; marks: { t: number; kind: "burn" | "floor"; v: number }[] };
export type Trade = { t: number; tx: string; buy: boolean; coin: boolean; hype: number; amount: number; who: string };
export type Pairs = { open: boolean; epoch: number; tiers: { id: number; total: number; protocol: number }[]; windows: { id: number; seconds: number }[]; launchFee: string; quotes: { address: string; symbol: string; name: string; image: string | null; decimals: number; openTick: number; shape: number; route: Hop[] | null; usd: number | null; tiers: number[]; windows: number[]; recommended: boolean }[] };

/** What a list already told about a launch, so its page can open with its name and its bunch at once. */
export const known = new Map<string, Card>();
let base = ""; deployed.then((d) => { base = d.api; });
export class Missing extends Error {}
export async function api<T>(path: string, signal?: AbortSignal, fresh = false): Promise<T> {
  const d = await deployed; base = d.api; const w = window as unknown as { __first?: Record<string, Promise<Response>> }, early = w.__first?.[path]; if (early) delete w.__first![path]; const r = (early && (await early.catch(() => null))) || (await fetch(base + path, { signal: signal ?? AbortSignal.timeout(25000), ...(fresh ? { cache: "reload" as const } : {}) }));
  if (r.status === 404) throw new Missing(path); if (!r.ok || !r.headers.get("content-type")?.includes("json")) throw new Error("api " + r.status); const j = await r.json(); if (j?.missing) throw new Missing(path); if (Array.isArray(j?.launches)) for (const c of j.launches as Card[]) for (const a of [c.coin?.address, c.basket?.address]) if (a) known.set(a, c); return j;
}
/** The last answer to every question asked in this visit, so going back to a page shows it at once while it is refreshed. */
const last = new Map<string, unknown>(), flying = new Map<string, Promise<unknown>>();
const ask1 = <T,>(path: string, fresh = false): Promise<T> => { let p = flying.get(path) as Promise<T> | undefined; if (!p) { p = api<T>(path, undefined, fresh).then((v) => { if (last.size > 300) last.delete(last.keys().next().value!); last.set(path, v); return v; }).finally(() => flying.delete(path)); flying.set(path, p); } return p; };
/** Ask before it is needed, for example while the pointer rests on a link. */
/** Something has just changed: an answer already on its way may be from before, so one more is asked for after it, and never from the browser's own two-second store. */
const queued = new Map<string, Promise<unknown>>(), anew = <T,>(path: string): Promise<T> => { const f = flying.get(path); if (!f) return ask1<T>(path, true); let q = queued.get(path) as Promise<T> | undefined; if (!q) { q = f.catch(() => 0).then(() => { queued.delete(path); return ask1<T>(path, true); }); queued.set(path, q); } return q; };
export const prefetch = (...paths: string[]) => { for (const p of paths) if (!last.has(p)) ask1(p).catch(() => {}); };
export const peek = <T,>(path: string) => last.get(path) as T | undefined;
/** `soon`: ask again this quickly while there is nothing yet, for a page whose launch is still being indexed. */
/** Load, and keep fresh. The last good answer stays on screen while a new one is fetched or fails. */
export function useApi<T>(path: string | null, every = 0, soon = 0) {
  const [s, set] = useState<{ data: T | null; error: unknown; path: string | null }>(() => (path && last.has(path) ? { data: last.get(path) as T, error: null, path } : { data: null, error: null, path: null })), [n, again] = useState(0);
  useEffect(() => { if (!path) return; let on = true, h = 0; if (last.has(path)) set((o) => (o.path === path ? o : { data: last.get(path) as T, error: null, path })); const run = (first = false) => (first && n ? anew<T>(path) : ask1<T>(path)).then((data) => { if (on) set({ data, error: null, path }); }, (error) => { if (on) set((o) => ({ data: o.path === path ? o.data : null, error, path })); }).finally(() => { const next = soon && !last.has(path) ? soon : every; if (on && next) h = window.setTimeout(() => (document.hidden ? (h = window.setTimeout(() => run(), next)) : run()), next); }); run(true); return () => { on = false; clearTimeout(h); }; }, [path, every, soon, n]);
  const mine = s.path === path; return { data: mine ? s.data : null, error: mine ? s.error : null, loading: !!path && !mine, reload: useCallback(() => again((x) => x + 1), []) };
}
export type StreamEvent = { type: "price"; coin: string; basket: null; t: number } | { type: "trade"; token: string; symbol: string; buy: boolean; q: number; unit: string; t: number; coin: string | null; basket: string | null } | { type: "launch"; coin: string | null; basket: string | null; symbol: string; t: number } | { type: "burn"; coin: string; basket: string | null; symbol: string; burned: number };
export function useStream(f: (e: StreamEvent) => void) {
  const r = useRef(f); r.current = f;
  useEffect(() => { let es: EventSource | null = null, on = true; deployed.then((d) => { if (!on || !d.launcher) return; es = new EventSource(d.api + "/api/stream"); for (const type of ["trade", "launch", "burn", "price"] as const) es.addEventListener(type, (e) => { try { r.current({ type, ...JSON.parse((e as MessageEvent).data) }); } catch { /* skip */ } }); }); return () => { on = false; es?.close(); }; }, []);
}

export type House = { open: boolean; banner: { text: string; t: number } | null };
type Ctx = { house: House | null; d: Deployed | null; me: Session | null; hype: bigint | null; right: boolean; asking: boolean; ask: (open: boolean) => void; connect: (w: WalletInfo) => Promise<void>; leave: () => void; toChain: () => Promise<void>; refresh: () => void; hypeUsd: number };
const C = createContext<Ctx>(null!); export const usePosy = () => useContext(C);
export function Provider({ children }: { children: ReactNode }) {
  const [d, setD] = useState<Deployed | null>(null), [me, setMe] = useState<Session | null>(null), [hype, setHype] = useState<bigint | null>(null), [asking, setAsking] = useState(false), [n, bump] = useState(0);
  const stats = useApi<{ hypeUsd: number; house?: House }>(d?.launcher ? "/api/stats" : null, 30000);
  useEffect(() => { deployed.then(setD, () => setD({ launcher: null, locker: null, works: null, book: null, feeder: null, one: null, door: null, platform: null, platformBps: 1000, fromBlock: 0, builder: null, api: "" })); resume().then((s) => s && setMe(s)); }, []);
  const address = me?.address, provider = me?.provider;
  useEffect(() => { if (!address) { setHype(null); return; } let on = true; const f = () => pub.getBalance({ address: address as Address }).then((b) => on && setHype(b), () => {}); f(); const h = setInterval(f, 12000); return () => { on = false; clearInterval(h); }; }, [address, n]);
  useEffect(() => {
    const p = provider as unknown as { on?: (e: string, f: (x: never) => void) => void; removeListener?: (e: string, f: (x: never) => void) => void } | undefined; if (!p?.on) return;
    const acc = (a: string[]) => { if (!a?.[0]) { forget(); setMe(null); } else setMe((m) => m && { ...m, address: a[0] as Address }); }, ch = (c: string) => setMe((m) => m && { ...m, chain: parseInt(c, 16) });
    p.on("accountsChanged", acc as never); p.on("chainChanged", ch as never); return () => { p.removeListener?.("accountsChanged", acc as never); p.removeListener?.("chainChanged", ch as never); };
  }, [provider]);
  const v = useMemo<Ctx>(() => ({
    d, me, hype, asking, right: me?.chain === CHAIN_ID, ask: setAsking, hypeUsd: stats.data?.hypeUsd ?? 0, house: stats.data?.house ?? null, refresh: () => bump((x) => x + 1),
    connect: async (w) => { const s = await ask(w); if (s) { setMe(s); setAsking(false); if (s.chain !== CHAIN_ID) { await toElysium(s.provider).then(() => setMe((m) => m && { ...m, chain: CHAIN_ID }), () => {}); } } },
    leave: () => { forget(); setMe(null); }, toChain: async () => { if (!me) return; await toElysium(me.provider); setMe((m) => m && { ...m, chain: CHAIN_ID }); },
  }), [d, me, hype, asking, stats.data]);
  return <C.Provider value={v}>{children}</C.Provider>;
}
export type { Token };
