import { lazy, Suspense, useEffect, useState, type ComponentType } from "react";
import { Wallet } from "./ui/icons"; import { Header, NAV, Pocket } from "./ui/Header"; import { Footer } from "./ui/Footer";
import { NAME } from "./brand/name"; import { MotionConfig } from "motion/react";
import { ahead, Go, Safe, Sheet, Toaster, useRoute } from "./ui/kit";
import { prefetch, Provider, usePosy } from "./store";
import { wallets, type WalletInfo } from "./chain/wallet";
import { plain } from "./chain/core"; import { did, seen } from "./chain/count";
import Home from "./pages/Home"; 
/** A page of its own file. Once that file is here the page shows at once; React would hold a lazy one back for 300 ms. */
function page<P extends object>(get: () => Promise<{ default: ComponentType<P> }>) { let C: ComponentType<P> | null = null; const load = () => get().then((m) => { C = m.default; return m; }), Late = lazy(load) as unknown as ComponentType<P>; return { load, View: (p: P) => { const [V] = useState<ComponentType<P>>(() => C ?? Late); return <V {...p} />; } }; }
const ClubPage = page(() => import("./pages/Club"));
const P1 = page(() => import("./pages/Explore")), P2 = page(() => import("./pages/Launch")), P3 = page(() => import("./pages/Token")), P4 = page(() => import("./pages/Mine")), P5 = page(() => import("./pages/How")), HOME = import.meta.env.DEV || !!import.meta.env.VITE_FORK, P6 = HOME ? page(() => import("./pages/Panel")) : null /* the panel is never in the public site */, P7 = page(() => import("./pages/Manage")), P8 = page(() => import("./pages/Takeovers")), load = { explore: P1.load, launch: P2.load, token: P3.load, mine: P4.load, how: P5.load };
const Explore = P1.View, Launch = P2.View, TokenPage = P3.View, Mine = P4.View, How = P5.View, Panel = P6?.View, Manage = P7.View, Takeovers = P8.View;

// a page is on its way before its link is pressed: its code, and the data it opens with
ahead.of = (to) => { const p = to.split("?")[0], t = /^\/t\/(0x[0-9a-fA-F]{40})$/.exec(p)?.[1].toLowerCase(); if (t) { void load.token(); prefetch(`/api/t/${t}`, `/api/t/${t}/trades`, `/api/t/${t}/activity`); } else if (p === "/club") { void ClubPage.load(); prefetch("/api/club"); } else if (p === "/launch") { void load.launch(); prefetch("/api/pairs", "/api/tokens"); } else if (p === "/explore") { void load.explore(); prefetch("/api/launches?sort=new"); } else if (p === "/me") void load.mine(); else if (p === "/how") void load.how(); };
if (!(navigator as { connection?: { saveData?: boolean } }).connection?.saveData) setTimeout(() => (window.requestIdleCallback ?? setTimeout)(() => { void load.launch(); void load.explore(); void load.token(); void load.mine(); void load.how(); }), 3500);

function Connect() {
  const { asking, ask, connect } = usePosy(), [list, set] = useState<WalletInfo[]>([]), [err, setErr] = useState<string | null>(null), [busy, setBusy] = useState<string | null>(null);
  useEffect(() => { if (!asking) return; setErr(null); setBusy(null); set(wallets()); const h = setTimeout(() => set(wallets()), 250); return () => clearTimeout(h); }, [asking]);
  const here = location.host + location.pathname;
  return <Sheet open={asking} onClose={() => ask(false)} title="Connect a wallet"><div className="grid gap-2 px-4 pb-6">
    {list.map((w) => <button key={w.id} type="button" disabled={!!busy} className="flex min-h-14 items-center gap-4 rounded-lg px-3 text-left font-semibold row-h" onClick={() => { setBusy(w.id); setErr(null); connect(w).then(() => did("wallet")).catch((e) => setErr(plain(e))).finally(() => setBusy(null)); }}>{w.icon ? <img src={w.icon} alt="" width={34} height={34} className="rounded-md" /> : <Wallet size={28} />}<span className="cut">{w.name}</span>{busy === w.id && <span className="dim ml-auto text-sm font-normal">Open your wallet</span>}</button>)}
    {!list.length && <div className="grid gap-4 px-2 pb-1"><p className="soft">This browser has no wallet. On a phone, open this page inside your wallet app. On a computer, add a wallet extension and reload.</p><div className="flex flex-wrap gap-3"><a className="btn plain" href={`https://metamask.app.link/dapp/${here}`}>Open in MetaMask</a><a className="btn plain" href={`https://go.cb-w.com/dapp?cb_url=${encodeURIComponent(location.href)}`}>Open in Coinbase Wallet</a></div></div>}
    {err && <p className="err px-2" role="alert">{err}</p>}
    <p className="dim px-2 pt-2 text-sm">{NAME} never holds your funds or keys. You sign everything in your wallet.</p></div></Sheet>;
}
const Wait = () => <main className="wrap min-h-[80vh] pt-14" aria-busy="true"><span className="bone block h-14 w-72" /></main>;
function Pages() {
  const u = useRoute(), p = u.pathname.replace(/\/+$/, "") || "/", t = /^\/t\/(0x[0-9a-fA-F]{40})$/.exec(p), mg = /^\/manage\/(0x[0-9a-fA-F]{40})$/.exec(p), { house } = usePosy(); useEffect(() => seen(p), [p]);
  if (Panel && p === "/panel") return <><Safe><Suspense fallback={<Wait />}><Panel /></Suspense></Safe><Connect /><Toaster /></>;
  const name = t ? "Token" : mg ? "Manage" : p === "/takeovers" ? "Takeovers" : NAV.find(([x]) => x === p)?.[1]; useEffect(() => { if (!t) document.title = p === "/" ? `${NAME}: launch a coin tied to anything` : name ? `${name} · ${NAME}` : `Not found · ${NAME}`; }, [p, name, t]);
  return <><a className="skip" href="#main">Skip to content</a><Header path={p} />{house?.banner && p !== "/" && <p className="houseline" role="status">{house.banner.text}</p>}
    <div id="main" tabIndex={-1} className="outline-none"><Safe key={p}><Suspense fallback={<Wait />}>{p === "/" ? <Home /> : p === "/explore" ? <Explore /> : p === "/club" ? <ClubPage.View /> : p === "/launch" ? <Launch /> : p === "/me" ? <Mine /> : p === "/how" ? <How /> : p === "/takeovers" ? <Takeovers /> : mg ? <Manage key={mg[1].toLowerCase()} address={mg[1].toLowerCase()} /> : t ? <TokenPage key={t[1].toLowerCase()} address={t[1].toLowerCase()} fresh={u.searchParams.has("new")} /> : <main className="wrap min-h-[62vh] pt-20"><h1 className="disp">Nothing grows here.</h1><p className="mt-8 mb-8 text-lg">The page may have moved, or the link is wrong.</p><Go to="/explore" className="btn plain">See all launches</Go></main>}</Suspense></Safe></div>
    <Footer tall={p === "/"} /><Pocket path={p} /><Connect /><Toaster /></>;
}
export default () => <MotionConfig reducedMotion="user"><Provider><Pages /></Provider></MotionConfig>;
