// Turns what the form holds into the one launch transaction. No React, no network but the client passed in.
import { encodeFunctionData, keccak256, toHex, concat, type Address, type Hex, type PublicClient } from "viem";
import { builderSuffix, isNative, keyOf, lc, LAUNCHER_ABI, NATIVE, QUOTER, QUOTER_ABI, usable, WHYPE, type Deployed, type Hop, type PoolKey } from "./core.ts"; import { makeShares } from "./trade.ts";

export type Token = { address: string; symbol: string; name: string; decimals: number; kind: string; usd: number | null; hype: number | null; image: string | null; route: Hop[] | null; rewardAsset: string | null; depthHype: number | null; /** What its pools charge for one trade, as a part of it. */ fee?: number; /** For a basket: what it holds and how to buy each, so its shares can be made when no market sells them well. */ parts?: { address: string; symbol: string; kind: string; route: Hop[] | null }[]; /** The famous name or ticker this coin borrows, when it is not the real one. */ copy?: string };
export type Pick = { token: Token; weight: number };
export type Tier = { id: number; total: number; protocol: number };
export type Pair = { address: string; symbol: string; openTick: number; decimals: number; route: Hop[] | null; hype: number | null };
export type Form = {
  coin: { name: string; symbol: string; metadataURI: string; logo: string; description: string; x: string; telegram: string; website: string; discord: string } | null;
  basket: { name: string; symbol: string } | null;
  picks: Pick[]; coinWeight: number; // weights in percent; coinWeight is the coin's own slice
  pair: Pair; tier: Tier; window: number; epoch: number; shape: number; supply: bigint;
  split: [number, number, number]; floor?: number; // percent: creator, holders, burn, and the floor
  rule?: { fee: number; toHolders: number; cap: number; opensAt: number } | null; // HYPE a share, percent, shares, unix seconds
  fill: number; keep: number; pool: number; // HYPE
  slip: number; shareHype: number | null; salt: Hex; skip?: number; /** Room when shares are made, in steps of the slippage limit (1.5% at most): 0, 1, 2, ... The first step that lands is used, so what is left for anyone else to take is never more than one step. */ ease?: number;
};
export type PlannedLeg = { token: string; symbol: string; hype: bigint; out: bigint; path: Hop[]; /** Set when the shares are made in the launch itself: one route for each token of that basket. */ routes?: PoolKey[][]; claim: boolean; reward: boolean; impact: number | null };
export type Plan = {
  value: bigint; shares: bigint; legs: PlannedLeg[]; firstBuy: bigint; coinsOut: number; coinsKept: number; toBasketBps: number; poolHype: bigint; shareCost: number;
  data: Hex; args: { coin: unknown; basket: unknown }; warnings: string[];
};
export const E18 = 10n ** 18n;
export const wei = (n: number) => BigInt(Math.round(n * 1e9)) * 10n ** 9n;
const MIN_UNITS = 1_000_000n;

/** Creator, holders, burn, floor, platform and Montra, per 100 traded. Mirrors PosyLauncher._route and Montra's tiers. */
export function feeFlow(tierPips: number, protocolPips: number, split: readonly number[], platformBps: number) {
  const side = (tierPips - protocolPips) / 1e4, rest = (10000 - platformBps) / 10000, [you, holders, burn, floor = 0] = split.map((s) => (side * s * rest) / 100);
  return { you, holders, burn, floor, posy: side - you - holders - burn - floor, montra: protocolPips / 1e4, total: tierPips / 1e4 };
}
/** The seed's own arithmetic: how much of the supply a first buy takes. `cap` is the opening market cap in the pair. */
export function firstBuyOut(quoteIn: number, feePips: number, openTick: number, supply: number) {
  const cap = supply / 1.0001 ** openTick, q = quoteIn * (1 - feePips / 1e6);
  return supply * (1 - 1 / (1 + q / cap));
}
export const pathFrom = (hops: Hop[]) => { let cur = lc(NATIVE); return hops.map((h) => { const next = lc(h.currency0) === cur ? h.currency1 : h.currency0; cur = lc(next); return { intermediateCurrency: next as Address, fee: h.fee, tickSpacing: h.tickSpacing, hooks: h.hooks as Address, hookData: "0x" as Hex }; }); };
export async function quoteBuy(pub: PublicClient, hops: Hop[], hype: bigint): Promise<bigint> {
  const { result } = await pub.simulateContract({ address: QUOTER, abi: QUOTER_ABI, functionName: "quoteExactInput", args: [{ exactCurrency: NATIVE, path: pathFrom(hops), exactAmount: hype }] });
  return result[0];
}

/** What is wrong with the form, in order, before anything is asked of the network. */
export function problems(f: Form): { field: string; text: string }[] {
  const out: { field: string; text: string }[] = [], add = (field: string, text: string) => out.push({ field, text });
  const bytes = (s: string) => new TextEncoder().encode(s).length;
  if (f.coin) { if (!f.coin.name.trim()) add("name", "Give the coin a name."); else if (bytes(f.coin.name) > 64) add("name", "That name is too long."); if (!f.coin.symbol.trim()) add("symbol", "Give the coin a symbol."); else if (bytes(f.coin.symbol) > 20) add("symbol", "Keep the symbol under 20 characters."); if (!f.coin.logo) add("image", "Add a picture. It cannot be added later."); }
  if (f.basket) {
    if (!f.basket.name.trim()) add("basketName", "Give the basket a name."); if (!f.basket.symbol.trim()) add("basketSymbol", "Give the basket a symbol.");
    if (!f.picks.length) add("picks", f.coin ? "Tie the coin to at least one token." : "Add at least one token.");
    const sum = f.picks.reduce((a, p) => a + p.weight, f.coin ? f.coinWeight : 0); if (f.picks.length && Math.abs(sum - 100) > 0.05) add("picks", "The weights must add up to 100%.");
    if (f.picks.some((p) => p.weight <= 0)) add("picks", "Every token needs some weight. Remove the ones at 0%.");
    if (!(f.fill > 0)) add("fill", "Put some HYPE in the basket."); if (f.pool > 0 && f.pool > f.fill * 0.95) add("pool", "The pool needs shares worth as much as its HYPE. Lock less, or fill the basket with more.");
  }
  if (f.coin && Math.round(f.split[0] + f.split[1] + f.split[2] + (f.floor ?? 0)) !== 100) add("split", "The fee shares must add up to 100%.");
  return out;
}

export async function planLaunch(pub: PublicClient, f: Form, d: Deployed, launchFee: bigint | Promise<bigint>, reward: (a: string) => Promise<Token | null>): Promise<Plan> {
  const warnings: string[] = [], quoteNative = isNative(f.pair.address), hasCoin = !!f.coin, hasBasket = !!f.basket;
  const coinSlice = hasCoin && hasBasket ? wei((f.fill * f.coinWeight) / 100) : 0n, keep = hasCoin ? wei(f.keep) : 0n, firstBuy = coinSlice + keep;
  let toBasketBps = firstBuy > 0n ? Number((coinSlice * 10000n) / firstBuy) : 0; if (coinSlice > 0n && toBasketBps === 0) toBasketBps = 1;
  // the first buy, in the pair
  let quoteIn = Number(firstBuy) / 1e18;
  if (hasCoin && !quoteNative && firstBuy > 0n) { if (!usable(f.pair.route)) throw new Error("no route"); quoteIn = Number(await quoteBuy(pub, f.pair.route, firstBuy)) / 10 ** f.pair.decimals; }
  const supply = Number(f.supply / E18) || 1e9;
  // Montra shifts the opening tick with the supply, in whole tick spacings, so the opening market cap stays put
  const tick18 = Math.round((f.pair.openTick + Math.log(supply / 1e9) / Math.log(1.0001)) / 200) * 200, unit = 10 ** (18 - f.pair.decimals);
  const coinsOut = hasCoin ? firstBuyOut(quoteIn, f.tier.total, tick18, supply * unit) / unit : 0;
  const slip = f.slip / 100;


  /** How to get one token for this much HYPE: from its market, or, for a basket, by making its shares. */
  const legOf = async (t: Token, hype: bigint): Promise<PlannedLeg> => {
      const base = { token: t.address, symbol: t.symbol, hype, claim: !!t.rewardAsset, reward: false };
      if (lc(t.address) === lc(WHYPE)) return { ...base, out: hype, path: [], impact: 0 };
      // a basket: buy it from its market or make its shares, whichever gives more
      if (t.parts && t.hype) { const from = usable(t.route) ? quoteBuy(pub, t.route, hype).catch(() => 0n) : Promise.resolve(0n), [m, sold] = await Promise.all([makeShares(pub, { address: t.address as Address, value: t.hype, hasPool: false, legs: t.parts, routes: t.parts.map((q) => q.route) }, hype).catch(() => null), from]); const shares = m ? (m.shares * BigInt(Math.floor((1 - (Math.min(f.slip, 1.5) / 100) * (1 + (f.ease ?? 0))) * 1e6))) / 1_000_000n : 0n; if (m && shares > sold) return { ...base, out: shares, path: [], routes: m.routes, impact: Math.max(0, 1 - (Number(shares) / 1e18) * t.hype / (Number(hype) / 1e18)) }; }
      if (t.kind === "basket" && usable(t.route) && !(await quoteBuy(pub, t.route, hype).catch(() => 0n))) throw Object.assign(new Error("no path"), { data: { errorName: "NoPath", args: [t.symbol] } });
      if (!usable(t.route)) throw Object.assign(new Error("no path"), { data: { errorName: "NoPath", args: [t.address] } });
      const probe = hype / 200n > 10n ** 12n ? hype / 200n : hype; const [out, small] = await Promise.all([quoteBuy(pub, t.route, hype), quoteBuy(pub, t.route, probe)]);
      const impact = small > 0n ? 1 - (Number(out) / Number(hype)) / (Number(small) / Number(probe)) : null;
      return { ...base, out, path: t.route, impact };
    };
  let legs: PlannedLeg[] = [], shares = 0n, shareCost = 0;
  if (hasBasket) {
    legs = await Promise.all(f.picks.map((p) => legOf(p.token, wei((f.fill * p.weight) / 100))));
    // shares: about 10 dollars each by default, fewer when a token with few decimals would fall under the factory's floor
    const cost = f.fill, want = f.shareHype && f.shareHype > 0 ? f.shareHype : cost / 10; let n = Math.max(1, cost / want); if (n > 1e9) n = 1e9;
    shares = BigInt(Math.floor(n * 1e6)) * 10n ** 12n; if (shares < E18) shares = E18;
    for (const l of legs) { const most = (l.out * 98n * E18) / (100n * MIN_UNITS); if (most < shares) shares = most; }
    if (shares < E18) { const bad = legs.reduce((a, l) => (l.out < a.out ? l : a)); throw Object.assign(new Error("floor"), { data: { errorName: "BelowFloor", args: [bad.token] } }); }
    shares = (shares / 10n ** 12n) * 10n ** 12n;
    // tokens that some leg pays its holders in must be inside too: a speck of each, bought in the same transaction
    const need = new Set<string>(); const has = new Set(legs.map((l) => lc(l.token)));
    for (const p of f.picks) if (p.token.rewardAsset) need.add(isNative(p.token.rewardAsset) ? lc(WHYPE) : lc(p.token.rewardAsset));
    if (f.rule) need.add(lc(WHYPE)); // what a rules leg pays the shares lands as WHYPE
    if (coinSlice > 0n) need.add(quoteNative ? lc(WHYPE) : lc(f.pair.address));
    for (const a of need) {
      if (has.has(a)) continue; has.add(a);
      const speck = (4n * MIN_UNITS * shares) / E18;
      if (a === lc(WHYPE)) { legs.push({ token: WHYPE, symbol: "WHYPE", hype: speck, out: speck, path: [], claim: false, reward: true, impact: 0 }); continue; }
      const t = await reward(a); if (!t || !usable(t.route)) throw Object.assign(new Error("reward"), { data: { errorName: "NoPath", args: [a] } });
      let hype = 10n ** 12n; const got = await quoteBuy(pub, t.route, hype); hype = (hype * speck) / got + 1000n;
      let out = await quoteBuy(pub, t.route, hype); if (out < (speck * 3n) / 4n) { hype = 10n ** 12n; out = got; }
      legs.push({ token: t.address, symbol: t.symbol, hype, out, path: t.route, claim: !!t.rewardAsset, reward: true, impact: 0 });
    }
    if (legs.length + (coinSlice > 0n ? 1 : 0) + (f.rule ? 1 : 0) > 16) throw Object.assign(new Error("many"), { data: { errorName: "BadAssets", args: [] } });
const net = quoteIn * (1 - f.tier.total / 1e6), cap = (supply * unit) / 1.0001 ** tick18, lift = hasCoin && net > 0 ? (1 + net / cap) * (1 - f.tier.total / 1e6) : 1; // the price after the first buy, over the price paid
    shareCost = (Number(legs.reduce((a, l) => a + l.hype, 0n)) + Number(coinSlice) * lift) / Number(shares);
    for (const l of legs) if (!l.reward && l.impact != null && l.impact > 0.05) warnings.push(`${l.symbol}: this order moves its price by ${(l.impact * 100).toFixed(0)}%. Its pool is thin.`);
  }
  const poolHype = hasBasket ? wei(f.pool) : 0n;
  const floor = (v: bigint) => { const m = (v * BigInt(Math.floor((1 - slip) * 1e6))) / 1_000_000n; return m > 0n ? m : 1n; };
  const asLeg = (l: PlannedLeg) => ({ token: l.token as Address, path: l.path.map(keyOf), hype: l.hype, minOut: l.routes ? l.out : floor(l.out), claim: l.claim, routes: l.routes ?? [] });
  const text = f.coin, coin = {
    params: {
      name: text?.name.trim() ?? "", symbol: text?.symbol.trim() ?? "", metadataURI: text?.metadataURI ?? "",
      profile: { logo: text?.logo ?? "", description: text?.description.trim() ?? "", socials: { telegram: text?.telegram.trim() ?? "", twitter: text?.x.trim() ?? "", discord: text?.discord.trim() ?? "", website: text?.website.trim() ?? "", extra: "" } },
      configId: 0n, supply: f.supply, salt: f.salt, feeRecipients: [], feeShares: [], firstBuyAmount: 0n, firstBuyMinOut: hasCoin && firstBuy > 0n ? BigInt(Math.floor(coinsOut * (1 - slip) * (1 - 0.021) * 1e6)) * 10n ** 12n : 0n,
      permit: { deadline: 0n, v: 0, r: toHex(0, { size: 32 }), s: toHex(0, { size: 32 }) },
    },
    choice: { quote: f.pair.address as Address, epoch: f.epoch, shape: f.shape, tier: f.tier.id, window: f.window, openTick: f.pair.openTick, slackTicks: 200, ext: toHex(0, { size: 32 }) },
    quotePath: hasCoin && !quoteNative && firstBuy > 0n ? f.pair.route!.map(keyOf) : [], firstBuyHype: firstBuy, toBasketBps, split: (hasCoin ? [...f.split, f.floor ?? 0].map((s) => Math.round(s * 100)) : [10000, 0, 0, 0]) as unknown as readonly [number, number, number, number],
  };
  const basket = {
    name: f.basket?.name.trim() ?? "", symbol: f.basket?.symbol.trim() ?? "", shares, minShares: (shares * 95n) / 100n, poolHype, skip: f.skip ?? 0,
    rule: f.rule ? { on: true, fee: wei(f.rule.fee), toHolders: Math.round(f.rule.toHolders * 100), cap: f.rule.cap > 0 ? wei(f.rule.cap) : 0n, opensAt: BigInt(f.rule.opensAt) } : { on: false, fee: 0n, toHolders: 0, cap: 0n, opensAt: 0n },
    legs: legs.map(asLeg),
  };
  const value = BigInt(hasBasket ? f.skip ?? 0 : 0) * MIN_UNITS + (hasCoin ? (await launchFee) + firstBuy : 0n) + legs.reduce((a, l) => a + l.hype, 0n) + poolHype;
  const data = concat([encodeFunctionData({ abi: LAUNCHER_ABI, functionName: "launch", args: [coin as never, basket as never] }), builderSuffix(d.builder)]);
  return { value, shares, legs, firstBuy, coinsOut, coinsKept: firstBuy ? (coinsOut * Number(keep)) / Number(firstBuy) : 0, toBasketBps, poolHype, shareCost, data, args: { coin, basket }, warnings };
}
/** The same launch with its picture filled in. Only words change, so no price has to be asked again. */
export function withPicture(p: Plan, d: Deployed, logo: string, metadataURI: string): Plan {
  const c = p.args.coin as { params: { profile: object } }, coin = { ...c, params: { ...c.params, metadataURI, profile: { ...c.params.profile, logo } } };
  return { ...p, args: { ...p.args, coin }, data: concat([encodeFunctionData({ abi: LAUNCHER_ABI, functionName: "launch", args: [coin as never, p.args.basket as never] }), builderSuffix(d.builder)]) };
}
export const newSalt = () => { const b = new Uint8Array(32); crypto.getRandomValues(b); return keccak256(b); };
