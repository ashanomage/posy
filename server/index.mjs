// Posy's index and API. It reads our own contracts, the coins' and baskets' pools and the splitters straight from the
// chain, keeps them in one SQLite file, and answers the site. It holds no key and signs nothing (the keeper is apart).
//   RPC=… CONFIG=…/posy.json PORT=8797 DB=posy.db node index.mjs
import { createClub } from './club.mjs';
import http from "http"; import fs from "fs"; import path from "path"; import { fileURLToPath } from "url"; import { DatabaseSync } from "node:sqlite";
import { pad, createPublicClient, http as transport, parseEventLogs, keccak256, encodeAbiParameters, parseAbiParameters, getAddress, toEventSelector, numberToHex } from "viem";
import * as C from "../web/src/chain/core.ts"; import { both, MAIN, SPARE } from "../web/src/chain/link.ts"; import { makeHouse } from "./house.mjs";
const here = path.dirname(fileURLToPath(import.meta.url)), lc = C.lc, M = C.MONTRA_API;
const RPC = process.env.RPC ?? MAIN, PORT = +(process.env.PORT ?? 8797), cfg = JSON.parse(fs.readFileSync(process.env.CONFIG ?? path.join(here, "../web/public/posy.json")));
const EMPTY = !cfg.launcher; if (EMPTY) console.log("No contracts in the config yet: Montra's tokens and baskets only, no launches."); // the site before its first launch
// Montra's node takes about 0.4 s for one question or for hundreds, so reads made together travel together: contract reads in one
// multicall, everything else in one batch (50 at most, its own limit).
export const pub = createPublicClient({ chain: { id: C.CHAIN_ID, name: "Elysium", nativeCurrency: { name: "HYPE", symbol: "HYPE", decimals: 18 }, rpcUrls: { default: { http: [RPC] } }, contracts: { multicall3: { address: "0xcA11bde05977b3631167028862bE2a173976CA11" } } }, batch: { multicall: { wait: 6, batchSize: 24576 } }, transport: process.env.RPC ? transport(RPC, { batch: { wait: 8, batchSize: 50 }, retryCount: 5, retryDelay: 700, timeout: 30000 }) : both() });
const db = new DatabaseSync(process.env.DB ?? path.join(here, "posy.db"));
db.exec(`pragma journal_mode=wal; pragma synchronous=normal;
create table if not exists kv(k text primary key, v text);
create table if not exists launch(id integer primary key, tx text, block int, log int, t int, creator text, coin text, basket text, pool text, bpool text, splitter text, quote text, meta text, unique(tx,log));
create index if not exists lc on launch(coin); create index if not exists lb on launch(basket); create index if not exists lw on launch(creator);
create table if not exists swap(block int, log int, tx text, t int, pool text, buy int, q real, a real, price real, who text, fee real, protocol real, primary key(block,log)) without rowid;
create index if not exists sp on swap(pool,t);
create table if not exists lp(id text primary key, pool text) without rowid;
create table if not exists bal(token text, who text, v text, primary key(token,who)) without rowid;
create table if not exists ev(block int, log int, tx text, t int, kind text, launch int, who text, a real, b real, primary key(block,log)) without rowid;
create index if not exists el on ev(launch,kind);
create table if not exists hist(launch int, t int, base real, fees real, pool real, primary key(launch,t)) without rowid;
create table if not exists line(coin text, owner text, rules text, share int, fed real default 0, on_ int, primary key(coin,owner)) without rowid;`);
const q = (s) => { const p = db.prepare(s); return { all: (...a) => p.all(...a), get: (...a) => p.get(...a), run: (...a) => p.run(...a) }; };
const Q = {
  kv: q("select v from kv where k=?"), set: q("insert or replace into kv values(?,?)"),
  addL: q("insert or ignore into launch(tx,block,log,t,creator,coin,basket,pool,bpool,splitter,quote,meta) values(?,?,?,?,?,?,?,?,?,?,?,?)"), launches: q("select * from launch order by id desc"),
  byAddr: q("select * from launch where coin=? or basket=? limit 1"), addS: q("insert or replace into swap values(?,?,?,?,?,?,?,?,?,?,?,?)"), addE: q("insert or ignore into ev values(?,?,?,?,?,?,?,?,?)"),
  bal: q("select v from bal where token=? and who=?"), setBal: q("insert or replace into bal values(?,?,?)"), delBal: q("delete from bal where token=? and who=?"),
  holders: q("select who,v from bal where token=? and who not in (select value from json_each(?))"),
  holderN: q("select count(*) n from bal where token=? and who not in (select value from json_each(?))"),
  vol: q("select coalesce(sum(q),0) v, count(*) n, max(t) t from swap where pool=? and t>=?"), last: q("select price,t from swap where pool=? order by block desc, log desc limit 1"), at: q("select price from swap where pool=? and t<=? order by block desc, log desc limit 1"), first: q("select price from swap where pool=? order by block, log limit 1"),
  fees: q("select coalesce(sum(fee),0) f, coalesce(sum(protocol),0) p from swap where pool=?"), swaps: q("select * from swap where pool=? and t>=? order by block,log"), trades: q("select * from swap where pool in (?,?) order by block desc, log desc limit ?"),
  byPair: q("select * from launch where quote=? and basket is null and coin is not null limit 1"), near: q("select t,base+fees v from hist where launch=? and t<=? order by t desc limit 1"), firstN: q("select t,base+fees v from hist where launch=? order by t limit 1"), tradesOf: q("select * from swap where pool in (select value from json_each(?)) order by block desc, log desc limit ?"),
  sum: q("select coalesce(sum(a),0) a, coalesce(sum(b),0) b, count(*) n, max(t) t from ev where launch=? and kind=?"),
  hist: q("select t,base,fees,pool from hist where launch=? and t>=? order by t"), addH: q("insert or replace into hist values(?,?,?,?,?)"), lastH: q("select max(t) t from hist where launch=?"), kind: q("select t,a,b from ev where launch=? and kind=? order by t"),
  point: q("insert into line(coin,owner,rules,share,on_) values(?,?,?,?,1) on conflict(coin,owner) do update set rules=excluded.rules, share=excluded.share, on_=1"), fed: q("update line set fed=fed+? where coin=? and rules=? and on_=1"), off: q("update line set on_=0 where coin=?"), lines: q("select * from line where rules=? and on_=1"),
  addLp: q("insert or ignore into lp values(?,?)"), lpOf: q("select id from lp where pool=? order by cast(id as integer) desc limit 400"),
  recent: q("select * from ev order by block desc, log desc limit ?"),
};
const key = (h) => keccak256(encodeAbiParameters(parseAbiParameters("address,address,uint24,int24,address"), [h.currency0, h.currency1, h.fee, h.tickSpacing, h.hooks]));
const slotOf = (id) => keccak256(encodeAbiParameters(parseAbiParameters("bytes32,uint256"), [id, 6n]));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
/** Remember an answer. After `ms` the old one is still given at once while a fresh one is fetched behind it (up to 20 times `ms`).
 *  disk: also kept in the database for that many days, so a restart or a quiet night never makes a visitor wait.
 *  .drop(...args) forgets it; .renew(...args) starts a fresh one now, and whoever asks waits for that one. */
const memo = (fn, ms, { disk, days = 7 } = {}) => {
  const m = new Map(), keyOf = (a) => a.map((x) => x?.id ?? x).join("|"), D = (k) => `d:${disk}:${k}`;
  const go = (k, a, old, wait) => {
    const e = { t: Date.now(), v: old?.v, has: !wait && old?.has };
    e.p = Promise.resolve(fn(...a)).then((v) => { e.v = v; e.has = true; if (v == null) setTimeout(() => m.get(k) === e && m.delete(k), 15000).unref(); else if (disk) Q.set.run(D(k), JSON.stringify({ t: e.t, v })); return v; }, (x) => { if (m.get(k) === e) { if (old?.has) m.set(k, { ...old, t: Date.now() - ms * 0.7 }); else m.delete(k); } if (wait && old?.has) return old.v; throw x; });
    e.p.catch(() => 0); m.set(k, e); return e;
  };
  const load = (k) => { const x = disk && Q.kv.get(D(k))?.v; if (!x) return; const { t, v } = JSON.parse(x); if (Date.now() - t > days * 864e5) return; const e = { t, v, has: true }; m.set(k, e); return e; };
  const f = (...a) => { const k = keyOf(a), h = m.get(k) ?? load(k), age = h && Date.now() - h.t; if (h && age < ms) return h.has ? Promise.resolve(h.v) : h.p; if (h && !h.has) return h.p; if (h && (disk || age < ms * 20)) { go(k, a, h); return Promise.resolve(h.v); } if (m.size > 4000) m.delete(m.keys().next().value); return go(k, a).p; };
  f.put = (v, ...a) => { const k = keyOf(a); if (!m.get(k)?.has) m.set(k, { t: Date.now(), v, has: true }); }; f.drop = (...a) => m.delete(keyOf(a)); f.renew = (...a) => { const k = keyOf(a); return go(k, a, m.get(k), true).p.catch(() => null); }; return f;
};
/** Montra's website service slows down for everybody when many questions arrive at once: eight at a time. */
let busyM = 0; const lineM = [], gate = async (f) => { if (busyM >= 8) await new Promise((ok) => lineM.push(ok)); else busyM++; try { return await f(); } finally { const n = lineM.shift(); n ? n() : busyM--; } };
let montraUp = null; const get = async (p, tries = 3) => { for (let i = 0; ; i++) { const r = await gate(() => fetch(M + p, { signal: AbortSignal.timeout(12000) })).catch(() => null); if (r?.ok) { montraUp = true; return r.json(); } if (!r || r.status === 404 || r.status >= 500) montraUp = false; if (r && r.status < 429) throw new Error(`Montra ${r.status}`); if (i >= tries) throw new Error("Montra is busy"); await sleep(600 * 2 ** i); } };
const rd = (address, abi, functionName, args = []) => pub.readContract({ address, abi, functionName, args });

// ---- tokens anyone can tie a coin to
const LOGO = { WHYPE: "HYPE.svg", kHYPE: null, KNTQ: "KNTQ.svg", USDC: "USDC.svg", wNVDAx: "wNVDAx.svg", wSPYx: "wSPYx.svg", wQQQx: "wQQQx.png" };
const TRADFI = /^(EQ[A-Z]{2,5}|w[A-Z]{2,5}x|xyz:.*)$/;
/** A launched coin may copy a real token's ticker. It never gets that token's name, logo or place: its ticker is shown as what it is. */
const honest = (symbol, made) => (made && symbol in NAMES ? `${symbol} (coin)` : symbol);
const asToken = (x) => {
  const made = !!x.launch || x.kind === "launch" || x.kind === "composite", a = made ? { ...x, symbol: honest(x.symbol, true) } : x;
  const kind = a.kind === "composite" ? "basket" : a.launch || a.kind === "launch" ? "coin" : TRADFI.test(a.symbol) ? "stock" : "crypto";
  const file = a.symbol in LOGO ? LOGO[a.symbol] : TRADFI.test(a.symbol) && fs.existsSync(path.join(process.env.LOGOS ?? path.join(here, "../web/public/logos"), a.symbol + ".svg")) ? a.symbol + ".svg" : null;
  return { address: lc(a.address), symbol: a.symbol, name: NAMES[a.symbol] ?? a.name ?? a.symbol, decimals: a.decimals, kind, usd: a.usd ?? null, hype: null, image: file ? "/logos/" + file : a.imageUrl ?? null, route: a.route?.hops?.map(({ currency0, currency1, fee, tickSpacing, hooks }) => ({ currency0, currency1, fee, tickSpacing, hooks })) ?? null, rewardAsset: a.rewardAsset ?? null, depthHype: null };
};
const NAMES = { WHYPE: "Hyperliquid", kHYPE: "Kinetiq staked HYPE", KNTQ: "Kinetiq", UBTC: "Bitcoin", USDC: "US dollar", wNVDAx: "NVIDIA", wSPYx: "S&P 500", wQQQx: "Nasdaq-100", EQTSLA: "Tesla", EQSPCX: "SpaceX", EQANT: "Anthropic", EQNVDA: "NVIDIA", EQMU: "Micron", EQSPY: "S&P 500", EQMETA: "Meta", EQQQQ: "Nasdaq-100", EQAMZN: "Amazon", EQGOOG: "Alphabet", EQAAPL: "Apple", EQMSFT: "Microsoft", "xyz:NVDA3L": "NVIDIA, 3x", "xyz:ANT3L": "Anthropic, 3x" };
let hypeUsd = +(Q.kv.get("hypeUsd")?.v ?? 0);
const base = memo(async () => { const a = (await get("/api/composites/assets?limit=100")).assets; hypeUsd = a.find((x) => x.symbol === "WHYPE")?.usd ?? hypeUsd; Q.set.run("hypeUsd", String(hypeUsd)); return a.filter((x) => !x.blocked).map(asToken); }, 45000, { disk: "base" });
const slots = (list) => rd(C.PM, C.PM_ABI, "extsload", [list]);
/** What a basket holds, in the order its contract keeps, with a way to buy each: enough to make its shares when no pool sells them. */
const partsOf = memo(async (a) => { const list = await rd(a, C.COMPOSITE_ABI, "assets"); return Promise.all(list.map(async (x) => { const t = lc(x) === lc(C.WHYPE) ? null : await asset(x).catch(() => null), rules = !t && lc(x) !== lc(C.WHYPE) ? cfg.book && await rd(cfg.book, C.BOOK_ABI, "isGhost", [x]).catch(() => false) : false; return { address: lc(x), symbol: rules ? "RULES" : t?.symbol ?? "WHYPE", kind: rules ? "rules" : t?.kind ?? "crypto", route: rules || lc(x) === lc(C.WHYPE) ? [] : t?.route ?? null }; })); }, 600000, { disk: "parts" });
const canMake = (parts) => !!parts?.length && parts.every((p) => p.kind === "rules" || p.address === lc(C.WHYPE) || C.usable(p.route));
/** A basket can be tied when a pool really sells it, or when its shares can be made from what it holds. A pool with nothing in it is no way in. */
const withParts = async (t) => { if (!t || t.kind !== "basket" || t.parts) return t; const [parts, m] = await Promise.all([partsOf(t.address).catch(() => null), t.route ? poolMid(t.address).catch(() => null) : null]), route = t.route && !(m && (m.depth ?? 0) < 0.02) ? t.route : null; return canMake(parts) ? { ...t, route, parts } : { ...t, route }; };
const tieable = (t) => !!t && (t.address === lc(C.WHYPE) || C.usable(t.route) || !!t.parts);
/** Other people's baskets can be tied too, when they trade in a plain pool Montra follows. */
const withPool = async (t) => { if (!t || t.kind !== "basket" || t.route || t.posy) return t; const c = await get("/api/composites/" + t.address).catch(() => null), p = c?.pools?.find((x) => x.main); return { ...t, name: c?.name ?? t.name, usd: c?.value?.usd ?? t.usd, image: c?.imageUrl ?? t.image, route: p ? [{ currency0: C.NATIVE, currency1: getAddress(t.address), fee: p.fee, tickSpacing: p.tickSpacing, hooks: C.NATIVE }] : null }; };
const lookup = memo(async (a) => { const r = (await get(`/api/composites/assets?search=${a}&limit=5`)).assets.find((x) => lc(x.address) === a); return r ? withPool(asToken(r)) : null; }, 600000, { disk: "asset" });
const asset = async (addr) => { const a = lc(addr); return (await base()).find((x) => x.address === a) ?? (Q.byAddr.get(a, a) ? own(a) : null) ?? (await lookup(a).catch(() => null)) ?? own(a); };
/** Our own coins and baskets, as tokens another basket can hold. */
function own(a) {
  const l = Q.byAddr.get(a, a); if (!l) { const o = Q.byPair.get(a), m = o && JSON.parse(o.meta); return m?.one ? { address: a, symbol: honest(m.quoteSymbol, true), name: m.quoteName, decimals: 18, kind: "basket", usd: null, hype: null, image: null, route: null, rewardAsset: null, depthHype: null, posy: true, made: true } : null; } const m = JSON.parse(l.meta), coin = l.coin === a;
  if (!coin) return l.bpool && m.poolHype > 0 ? { address: a, symbol: honest(m.basket.symbol, true), name: m.basket.name, decimals: 18, kind: "basket", usd: null, hype: null, image: m.coin?.image ?? null, route: [C.basketPool(getAddress(a))], rewardAsset: null, depthHype: null, posy: true } : null;
  return { address: a, symbol: honest(m.coin.symbol, true), name: m.coin.name, decimals: 18, kind: "coin", usd: null, hype: null, image: m.coin.image, route: m.one ? null : m.quoteRoute ? [...m.quoteRoute, C.coinPool(getAddress(a), getAddress(l.quote))] : [C.coinPool(getAddress(a), C.NATIVE)], rewardAsset: l.quote, depthHype: null, posy: true };
}
/** A token's price in HYPE, from the pools a buyer would go through, plus how deep the thinnest one is. */
const decOf = memo(async (a) => (C.isNative(a) ? 18 : Number(await rd(a, C.TOKEN_ABI, "decimals"))), 36e7, { disk: "dec", days: 90 });
const mid = memo(async (addr) => {
  const a0 = lc(addr), b0 = a0 === lc(C.WHYPE) || C.isNative(a0) ? null : await asset(a0).catch(() => null); if (b0?.kind !== "basket") return poolMid(addr);
  // a basket is worth what it holds; its own pool, often a small one, only says what somebody last paid
  const pool = await poolMid(addr).catch(() => ({ hype: null, depth: null })), parts = await partsOf(a0).catch(() => null), per = parts && (await rd(a0, C.COMPOSITE_ABI, "previewRedeem", [10n ** 18n]).catch(() => null)); if (!per) return pool;
  const v = await Promise.all(parts.map(async (p, i) => { if (p.kind === "rules") return 0; const m = await mid(p.address).catch(() => null); return m?.hype == null ? null : (m.hype * Number(per[i])) / 10 ** (await decOf(p.address)); }));
  return v.every((x) => x != null) ? { hype: v.reduce((x, y) => x + y, 0), depth: pool.depth } : pool;
}, 4000);
const poolMid = memo(async (addr) => {
  const a = lc(addr); if (a === lc(C.WHYPE) || C.isNative(a)) return { hype: 1, depth: null };
  const t = await asset(a); if (!C.usable(t?.route)) return { hype: t?.usd && hypeUsd ? t.usd / hypeUsd : null, depth: null };
  const raw = await slots(t.route.flatMap((h) => { const s = BigInt(slotOf(key(h))); return [numberToHex(s, { size: 32 }), numberToHex(s + 3n, { size: 32 })]; }));
  let cur = lc(C.NATIVE), per = 1, depth = Infinity; // per: tokens for one HYPE
  for (let i = 0; i < t.route.length; i++) {
    const h = t.route[i], s = Number(BigInt(raw[i * 2]) & ((1n << 160n) - 1n)) / 2 ** 96, L = Number(BigInt(raw[i * 2 + 1]) & ((1n << 128n) - 1n)), zero = lc(h.currency0) === cur, next = zero ? h.currency1 : h.currency0, [d0, d1] = await Promise.all([decOf(cur), decOf(next)]);
    const reserve = (zero ? L / s : L * s) / 10 ** d0 / per; depth = Math.min(depth, reserve * 0.0247); // HYPE that moves this pool 5%
    per *= (zero ? s * s : 1 / (s * s)) * 10 ** (d0 - d1); cur = lc(next);
  }
  return { hype: per > 0 && isFinite(per) ? 1 / per : null, depth: isFinite(depth) ? depth : null };
}, 4000);
/** What the pools between HYPE and a token charge for one trade, as a part of it. A Montra pool says its own rate. */
const rateOf = memo(async (h) => (h.fee === 0x800000 ? Number(await rd(h.hooks, C.HOOK_ABI, "currentBuyFeeRate", [key(h)])) : h.fee) / 1e6, 6e5), feeOf = async (route) => { if (!route?.length) return 0; const f = await Promise.all(route.map((h) => rateOf({ ...h, id: key(h) }).catch(() => 0))); return 1 - f.reduce((a, x) => a * (1 - x), 1); };
const priced = async (t) => { const m = await mid(t.address).catch(() => ({ hype: null, depth: null })); const hype = m.hype ?? (t.usd && hypeUsd ? t.usd / hypeUsd : null); return { ...t, hype, usd: m.hype && hypeUsd ? m.hype * hypeUsd : t.usd ?? null, depthHype: m.depth, fee: await feeOf(t.route) }; };
/** For lists: the pool price if it comes quickly, else Montra's own figure now and the pool's on the next ask. */
const soonPriced = (t) => Promise.race([priced(t), sleep(1200).then(() => ({ ...t, hype: t.usd && hypeUsd ? t.usd / hypeUsd : null }))]);
const within = (p, ms, other) => Promise.race([p, sleep(ms).then(() => other)]);

// ---- reading the chain
const times = new Map(); const timeOf = async (n) => { if (times.has(n)) return times.get(n); const t = Number((await pub.getBlock({ blockNumber: BigInt(n) })).timestamp) * 1000; times.set(n, t); if (times.size > 5000) times.delete(times.keys().next().value); return t; };
const senderOf = memo(async (tx) => lc((await pub.getTransaction({ hash: tx })).from), 6e5);
const streams = new Set(); const say = (type, data) => { const s = `event: ${type}\ndata: ${JSON.stringify(data)}\n\n`; for (const r of streams) r.write(s); };
const http4 = (u) => (typeof u === "string" && /^https?:\/\//.test(u) ? u : typeof u === "string" && /^(www\.)?[\w-]+(\.[\w-]+)+(\/|$)/.test(u) ? "https://" + u : null);
const picture = (u) => { if (!u) return null; const m = /^ipfs:\/\/(.+)/.exec(u); return m ? `${M}/ipfs/${m[1]}` : http4(u); };

/** A one-market coin: the coin, and the composite its only market is against. */
async function addOne(log, made, by) {
  const { coin, pair, poolId, fee, supply, opening } = log.args, p = lc(pair), [name, symbol, uri, pname, psym, assets, per, t] = await Promise.all([rd(coin, C.COIN_ABI, "name"), rd(coin, C.COIN_ABI, "symbol"), rd(coin, C.COIN_ABI, "metadataURI"), rd(pair, C.TOKEN_ABI, "name"), rd(pair, C.TOKEN_ABI, "symbol"), rd(pair, C.COMPOSITE_ABI, "assets"), rd(pair, C.COMPOSITE_ABI, "previewRedeem", [10n ** 18n]), timeOf(Number(log.blockNumber))]), creator = by ?? log.args.creator; // a launch with a fee plan goes through a contract of ours, which says who it was for
  const own_ = /[?&]n=([0-9a-f]{16})$/.exec(uri)?.[1], info = own_ ? kept(own_, true) ?? {} : {}, url = (u) => (typeof u === "string" && u.length < 300 ? http4(u) : null);
  const legs = await Promise.all(assets.map(async (a, i) => { const k = await asset(a).catch(() => null), [sy, de] = k ? [k.symbol, k.decimals] : lc(a) === lc(C.WHYPE) ? ["WHYPE", 18] : await Promise.all([rd(a, C.TOKEN_ABI, "symbol").catch(() => "?"), decOf(a)]); return { address: lc(a), symbol: sy, name: k?.name ?? sy, image: k?.image ?? null, kind: k?.kind ?? "crypto", decimals: de, own: false, speck: per[i] <= 10_000_000n }; }));
  // the door is offered only when it leads through pools we know: a creator who launched by hand could have put a trap on the way
  const [way, , , ways] = cfg.door ? await rd(cfg.door, C.DOOR_ABI, "wayOf", [coin]) : [C.NATIVE, 0, 0n, []], sane = await Promise.all(ways.map(async (r, i) => { const ok = new Set([C.NATIVE, C.HOOK, ...((await asset(assets[i]).catch(() => null))?.route ?? []).map((h) => h.hooks)].map(lc)); return r.every((k) => ok.has(lc(k.hooks))); })), door = lc(way) === p && sane.every(Boolean);
  // the pool the other side got for itself in the same transaction, if the launch gave it one
  const side = cfg.locker ? await rd(cfg.locker, C.LOCKER_ABI, "locks", [pair]).then((x) => x[3] > 0n, () => false) : false;
  const meta = { one: true, made, door, side, fee: Number(fee), opening: Number(opening) / 1e18, quoteSymbol: psym, quoteName: pname, quoteDecimals: 18, quoteRoute: null, floorBps: 0, split: [{ to: lc(creator), bps: 10000 - Math.round((C.ONE_CUT * 10000) / Number(fee)) }, { to: lc(cfg.platform), bps: Math.round((C.ONE_CUT * 10000) / Number(fee)) }], coin: { name, symbol, image: picture(info.image), description: String(info.description ?? "").slice(0, 600), links: { x: url(info.x), telegram: url(info.telegram), website: url(info.website), discord: null }, supply: Number(supply) / 1e18 }, legs, birth: per.map((v, i) => Number(v) / 10 ** legs[i].decimals) };
  Q.addL.run(log.transactionHash, Number(log.blockNumber), log.logIndex, t, lc(creator), lc(coin), null, lc(poolId), null, null, p, JSON.stringify(meta));
  say("launch", { coin: lc(coin), basket: null, symbol, t }); const l = Q.byAddr.get(lc(coin), lc(coin)); house.dress(l); await noteOne(l, t).catch(() => 0);
}
/** Pictures and words of coins launched here are kept by this server, by what they are: the name of a file is its own hash. */
const KEEP = process.env.KEEP ?? path.join(here, "kept"), kept = (n, json) => { const f = path.join(KEEP, n); if (!/^[0-9a-f]{16}$/.test(n) || !fs.existsSync(f)) return null; const b = fs.readFileSync(f); if (!json) return b; try { return JSON.parse(b.toString("utf8")); } catch { return null; } };
const kindOf = (b) => (b[0] === 0x89 && b[1] === 0x50 ? "image/png" : b[0] === 0xff && b[1] === 0xd8 ? "image/jpeg" : b.subarray(0, 4).toString("latin1") === "GIF8" ? "image/gif" : b.subarray(0, 4).toString("latin1") === "RIFF" && b.subarray(8, 12).toString("latin1") === "WEBP" ? "image/webp" : null);
const asks = new Map(); setInterval(() => asks.clear(), 36e5).unref(); let keptBytes = null;
async function keepIt(rq, rs) {
  const say_ = (c, j) => { rs.writeHead(c, { "content-type": "application/json" }); rs.end(JSON.stringify(j)); }, who = String(rq.headers["x-forwarded-for"] ?? rq.socket.remoteAddress).split(",").pop().trim(), n = (asks.get(who) ?? 0) + 1; asks.set(who, n); if (n > (cfg.fork ? 5000 : 300)) return say_(429, { error: "Too many for now" });
  const parts = []; let size = 0; for await (const c of rq) { size += c.length; if (size > 2_000_000) { say_(413, { error: "That picture is too big. Two megabytes at most." }); rq.destroy(); return; } parts.push(c); }
  const b = Buffer.concat(parts), type = kindOf(b); if (!type) { let j; try { j = JSON.parse(b.toString("utf8")); } catch { /* neither */ } if (!j || typeof j !== "object" || size > 5000) return say_(415, { error: "Only PNG, JPG, GIF or WebP pictures" }); }
  fs.mkdirSync(KEEP, { recursive: true }); keptBytes ??= fs.readdirSync(KEEP).reduce((a, f) => a + fs.statSync(path.join(KEEP, f)).size, 0); if (keptBytes > 3e9) return say_(507, { error: "No room for now" });
  const h = keccak256(b).slice(2, 18), f = path.join(KEEP, h); if (!fs.existsSync(f)) { fs.writeFileSync(f, b); keptBytes += b.length; } say_(200, { n: h });
}
async function addLaunch(log) {
  const { creator, coin, basket, poolId, shares, poolHype, rules } = log.args, hasCoin = !C.isNative(coin), hasBasket = !C.isNative(basket), meta = { poolHype: Number(poolHype) / 1e18, shares: Number(shares) / 1e18 };
  let splitter = null, quote = lc(C.NATIVE);
  // everything that can be asked now is asked now: a new launch should have its page within a breath
  const when = timeOf(Number(log.blockNumber)), job = hasCoin ? rd(cfg.works, C.WORKS_ABI, "jobs", [coin]) : null, inside = hasBasket ? Promise.all([rd(basket, C.TOKEN_ABI, "name"), rd(basket, C.TOKEN_ABI, "symbol"), rd(basket, C.COMPOSITE_ABI, "assets"), rd(basket, C.COMPOSITE_ABI, "previewRedeem", [10n ** 18n])]) : null, ruleP = rules && !C.isNative(rules) ? Promise.all(["fee", "toHolders", "cap", "opensAt"].map((f) => rd(rules, C.RULES_ABI, f))) : null; for (const p of [when, job, inside, ruleP]) p?.catch(() => 0);
  if (hasCoin) {
    const [name, symbol, info, asset_, rec, tax, supply] = await Promise.all([rd(coin, C.TOKEN_ABI, "name"), rd(coin, C.TOKEN_ABI, "symbol"), rd(coin, C.TOKEN_ABI, "getTokenInfo").catch(() => ["", "", "", {}]), rd(coin, C.TOKEN_ABI, "rewardAsset"), rd(C.HOOK, C.HOOK_ABI, "recipientOf", [poolId]), rd(coin, C.TOKEN_ABI, "taxRatePips"), rd(coin, C.TOKEN_ABI, "totalSupply")]);
    quote = lc(asset_); const s = info[3] ?? {}; meta.coin = { name, symbol, image: picture(info[1]), description: info[2], links: { x: http4(s.twitter) ?? (/^@?\w{2,15}$/.test(s.twitter ?? "") ? "https://x.com/" + s.twitter.replace("@", "") : null), telegram: http4(s.telegram), website: http4(s.website), discord: http4(s.discord) }, supply: Number(supply) / 1e18 }; meta.fee = Number(tax);
    if (!C.isNative(quote)) { const a = await asset(quote); meta.quoteSymbol = a?.symbol ?? "?"; meta.quoteRoute = a?.route ?? null; meta.quoteDecimals = await decOf(quote); } else { meta.quoteSymbol = "HYPE"; meta.quoteDecimals = 18; }
    const code = await pub.getCode({ address: rec }).catch(() => null);
    if (code && code !== "0x" && !code.startsWith("0xef0100")) { splitter = lc(rec); const [r, w] = await Promise.all([rd(rec, C.SPLITTER_ABI, "recipients"), rd(rec, C.SPLITTER_ABI, "shares")]); meta.split = r.map((x, i) => ({ to: lc(x), bps: Number(w[i]) })); }
    else meta.split = [{ to: lc(rec), bps: 10000 }];
    meta.floorBps = Number((await job)[2]);
  }
  if (hasBasket) {
    const [name, symbol, assets, per] = await inside;
    const ghost = rules && !C.isNative(rules) ? lc(rules) : null; if (ghost) { const [fee, toHolders, cap, opensAt] = await ruleP; meta.rules = { address: ghost, fee: Number(fee) / 1e18, toHolders: Number(toHolders), cap: Number(cap) / 1e18, opensAt: Number(opensAt) * 1000 }; }
    const legs = await Promise.all(assets.map(async (a, i) => { if (lc(a) === ghost) return { address: ghost, symbol: "RULES", name: "The basket's rules", image: null, kind: "rules", decimals: 18, own: false, speck: true }; if (hasCoin && lc(a) === lc(coin)) return { address: lc(a), symbol: meta.coin.symbol, name: meta.coin.name, image: meta.coin.image, kind: "coin", decimals: 18, own: true, speck: false }; const t = await asset(a).catch(() => null); const [sy, de] = t ? [t.symbol, t.decimals] : await Promise.all([rd(a, C.TOKEN_ABI, "symbol").catch(() => "?"), decOf(a)]); return { address: lc(a), symbol: sy, name: t?.name ?? sy, image: t?.image ?? null, kind: t?.kind ?? "crypto", decimals: de, own: false, speck: per[i] <= 10_000_000n }; }));
    meta.basket = { name, symbol }; meta.legs = legs; meta.birth = per.map((v, i) => Number(v) / 10 ** legs[i].decimals);
  }
  const t = await when;
  Q.addL.run(log.transactionHash, Number(log.blockNumber), log.logIndex, t, lc(creator), hasCoin ? lc(coin) : null, hasBasket ? lc(basket) : null, hasCoin ? lc(poolId) : null, hasBasket ? key(C.basketPool(getAddress(basket))) : null, splitter, quote, JSON.stringify(meta));
  say("launch", { coin: hasCoin ? lc(coin) : null, basket: hasBasket ? lc(basket) : null, symbol: meta.coin?.symbol ?? meta.basket?.symbol, t });
}
const chunk = (a, n) => Array.from({ length: Math.ceil(a.length / n) }, (_, i) => a.slice(i * n, i * n + n));
const MODI = toEventSelector("ModifyLiquidity(bytes32,address,int24,int24,int256,bytes32)"), SWAP = toEventSelector(C.PM_ABI[0]), ACCR = toEventSelector(C.HOOK_ABI.find((x) => x.name === "FeeAccrued")), XFER = toEventSelector(C.TOKEN_ABI.find((x) => x.type === "event"));
const logs = async (address, topics, from, to) => (await pub.request({ method: "eth_getLogs", params: [{ address, topics, fromBlock: numberToHex(from), toBlock: numberToHex(to) }] })).map((l) => ({ ...l, blockNumber: BigInt(l.blockNumber), logIndex: Number(l.logIndex) }));
const bySplit = () => new Map(Q.launches.all().filter((l) => l.splitter).map((l) => [l.splitter, l]));

/** The pools that price what one-market coins are paired with: pool -> { the tokens it prices, the coins that move with it }. */
const watched = memo(async () => {
  const out = new Map(), add = (route, tok, coin) => { for (const h of route ?? []) { const k = key(h), e = out.get(k) ?? out.set(k, { toks: new Set(), coins: new Set() }).get(k); tok.forEach((t) => e.toks.add(t)); e.coins.add(coin); } };
  for (const l of Q.launches.all()) { const m = JSON.parse(l.meta); if (!m.one) continue; for (const x of m.legs) { if (x.kind === "rules" || x.address === lc(C.WHYPE)) continue; const t = await asset(x.address).catch(() => null); add(t?.route, [x.address], l.coin); if (t?.kind === "basket") for (const q of await partsOf(x.address).catch(() => [])) add(q.route, [q.address, x.address], l.coin); } }
  return out;
}, 20000);
/** Somebody traded one of those tokens: price it again now, and tell whoever is looking, without waiting for the next round. */
async function ripple(from, to, written) {
  const W = await watched(), ids = [...W.keys()]; if (!ids.length) return; const hit = (await Promise.all(chunk(ids, 90).map((c) => logs(C.PM, [SWAP, c], from, to)))).flat(), coins = new Set(), toks = new Set(); for (const x of hit) { const e = W.get(lc(x.topics[1])); e?.coins.forEach((c) => coins.add(c)); e?.toks.forEach((t) => toks.add(t)); } if (!coins.size) return;
  await written; // the same block may hold a trade of the coin itself: it must be in the books before a price is made of both
  for (const t of toks) { mid.drop(t); poolMid.drop(t); } const L = [...coins].map((c) => Q.byAddr.get(c, c)).filter(Boolean); for (const l of L) { mid.drop(l.quote); weights.drop(l); } await Promise.all(L.map(async (l) => { await noteOne(l); await detailOf.renew(l); say("price", { coin: l.coin, basket: null, t: Date.now() }); })); cardsNow.renew();
}

async function step(from, to) {
  const mine = await logs([cfg.launcher, cfg.locker, cfg.works, cfg.feeder, cfg.one, cfg.start, cfg.steward].filter(Boolean), [], from, to);
  for (const l of parseEventLogs({ abi: C.LAUNCHER_ABI, eventName: "Launched", logs: mine.filter((x) => lc(x.address) === lc(cfg.launcher)) })) if (lc(l.args.creator) !== lc(cfg.one ?? "")) await addLaunch(l); // the other side of a one-market coin is not a launch of its own
  if (cfg.one) for (const e of parseEventLogs({ abi: C.ONE_ABI, eventName: "Launched", logs: mine.filter((x) => lc(x.address) === lc(cfg.one)) })) await addOne(e, parseEventLogs({ abi: C.LAUNCHER_ABI, eventName: "Launched", logs: mine }).some((x) => x.transactionHash === e.transactionHash && lc(x.args.basket) === lc(e.args.pair)), cfg.start && lc(e.args.creator) === lc(cfg.start) ? parseEventLogs({ abi: C.START_ABI, eventName: "Started", logs: mine.filter((x) => lc(x.address) === lc(cfg.start)) }).find((x) => lc(x.args.coin) === lc(e.args.coin))?.args.creator : undefined);
  const all = Q.launches.all(); if (!all.length) return;
  const pools = new Map(); for (const l of all) { const m = JSON.parse(l.meta); if (l.pool) pools.set(l.pool, { l, coin: true, qd: m.quoteDecimals, first: BigInt(l.quote) < BigInt(l.coin), cut: m.one ? m.fee / 1e6 : 0 }); if (l.bpool) pools.set(l.bpool, { l, coin: false, qd: 18, first: true }); }
  const own = all.map((l) => l.basket ?? (JSON.parse(l.meta).made ? l.quote : null)).filter(Boolean).map((b) => key(C.basketPool(getAddress(b)))); // pools people may add to
  if (own.length) for (const x of (await Promise.all(chunk(own, 90).map((c) => logs(C.PM, [MODI, c, pad(lc(C.POSM))], from, to)))).flat()) Q.addLp.run(BigInt("0x" + x.data.slice(-64)).toString(), lc(x.topics[1]));
  const ids = [...pools.keys()], toks = all.flatMap((l) => [l.coin, l.basket].filter(Boolean)), splits = bySplit();
  const [sw, fe, xf, sp] = await Promise.all([
    Promise.all(chunk(ids, 90).map((c) => logs(C.PM, [SWAP, c], from, to))), Promise.all(chunk(ids, 90).map((c) => logs(C.HOOK, [ACCR, c], from, to))),
    Promise.all(chunk(toks, 90).map((c) => logs(c, [XFER], from, to))), splits.size ? Promise.all(chunk([...splits.keys()], 90).map((c) => logs(c, [], from, to))) : [],
  ]);
  // a fee sits beside its swap, before or after it, in the same transaction and pool
  const fees = new Map(); for (const f of parseEventLogs({ abi: C.HOOK_ABI, eventName: "FeeAccrued", logs: fe.flat() })) { const k = f.transactionHash + lc(f.args.poolId); (fees.get(k) ?? fees.set(k, []).get(k)).push(f); }
  const swaps = parseEventLogs({ abi: C.PM_ABI, eventName: "Swap", logs: sw.flat() }).sort((a, b) => Number(a.blockNumber - b.blockNumber) || a.logIndex - b.logIndex), news = [];
  const known = await Promise.all(swaps.map(async (s) => await Promise.all([timeOf(Number(s.blockNumber)), senderOf(s.transactionHash)])));
  db.exec("begin");
  try {
    swaps.forEach((s, i) => {
      const id = lc(s.args.id), p = pools.get(id), a0 = Number(s.args.amount0), a1 = Number(s.args.amount1), qa = p.first ? a0 : a1, ta = p.first ? a1 : a0, buy = ta > 0; if (!a0 && !a1) return;
      const f = fees.get(s.transactionHash + id)?.shift(), fee = f ? Number(f.args.fee) / 10 ** p.qd : 0, prot = f ? Number(f.args.protocolPart) / 10 ** p.qd : 0, r = (Number(s.args.sqrtPriceX96) / 2 ** 96) ** 2, price = (p.first ? 1 / r : r) * 10 ** (18 - p.qd), quote = Math.abs(qa) / 10 ** p.qd + (buy ? fee : -fee);
      Q.addS.run(Number(s.blockNumber), s.logIndex, s.transactionHash, known[i][0], id, buy ? 1 : 0, quote, Math.abs(ta) / 1e18, price, known[i][1], p.cut ? (buy ? quote * p.cut : 0) : p.coin ? fee : quote * 0.01, prot);
      const m = JSON.parse(p.l.meta); news.push({ token: p.coin ? p.l.coin : p.l.basket, symbol: p.coin ? m.coin.symbol : m.basket.symbol, buy, q: quote, unit: p.coin ? m.quoteSymbol : "HYPE", t: known[i][0], coin: p.l.coin, basket: p.l.basket });
    });
    const move = (t, w, d) => { if (C.isNative(w)) return; const v = BigInt(Q.bal.get(t, w)?.v ?? "0") + d; if (v > 0n) Q.setBal.run(t, w, v.toString()); else Q.delBal.run(t, w); };
    for (const x of parseEventLogs({ abi: C.TOKEN_ABI, eventName: "Transfer", logs: xf.flat() })) { const t = lc(x.address); move(t, lc(x.args.from), -x.args.value); move(t, lc(x.args.to), x.args.value); }
    db.exec("commit");
  } catch (e) { db.exec("rollback"); throw e; }
  const housed = await house.index(mine, timeOf);
  const ev = async (l, kind, launch, who, a, b) => { if (launch) Q.addE.run(Number(l.blockNumber), l.logIndex, l.transactionHash, await timeOf(Number(l.blockNumber)), kind, launch.id, who, a, b); };
  for (const l of parseEventLogs({ abi: C.FEEDER_ABI, logs: mine.filter((x) => lc(x.address) === lc(cfg.feeder)) })) { const c = l.args.coin && lc(l.args.coin); if (l.eventName === "Pointed") Q.point.run(c, lc(l.args.owner), lc(l.args.rules), Number(l.args.share)); if (l.eventName === "Ran") Q.fed.run(Number(l.args.toBasket) / 1e18, c, lc(l.args.rules)); if (l.eventName === "TakenBack") Q.off.run(c); }
  for (const l of parseEventLogs({ abi: C.LOCKER_ABI, logs: mine.filter((x) => lc(x.address) === lc(cfg.locker)) })) {
    const L = l.args.basket ? Q.byAddr.get(lc(l.args.basket), lc(l.args.basket)) : null;
    if (l.eventName === "Collected") await ev(l, "pool", L, null, Number(l.args.hype) / 1e18, Number(l.args.shares) / 1e18);
    if (l.eventName === "CreatorMoved" && L) await ev(l, "moved", L, lc(l.args.to), 0, 0);
  }
  for (const l of parseEventLogs({ abi: C.WORKS_ABI, eventName: ["Burned", "Raised", "CashedIn"], logs: mine.filter((x) => lc(x.address) === lc(cfg.works)) })) { const L = Q.byAddr.get(lc(l.args.coin), lc(l.args.coin)); if (l.eventName === "Raised") { await ev(l, "raise", L, null, Number(l.args.spent) / 1e18, Number(l.args.shares) / 1e18); continue; } if (l.eventName === "CashedIn") { await ev(l, "cashin", L, lc(l.args.who), Number(l.args.coins) / 1e18, Number(l.args.shares) / 1e18); continue; } await ev(l, "burn", L, null, Number(l.args.spent) / 10 ** (L ? JSON.parse(L.meta).quoteDecimals : 18), Number(l.args.burned) / 1e18); if (L) say("burn", { coin: L.coin, basket: L.basket, symbol: JSON.parse(L.meta).coin.symbol, burned: Number(l.args.burned) / 1e18 }); }
  if (cfg.one) for (const l of parseEventLogs({ abi: C.ONE_ABI, eventName: "Collected", logs: mine.filter((x) => lc(x.address) === lc(cfg.one)) })) await ev(l, "burn", Q.byAddr.get(lc(l.args.coin), lc(l.args.coin)), null, 0, Number(l.args.burned) / 1e18);
  for (const l of parseEventLogs({ abi: C.SPLITTER_ABI, logs: sp.flat() })) { const L = splits.get(lc(l.address)), d = 10 ** (L ? JSON.parse(L.meta).quoteDecimals : 18); if (l.eventName === "Distributed") await ev(l, "split", L, null, Number(l.args.amount) / d, 0); if (l.eventName === "Collected") await ev(l, "paid", L, lc(l.args.recipient), Number(l.args.amount) / d, 0); }
  const hit = new Set([...news.map((n) => n.coin ?? n.basket), ...housed.filter((a) => Q.byAddr.get(a, a))]); for (const x of parseEventLogs({ abi: C.LOCKER_ABI, eventName: "Collected", logs: mine.filter((x) => lc(x.address) === lc(cfg.locker)) })) { const l = Q.byAddr.get(lc(x.args.basket), lc(x.args.basket)); if (l) hit.add(l.coin ?? l.basket); } for (const x of [...xf.flat(), ...sp.flat()]) { const l = Q.byAddr.get(lc(x.address), lc(x.address)) ?? splits.get(lc(x.address)); if (l) hit.add(l.coin ?? l.basket); }
  if (synced && hit.size) { for (const a of hit) { const l = Q.byAddr.get(a, a); for (const t of [l.coin, l.basket].filter(Boolean)) { mid.drop(t); poolMid.drop(t); supplyOf.drop(t); } if (l.bpool) poolPrice.drop(l.bpool); weights.drop(l); floorOf.drop(l); spark.drop(l); detailOf.renew(l); } cardsNow.renew(); }
  for (const n of news) say("trade", n);
}
// a line in each basket's diary: what a share is worth from prices alone, what fees have added, and what its pool asks
const EACH = cfg.fork ? 20000 : 300000; let noting = false;
/** What one share of a coin's pair is worth now, written down: a chart must move when the tokens inside do, trades or not. */
async function noteOne(l, t = Date.now()) { const w = await weights(l); if (!w.unpriced && w.value > 0) Q.addH.run(l.id, t, w.value, 0, null); }
const rateAt = (l, t, now) => Q.near.get(l.id, t)?.v ?? Q.firstN.get(l.id)?.v ?? now;
async function note() { if (noting) return; noting = true; try { for (const l of Q.launches.all()) { if (!l.basket && JSON.parse(l.meta).one) { if (Date.now() - (Q.lastH.get(l.id)?.t ?? 0) >= EACH / 5) await noteOne(l).catch(() => 0); continue; } if (!l.basket || Date.now() - (Q.lastH.get(l.id)?.t ?? 0) < EACH) continue; const w = await weights(l).catch(() => null); if (!w || w.unpriced) continue; let base = 0, fees = 0; for (const x of w.legs) { const p = x.hype ?? 0; base += Math.min(x.per, x.birth) * p; fees += Math.max(0, x.per - x.birth) * p; } Q.addH.run(l.id, Date.now(), base, fees, JSON.parse(l.meta).poolHype > 0 ? await poolPrice(l.bpool).catch(() => null) : null); } } finally { noting = false; } }
let synced = false, headNow = 0, atNow = 0;
async function loop() {
  for (;;) {
    try {
      await base().catch(() => 0);
      const head = Number(await pub.getBlockNumber({ cacheTime: 0 })); headNow = head; let from = +(Q.kv.get("next")?.v ?? cfg.fromBlock);
      if (EMPTY) { atNow = head; from = head + 1; } while (from <= head) { const to = Math.min(head, from + 4999); const written = step(from, to); await Promise.all([written, synced && streams.size ? ripple(from, to, written).catch(() => 0) : null]); Q.set.run("next", String(to + 1)); from = to + 1; atNow = to; }
      if (!synced) { synced = true; warm(); } note().catch(() => 0);
      if (atNow === head) club.tick(head).catch(() => console.warn('Club tick unavailable'));
    } catch (e) { console.error(new Date().toISOString(), "index:", (e.shortMessage ?? e.message ?? "").slice(0, 200)); await sleep(3000); }
    await sleep(streams.size ? 350 : 2000); // somebody is watching: a trade shows about a second after it lands
  }
}

/** Lists are kept fresh by the server itself, so no visitor is the one who waits for them. Slower when nobody is here. */
let lastAsk = 0; const warm = () => { for (const f of [base, popular, pair, montraBaskets, cardsNow]) f().catch(() => 0); };
setInterval(() => { if (synced && (Date.now() - lastAsk < 3e5 || Date.now() % 60000 < 5000)) warm(); }, 5000).unref();

// ---- answers
const DAY = 864e5, notHolders = () => JSON.stringify([C.PM, C.HOOK, cfg.locker, cfg.one ?? C.PM, cfg.door ?? C.PM, cfg.steward ?? C.PM, "0x000000000000000000000000000000000000dead"].map(lc));
const market = async (l) => {
  const m = JSON.parse(l.meta), now = Date.now(), out = {}, quote = l.pool ? (C.isNative(l.quote) ? 1 : (await mid(l.quote)).hype) : null;
  if (l.pool) { const p = Q.last.get(l.pool)?.price ?? null, y = Q.at.get(l.pool, now - DAY)?.price ?? Q.first.get(l.pool)?.price ?? null, v = Q.vol.get(l.pool, now - DAY), burned = Q.sum.get(l.id, "burn").b; let price = p; if (price == null) { const r = await mid(l.coin); price = r.hype && quote ? r.hype / quote : null; }
    out.coin = { price, hype: price != null && quote ? price * quote : null, cap: price != null && quote ? price * quote * (m.coin.supply - burned) : null, change: p && y ? (m.one ? (p * (quote ?? 0)) / (y * rateAt(l, Math.max(l.t, now - DAY), quote)) - 1 : p / y - 1) * 100 : null, vol24: v.v * (quote ?? 0), trades: v.n, holders: Q.holderN.get(l.coin, JSON.stringify([...JSON.parse(notHolders()), l.basket ?? ""])).n + Q.stakedOnly.get(l.coin, l.coin).n, burned, burnedPct: (burned / m.coin.supply) * 100 }; }
  if (l.basket) { const p = Q.last.get(l.bpool)?.price ?? null, y = Q.at.get(l.bpool, now - DAY)?.price ?? Q.first.get(l.bpool)?.price ?? null, v = Q.vol.get(l.bpool, now - DAY); out.basket = { pool: p ?? (m.poolHype > 0 ? await poolPrice(l.bpool) : null), change: p && y ? (p / y - 1) * 100 : null, vol24: v.v, trades: v.n, holders: Q.holderN.get(l.basket, notHolders()).n }; }
  return out;
};
const poolPrice = memo(async (id) => { const v = BigInt((await slots([slotOf(id)]))[0]) & ((1n << 160n) - 1n); return v ? 1 / (Number(v) / 2 ** 96) ** 2 : null; }, 10000);
/** Everything the creator side has earned, by where it goes, in HYPE at today's rate for the pair. */
const earned = async (l) => { const m = JSON.parse(l.meta), f = l.pool ? Q.fees.get(l.pool) : { f: 0, p: 0 }, k = l.pool && !C.isNative(l.quote) ? (await mid(l.quote)).hype ?? 0 : 1, side = (f.f - f.p) * k, part = (who) => ((m.split ?? []).filter((s) => s.to === lc(who)).reduce((a, s) => a + s.bps, 0) / 10000) * side, plat = part(cfg.platform), works = part(cfg.works), floor = works * (m.floorBps ?? 0) / 10000, burn = works - floor, holders = part(C.HOLDERS) + (l.coin ? part(l.coin) : 0); const pool = Q.sum.get(l.id, "pool"), mine = house.share(l, side - plat - works - holders, k); return { creator: side - plat - works - holders, holders, burn, floor, ...(mine ?? {}), posy: plat, montra: f.p * k, poolHype: pool.a, poolShares: pool.b }; };
const supplyOf = memo(async (a) => Number(await rd(a, C.TOKEN_ABI, "totalSupply")) / 1e18, 15000);
const spark = memo(async (l) => { const id = l.pool ?? l.bpool, s = Q.swaps.all(id, Date.now() - DAY); if (s.length < 4) return null; const a = s[0].t, b = Date.now(), n = 24, o = []; let i = 0, p = s[0].price; for (let k = 0; k <= n; k++) { const t = a + ((b - a) * k) / n; while (i < s.length && s[i].t <= t) p = s[i++].price; o.push(p); } return o; }, 20000);
const flagOf = (l) => { const f = house.flagOf(l.coin ?? l.basket); return f && (f.hidden || f.note || f.featured) ? { hidden: !!f.hidden, note: f.note, featured: !!f.featured } : null; };
const card = async (l) => { const m = JSON.parse(l.meta), [k, e, line, w, sup] = await Promise.all([market(l), earned(l), spark(l), l.basket || m.one ? weights(l).catch(() => null) : null, l.basket ? supplyOf(l.basket).catch(() => null) : null]); return { spark: line, id: l.id, t: l.t, creator: l.creator, plan: house.lastPlan(l.coin ?? ""), flag: flagOf(l), coin: l.coin ? { address: l.coin, ...m.coin, description: undefined, ...k.coin } : null, basket: l.basket ? { address: l.basket, ...m.basket, ...k.basket, value: w?.value ?? null, supply: sup } : null, legs: w?.legs ?? m.legs?.map((x) => ({ ...x, weight: null })) ?? null, fee: m.fee ?? null, earned: e }; };
const weights = memo(async (l) => {
  const m = JSON.parse(l.meta), per = await rd(l.basket ?? l.quote, C.COMPOSITE_ABI, "previewRedeem", [10n ** 18n]), px = await Promise.all(m.legs.map((x) => x.kind === "rules" ? { hype: 0 } : mid(x.address).catch(() => ({ hype: null })))), val = m.legs.map((x, i) => (px[i].hype == null ? null : (Number(per[i]) / 10 ** x.decimals) * px[i].hype)), value = val.reduce((a, b) => a + (b ?? 0), 0);
  // a speck is dust by value, not by raw amount: tokens with 8 decimals (Tesla, SpaceX, Bitcoin) hold few units and are still real
  const dust = (x, i) => x.kind === "rules" || (x.speck && !(value && val[i] != null && val[i] / value > 0.005));
  return { value, unpriced: val.some((v, i) => v == null && !m.legs[i].speck), legs: m.legs.map((x, i) => ({ ...x, speck: dust(x, i), per: Number(per[i]) / 10 ** x.decimals, birth: m.birth[i], hype: px[i].hype, weight: value && val[i] != null ? (val[i] / value) * 100 : null })) };
}, 4000);
const liveRules = memo(async (a) => { const [left, streaming, fed] = await Promise.all(["left", "streaming", "fedTotal"].map((f) => rd(a, C.RULES_ABI, f))); return { left: left > 10n ** 40n ? null : Number(left) / 1e18, streaming: Number(streaming) / 1e18, fedTotal: Number(fed) / 1e18 }; }, 8000);
const floorOf = memo(async (l) => { const j = await rd(cfg.works, C.WORKS_ABI, "jobs", [l.coin]), sup = Number(await rd(l.coin, C.TOKEN_ABI, "totalSupply")) / 1e18; return { shares: Number(j[5]) / 1e18, waiting: Number(j[4]) / 1e18, spent: Number(j[8]) / 1e18, each: Number(j[5]) / 1e18 / sup }; }, 8000);
const usedIn = (a) => Q.launches.all().filter((l) => l.basket && l.basket !== a && l.coin !== a && JSON.parse(l.meta).legs.some((x) => x.address === a)).map((l) => { const m = JSON.parse(l.meta); return { address: l.coin ?? l.basket, basket: l.basket, symbol: m.basket.symbol, name: m.basket.name, image: m.coin?.image ?? null }; });
const thin = (rows, n) => { if (rows.length <= n) return rows; const k = (rows.length - 1) / (n - 1); return Array.from({ length: n }, (_, i) => rows[Math.round(i * k)]); };
const history = async (a, days) => { const l = Q.byAddr.get(a, a); if (!l?.basket) return []; return thin(Q.hist.all(l.id, Date.now() - days * DAY), 240); };
/** Per hour or per day: what was burned, what fees reached the shares, what traded. Empty spans are kept, so gaps show. */
const activity = async (a) => { const l = Q.byAddr.get(a, a); if (!l) return null; const age = Date.now() - l.t, step = age < 2 * DAY ? 36e5 : DAY, n = Math.min(30, Math.max(8, Math.ceil(age / step) + 1)), end = Math.floor(Date.now() / step) * step, slots = Array.from({ length: n }, (_, i) => ({ t: end - (n - 1 - i) * step, burned: 0, traded: 0 })), at = (t) => slots[n - 1 - Math.round((end - Math.floor(t / step) * step) / step)], k = l.pool && !C.isNative(l.quote) ? (await mid(l.quote)).hype ?? 0 : 1; for (const e of Q.kind.all(l.id, "burn")) { const s = at(e.t); if (s) s.burned += e.b; } for (const [id, m] of [[l.pool, k], [l.bpool, 1]]) if (id) for (const s of Q.swaps.all(id, slots[0].t)) { const x = at(s.t); if (x) x.traded += s.q * m; } return { step, slots, marks: [...Q.kind.all(l.id, "burn").map((e) => ({ t: e.t, kind: "burn", v: e.b })), ...Q.kind.all(l.id, "raise").map((e) => ({ t: e.t, kind: "floor", v: e.b }))].sort((x, y) => x.t - y.t).slice(-60) }; };
const detailOf = memo(async (l) => {
  const m = JSON.parse(l.meta), bal = l.coin && l.basket ? rd(l.coin, C.TOKEN_ABI, "balanceOf", [l.basket]) : null;
  // asked together, so they cost one trip to the chain and not seven
  const [c, poolPending, supplyRaw, coinRaw, quoteMid, rulesNow, floorNow] = await Promise.all([card(l), (l.basket && m.poolHype > 0) || m.side ? pub.simulateContract({ address: cfg.locker, abi: C.LOCKER_ABI, functionName: "collect", args: [l.basket ?? l.quote], account: cfg.platform }).then((r) => r.result.map((v) => Number(v) / 1e18)).catch(() => [0, 0]) : [0, 0],
    l.basket ? rd(l.basket, C.TOKEN_ABI, "totalSupply") : null, bal, l.coin ? (C.isNative(l.quote) ? { hype: 1 } : mid(l.quote)) : null, m.rules ? liveRules(m.rules.address).catch(() => ({})) : null, m.floorBps > 0 ? floorOf(l).catch(() => null) : null]);
  const steward = l.coin && cfg.steward ? await house.of(l.coin).catch(() => null) : null;
  const supply = supplyRaw != null ? Number(supplyRaw) / 1e18 : null, coinIn = coinRaw != null ? Number(coinRaw) / 1e18 : null;
  const quote = l.coin ? { address: l.quote, symbol: m.quoteSymbol, decimals: m.quoteDecimals, route: m.quoteRoute ?? null, hype: quoteMid.hype } : null;
  const parents = (m.legs ?? []).filter((x) => x.kind === "basket").map((x) => ({ address: x.address, symbol: x.symbol, name: x.name, image: x.image, posy: !!Q.byAddr.get(x.address, x.address) }));
  const top = (t) => [...Q.stakedToo.all(t, notHolders(), t).reduce((m, h) => m.set(h.who, (m.get(h.who) ?? 0) + Number(h.v) / 1e18), new Map())].map(([who, v]) => ({ who, v })).sort((x, y) => y.v - x.v).slice(0, 12);
  const routes = l.basket ? await Promise.all(m.legs.map(async (x) => (x.kind === "rules" ? null : x.address === lc(C.WHYPE) ? [] : x.own ? [...(m.quoteRoute ?? []), C.coinPool(getAddress(l.coin), getAddress(l.quote))] : (await asset(x.address).catch(() => null))?.route ?? null))) : null;
  const itself = m.one && !m.made ? await asset(l.quote).catch(() => null) : null;
  const one = m.one ? { basket: itself && !itself.made ? { symbol: itself.symbol, image: itself.image } : null, door: !!m.door, pool: !!m.side || !!(m.made && m.door), funded: !!m.side, pair: l.quote, symbol: m.quoteSymbol, name: m.quoteName, fee: m.fee, opening: m.opening, value: quoteMid?.hype ?? null, start: Q.firstN.get(l.id)?.v ?? null, routes: await Promise.all(m.legs.map(async (x) => (x.address === lc(C.WHYPE) ? [] : (await asset(x.address).catch(() => null))?.route ?? null))) } : null;
  if (one) one.inside = (await Promise.all(c.legs.map(async (x, i) => ((x.weight ?? 0) / 100) * (await feeOf(one.routes[i]).catch(() => 0))))).reduce((a, x) => a + x, 0);
  return { ...c, steward, coin: c.coin ? { ...c.coin, description: m.coin.description, news: m.coin.news ?? null, changed: m.coin.changed ?? null, inBasket: coinIn } : null, basket: c.basket ? { ...c.basket, supply, poolHype: m.poolHype, routes } : null, split: m.split ?? null, splitter: l.splitter, pool: l.pool, quote, tx: l.tx, block: l.block, pending: { hype: poolPending[0], shares: poolPending[1] }, holders: { coin: l.coin ? top(l.coin) : null, basket: l.basket ? top(l.basket) : null }, usedIn: [l.coin, l.basket].filter(Boolean).flatMap(usedIn), one, parents, burns: Q.sum.get(l.id, "burn"), rules: m.rules ? { ...m.rules, ...rulesNow, feeders: await Promise.all(Q.lines.all(m.rules.address).map(async (x) => { const t = await asset(x.coin).catch(() => null); return { address: x.coin, symbol: t?.symbol ?? "?", name: t?.name ?? x.coin, image: t?.image ?? null, share: x.share, fed: x.fed }; })) } : null, floorBps: m.floorBps ?? 0, floor: floorNow, hypeUsd };
}, 3000);
const detail = async (a) => { const l = Q.byAddr.get(a, a); return l ? detailOf(l) : null; };
const STEP = { "1m": 6e4, "5m": 3e5, "1h": 36e5, "1d": DAY };
/** A one-market coin's candles: every trade, and every time what it is paired with was priced. */
const candlesOne = async (l, st) => {
  const from = Math.max(l.t, Date.now() - st * 600), now = (await mid(l.quote).catch(() => ({ hype: null }))).hype, notes = Q.hist.all(l.id, from - DAY).map((h) => [h.t, h.base + h.fees]); if (now) notes.push([Date.now(), now]); let rate = notes[0]?.[1] ?? now ?? 0, last = Q.at.get(l.pool, from)?.price ?? null; const out = [], ev = [...Q.swaps.all(l.pool, from).map((s) => [s.t, 0, s]), ...notes.map(([t, v]) => [t, 1, v])].sort((x, y) => x[0] - y[0] || x[1] - y[1]); let c = null;
  for (const [t0, k, x] of ev) { if (k) rate = x; else last = x.price; if (last == null || t0 < from) continue; const t = Math.floor(t0 / st) * st, p = last * rate; if (!c || c.t !== t) { const o = c ? c.c : p; c = { t, o, h: Math.max(o, p), l: Math.min(o, p), c: p, v: 0 }; out.push(c); } c.h = Math.max(c.h, p); c.l = Math.min(c.l, p); c.c = p; if (!k) c.v += x.q * rate; } return out;
};
const candles = async (a, iv) => { const l = Q.byAddr.get(a, a); if (!l) return null; if (JSON.parse(l.meta).one) return candlesOne(l, STEP[iv] ?? 3e5); const id = l.coin === a ? l.pool : l.bpool, st = STEP[iv] ?? 3e5, rate = l.coin === a && !C.isNative(l.quote) ? (await mid(l.quote)).hype ?? 0 : 1, out = []; let c = null; for (const s of Q.swaps.all(id, Date.now() - st * 600)) { const t = Math.floor(s.t / st) * st, p = s.price * rate; if (!c || c.t !== t) { const o = c ? c.c : p; c = { t, o, h: Math.max(o, p), l: Math.min(o, p), c: p, v: 0 }; out.push(c); } c.h = Math.max(c.h, p); c.l = Math.min(c.l, p); c.c = p; c.v += s.q * rate; } return out; };
const montraBaskets = memo(async () => (await get("/api/composites")).composites.filter((c) => c.value?.usd && !c.barred).slice(0, 40).map((c) => ({ address: c.address, name: c.name, symbol: c.symbol, usd: c.value.usd, change: c.value.change24hPct, held: c.heldUsd, pool: Number(c.pool?.depthHype ?? 0) > 1e17, holders: c.holders, byMontra: c.byMontra, legs: c.legs.map((x) => ({ address: x.address, symbol: x.symbol, weight: (x.weightBps ?? 0) / 100, image: x.symbol in LOGO && LOGO[x.symbol] ? "/logos/" + LOGO[x.symbol] : x.imageUrl })) })), 120000, { disk: "montra" });
const pair = memo(async () => { const [c, r] = await Promise.all([get("/api/config"), get("/api/quotes?limit=100&offering=true")]); const m = c.menu; return { open: c.launchEnabled && m.open !== false, epoch: m.epoch, tiers: m.tiers.map((t) => ({ id: t.id, total: t.totalFeePips, protocol: t.protocolFeePips })), windows: m.windows.map((w) => ({ id: w.id, seconds: w.length })), launchFee: c.launchFee, quotes: await Promise.all(r.quotes.filter((x) => x.open !== false && x.offers?.length).map(async (x) => { const t = x.native ? null : await asset(x.address).catch(() => null); return { address: x.address, symbol: x.symbol, name: x.native ? "Hyperliquid" : t?.name ?? x.symbol, image: x.native ? "/logos/HYPE.svg" : t?.image ?? null, decimals: x.decimals, openTick: x.offers[0].openTick, shape: x.offers[0].shape, route: t?.route ?? null, usd: x.usd, tiers: [...new Set(x.offers.map((o) => o.tier))], windows: [...new Set(x.offers.map((o) => o.window))], recommended: !!x.recommended }; })) }; }, 60000, { disk: "pairs" });
/** Other words people use for the genuine tokens. */
const ALSO = { EQTSLA: "tsla", EQSPCX: "spacex space", UBTC: "btc", WHYPE: "hype", wNVDAx: "nvda", EQNVDA: "nvda", wSPYx: "spy sp500 s&p500 snp", EQSPY: "spy sp500 s&p500", wQQQx: "qqq nasdaq", EQQQQ: "qqq nasdaq", EQGOOG: "google", EQAAPL: "aapl", EQMSFT: "msft", EQAMZN: "amzn", USDC: "usd dollar" };
const FAMOUS = [...new Set(Object.values(NAMES).map((n) => n.split(",")[0]))].filter((n) => !["US dollar", "Hyperliquid", "Kinetiq", "Kinetiq staked HYPE"].includes(n)).map((n) => [n, new RegExp(n === "S&P 500" ? "s ?& ?p ?-?500|sp500" : n === "Nasdaq-100" ? "nasdaq" : n === "Meta" || n === "Micron" || n === "Apple" || n === "Alphabet" ? `\\b${n}\\b` : n, "i")]);
const TICKER = { TSLA: "Tesla", NVDA: "NVIDIA", BTC: "Bitcoin", WBTC: "Bitcoin", SPY: "S&P 500", SPX: "S&P 500", SP500: "S&P 500", QQQ: "Nasdaq-100", AAPL: "Apple", MSFT: "Microsoft", GOOG: "Alphabet", GOOGL: "Alphabet", AMZN: "Amazon", META: "Meta", SPCX: "SpaceX", HYPE: "HYPE", USDT: "Tether", USD: "US dollar" }, bare = (s) => s.replace(" (coin)", "").replace(/^\$/, "").toUpperCase().replace(/^EQ(?=[A-Z]{2,5}$)/, "").replace(/^W([A-Z]{2,5})X$/, "$1").replace(/^([A-Z]{3,5})X$/, (m, a) => (a in TICKER ? a : m));
/** The famous name a launched coin borrows, if it does. */
const borrowed = (t) => (t.kind === "coin" || t.kind === "basket") && !t.posy ? TICKER[bare(t.symbol)] ?? FAMOUS.find(([, r]) => r.test(t.symbol) || r.test(t.name))?.[0] ?? null : null;
const search = memo(async (s) => { const ours = Q.launches.all().flatMap((l) => [l.coin && own(l.coin), l.basket && own(l.basket)]).filter((t) => t && (t.symbol + t.name).toLowerCase().includes(s.toLowerCase())); const [a, d] = await Promise.all([get(`/api/composites/assets?search=${encodeURIComponent(s)}&limit=24`).catch(() => ({ assets: [] })), 0]); void d; const S = s.toLowerCase(), genuine = (await base()).filter((t) => (t.symbol + " " + t.name + " " + (ALSO[t.symbol] ?? "")).toLowerCase().includes(S)), seen = new Set([...ours, ...genuine].map((t) => t.address)); const found = await Promise.all(a.assets.filter((x) => !x.blocked).map(asToken).filter((t) => !seen.has(t.address)).map((t) => { if (t.kind === "basket") return within(lookup(t.address).then((x) => x ?? t), 2500, t); lookup.put(t, t.address); return t; })); const real = new Map((await base()).map((t) => [t.symbol.toLowerCase(), t.address])); return Promise.all([...genuine, ...[...ours, ...found].map((t) => { const r = real.get(t.symbol.toLowerCase().replace(" (coin)", "")), like = borrowed(t); return r && r !== t.address ? { ...t, copy: like ?? t.symbol.replace(" (coin)", "") } : like ? { ...t, copy: like } : t; }).sort((a, b) => !!a.copy - !!b.copy)].slice(0, 30).map((t) => within(withParts(t), 4000, t))).then((l) => Promise.all(l.filter(tieable).slice(0, 24).map(soonPriced))).then((l) => {
  // many coins share a name: the genuine ones first, then the exact name, then whichever has the deepest market
  const is = new Set(genuine.map((t) => t.address)), rank = (t) => (is.has(t.address) ? 0 : t.copy ? 3 : t.symbol.toLowerCase() === S || t.name.toLowerCase() === S ? 1 : 2); return l.sort((a, b) => rank(a) - rank(b) || (b.depthHype ?? 0) - (a.depthHype ?? 0)); }); }, 20000);
const popular = memo(async () => { const ours = Q.launches.all().slice(0, 12).map((l) => l.basket && own(l.basket)).filter(Boolean); const [b, t, mb] = await Promise.all([base(), get("/api/tokens?sort=mcap&limit=40").catch(() => null), montraBaskets().catch(() => null)]); if (!t || !mb) { if (Q.kv.get("d:popular:")?.v?.length > 20000) throw new Error("Montra is away: the last full list stays"); } const have = new Set([...b, ...ours].map((x) => x.address)); const coins = await Promise.all((t?.tokens ?? []).filter((x) => !have.has(lc(x.address))).slice(0, 18).map((x) => asset(x.address).catch(() => null))); const theirs = await Promise.all((mb ?? []).filter((x) => !have.has(lc(x.address)) && x.held > 0.05).slice(0, 30).map((x) => asset(x.address).catch(() => null))); const all = await Promise.all([...b, ...ours, ...theirs, ...coins].map((x) => within(withParts(x), 8000, x))); return Promise.all(all.filter(tieable).map((x) => { const like = borrowed(x); return soonPriced(like ? { ...x, copy: like } : x); })); }, 30000, { disk: "popular" });
/** Coins a wallet launched, here or on Montra, that are paired with HYPE: the ones that can feed a basket. */
const madeBy = memo(async (a) => { const t = (await get(`/api/tokens?creator=${a}&limit=40`).catch(() => ({ tokens: [] }))).tokens.map((x) => ({ address: lc(x.address), symbol: x.symbol, name: x.name, image: picture(x.imageUrl), native: !!x.quote?.native, vol24: hypeUsd ? (x.volume24hUsd ?? 0) / hypeUsd : 0, fee: x.totalFeePips })), have = new Set(t.map((x) => x.address)); const ours = Q.launches.all().filter((l) => l.creator === a && l.coin && !have.has(l.coin)).map((l) => { const m = JSON.parse(l.meta); return { address: l.coin, symbol: m.coin.symbol, name: m.coin.name, image: m.coin.image, native: C.isNative(l.quote), vol24: Q.vol.get(l.pool, Date.now() - DAY).v, fee: m.fee }; }); return { coins: [...ours, ...t] }; }, 15000);
const cardsNow = memo(async () => Promise.all(Q.launches.all().map(card)), 4000);

const house = makeHouse({ db, q, Q, C, cfg, pub, rd, memo, asset, borrowed, kept, lines: [MAIN, SPARE], cards: () => cardsNow(), rateNow: async (l) => (l.pool && !C.isNative(l.quote) ? (await mid(l.quote)).hype : 1), state: () => ({ synced, head: headNow, at: atNow, hypeUsd, watching: streams.size, montra: montraUp }), renew: (l) => { detailOf.renew(Q.byAddr.get(l.coin ?? l.basket, l.coin ?? l.basket)); cardsNow.renew(); } });
Q.stakedOnly = q("select count(*) n from stk where coin=? and who not in (select who from bal where token=?)"); Q.stakedToo = q("select who,v from bal where token=? and who not in (select value from json_each(?)) union all select who,v from stk where coin=?");
const club = createClub({ db, Q, market, weights, flagOf, blockTime: timeOf, usd: () => hypeUsd,
  position: (coin) => rd(cfg.one, C.ONE_ABI, "markets", [coin]) });
const routes = [
  [/^\/api\/club$/, async () => club.board()],
  [/^\/api\/health$/, async () => ({ synced, head: headNow, at: atNow, launches: Q.launches.all().length })],
  [/^\/api\/stats$/, async () => { const c = await cardsNow(); const s = (f) => c.reduce((a, x) => a + (f(x) ?? 0), 0); return { launches: c.length, hypeUsd, house: house.shown(), vol24: s((x) => (x.coin?.vol24 ?? 0) + (x.basket?.vol24 ?? 0)), creators: s((x) => x.earned.creator + x.earned.poolHype * 0.9), holders: s((x) => x.earned.holders), burn: s((x) => x.earned.burn) }; }],
  [/^\/api\/launches$/, async (_, u) => { let c = [...(await cardsNow())]; const s = u.get("q")?.toLowerCase().trim(), by = u.get("creator"), sort = u.get("sort") ?? "new"; if (s) c = c.filter((x) => [x.coin?.name, x.coin?.symbol, x.basket?.name, x.basket?.symbol, x.coin?.address, x.basket?.address, ...(x.legs ?? []).filter((l) => !l.speck).map((l) => l.symbol)].join(" ").toLowerCase().includes(s)); if (by) { const mine = house.roles(lc(by)); c = c.filter((x) => x.creator === lc(by) || (x.coin && mine.has(x.coin.address))); } else if (!u.get("hidden")) c = c.filter((x) => !x.flag?.hidden); const v = { trading: (x) => (x.coin?.vol24 ?? 0) + (x.basket?.vol24 ?? 0), fed: (x) => x.earned.creator + x.earned.poolHype * 0.9, burned: (x) => x.coin?.burnedPct ?? 0 }[sort]; if (v) c.sort((a, b) => v(b) - v(a) || b.id - a.id); return { total: c.length, launches: c.slice(0, 120), hypeUsd }; }],
  [/^\/api\/t\/(0x[0-9a-fA-F]{40})$/, (m) => detail(lc(m[1]))], [/^\/api\/t\/(0x[0-9a-fA-F]{40})\/candles$/, (m, u) => candles(lc(m[1]), u.get("i"))],
  [/^\/api\/t\/(0x[0-9a-fA-F]{40})\/trades$/, async (m) => { const l = Q.byAddr.get(lc(m[1]), lc(m[1])); if (!l) return null; const k = l.pool && !C.isNative(l.quote) ? (await mid(l.quote)).hype ?? 0 : 1; return Q.trades.all(l.pool ?? "", l.bpool ?? "", 60).map((s) => ({ t: s.t, tx: s.tx, buy: !!s.buy, coin: s.pool === l.pool, hype: s.q * (s.pool === l.pool ? k : 1), amount: s.a, who: s.who })); }],
  [/^\/api\/t\/(0x[0-9a-fA-F]{40})\/history$/, (m, u) => history(lc(m[1]), Math.min(90, +(u.get("days") ?? 7) || 7))], [/^\/api\/t\/(0x[0-9a-fA-F]{40})\/activity$/, (m) => activity(lc(m[1]))],
  [/^\/api\/lp\/(0x[0-9a-fA-F]{40})$/, async (m) => ({ ids: Q.lpOf.all(key(C.basketPool(getAddress(m[1])))).map((x) => x.id) })],
  [/^\/api\/made\/(0x[0-9a-fA-F]{40})$/, (m) => madeBy(lc(m[1]))],
  [/^\/api\/pairs$/, () => pair()], [/^\/api\/tokens$/, (_, u) => { const s = (u.get("q") ?? "").trim().slice(0, 64); return (s.length > 1 ? search(s) : popular()).then((tokens) => ({ tokens, hypeUsd })); }],
  [/^\/api\/token\/(0x[0-9a-fA-F]{40})$/, async (m) => { const t = await withParts(await asset(lc(m[1]))); return t && priced(t); }], [/^\/api\/montra$/, async () => ({ baskets: await montraBaskets(), hypeUsd })],
];
http.createServer(async (rq, rs) => {
  lastAsk = Date.now(); const u = new URL(rq.url, "http://x"); rs.setHeader("access-control-allow-origin", "*"); rs.setHeader("x-content-type-options", "nosniff");
  if (u.pathname === "/api/keep") { if (rq.method === "OPTIONS") { rs.writeHead(204, { "access-control-allow-headers": "*" }); return rs.end(); } if (rq.method === "POST") return keepIt(rq, rs).catch(() => rs.destroy()); const b = kept(u.searchParams.get("n") ?? ""); if (!b) { rs.writeHead(404); return rs.end(); } rs.writeHead(200, { "content-type": kindOf(b) ?? "application/json", "cache-control": "public, max-age=31536000, immutable", "content-security-policy": "default-src 'none'" }); return rs.end(b); }
  if (cfg.fork && u.pathname === "/api/dev-image") {
    const dir = path.join(here, "dev-images"); fs.mkdirSync(dir, { recursive: true });
    if (rq.method === "POST") { const parts = []; for await (const c of rq) parts.push(c); const b = Buffer.concat(parts), n = keccak256(b).slice(2, 18); fs.writeFileSync(path.join(dir, n), b); rs.writeHead(200, { "content-type": "application/json" }); return rs.end(JSON.stringify({ uri: `http://127.0.0.1:${PORT}/api/dev-image?n=${n}` })); }
    if (rq.method === "OPTIONS") { rs.writeHead(204, { "access-control-allow-headers": "*" }); return rs.end(); }
    const f = path.join(dir, (u.searchParams.get("n") ?? "").replace(/[^0-9a-f]/g, "")); if (fs.existsSync(f) && fs.statSync(f).isFile()) { const b = fs.readFileSync(f); rs.writeHead(200, { "content-type": b[0] === 0x89 ? "image/png" : b[0] === 0xff ? "image/jpeg" : b[0] === 0x47 ? "image/gif" : "image/webp" }); return rs.end(b); }
  }
  if (await house.handle(rq, rs, u)) return;
  if (rq.method !== "GET") { rs.writeHead(rq.method === "OPTIONS" ? 204 : 405); return rs.end(); }
  if (u.pathname === "/api/stream") { if (streams.size > 800) { rs.writeHead(503); return rs.end(); } rs.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store", "x-accel-buffering": "no" }); rs.write("retry: 4000\n\n"); streams.add(rs); const p = setInterval(() => rs.write(": ping\n\n"), 15000); rq.on("close", () => { clearInterval(p); streams.delete(rs); }); return; }
  for (const [re, f] of routes) { const m = re.exec(u.pathname); if (!m) continue; try { const r = await f(m, u.searchParams); rs.writeHead(200, { "content-type": "application/json", "cache-control": u.pathname === "/api/club" ? "no-store" : "public, max-age=2" }); return rs.end(JSON.stringify(r ?? { missing: true })); } catch (e) { console.error(u.pathname, (e.stack ?? e.message).slice(0, 400)); rs.writeHead(503, { "content-type": "application/json", "retry-after": "3" }); return rs.end(JSON.stringify({ error: "Busy, try again" })); } }
  rs.writeHead(404); rs.end();
}).listen(PORT, "127.0.0.1", () => console.log("posy api on", PORT, "launcher", cfg.launcher));
loop();
