// One coin, one market, against many tokens at once: the launch, and buying and selling with HYPE. Every figure is asked from the chain.
import { concat, encodeFunctionData, decodeFunctionResult, hexToBytes, keccak256, numberToHex, type Address, type Hex, type PublicClient } from "viem";
import { planArgs, type FeePlan, builderSuffix, COMPOSITE_ABI, START_ABI, doorPool, keyOf, lc, ONE_ABI, onePool, WHYPE, type Deployed, type Hop, type PoolKey } from "./core.ts";
import { planLaunch, quoteBuy, wei, type Form, type PlannedLeg, type Token } from "./plan.ts"; import { makeShares, quoteSell, soon, type Quote } from "./trade.ts";

const NO_BASKET = { name: "", symbol: "", legs: [], shares: 0n, minShares: 0n, poolHype: 0n, rule: { on: false, fee: 0n, toHolders: 0, cap: 0n, opensAt: 0n }, skip: 0 } as const, ZERO = "0x0000000000000000000000000000000000000000" as Address;
/** A ten-millionth of a HYPE, for the price tag on the door that other sites trade through. */
const TAG = 10n ** 10n;
/** The way from HYPE to each token, in the order the composite will keep them: by address. */
const inOrder = (legs: readonly { token: string; path: readonly PoolKey[] }[]) => [...legs].sort((a, b) => (BigInt(a.token) < BigInt(b.token) ? -1 : 1)).map((x) => (lc(x.token) === lc(WHYPE) ? [] : [...x.path]));
export type OnePlan = { value: bigint; legs: PlannedLeg[]; shares: bigint; /** The coins of the first buy, as the chain answered. */ out: bigint; /** What the launch needs, a quarter over; not known if the node would not say. */ gas?: bigint; args: { l: Record<string, unknown>; b: unknown; plan: FeePlan | null }; /** Where it is sent: with a fee plan, to the contract that also hands the fees to the steward. */ to: Address; data: Hex };
/** Whether the coin faces one basket that exists already; otherwise a new one is made of the picks. */
export const facesOne = (picks: Form["picks"]) => picks.length === 1 && picks[0].token.kind === "basket" && !!picks[0].token.parts;
/** Why a token cannot be on the other side together with others: people must be able to buy it with HYPE afterwards. */
export const unsold = (t: Token) => t.kind === "basket" && !t.route?.length;

/** What the other side costs to buy does not change with the coin's name: kept for a moment, so a change of words asks the chain once, not five times. */
let priced: { key: string; t: number; p: ReturnType<typeof planLaunch> } | null = null;
const priceSide = (pub: PublicClient, f: Form, d: Deployed, reward: (a: string) => Promise<Token | null>) => {
  const key = JSON.stringify([f.picks.map((p) => [p.token.address, p.weight]), f.fill, f.pool, f.slip, f.skip, f.ease, f.shareHype && f.shareHype.toPrecision(2)]);
  if (priced?.key !== key || Date.now() - priced.t > 9000) { const now = { key, t: Date.now(), p: planLaunch(pub, f, d, 0n, reward) }; priced = now; now.p.catch(() => { if (priced === now) priced = null; }); } return priced.p;
};
/** Where a coin with these words lands (CREATE2 in One.sol), and a salt that puts it at an address starting with three zeros. Sites like DexScreener
 *  take the lower address of an unknown pair for the coin; any other way round they show every buy as a sale. */
let found: { key: string; salt: Hex } | null = null;
export function lowSalt(one: Address, master: Address, from: Address, want: Hex): Hex {
  const key = one + master + from + want; if (found?.key === key) return found.salt;
  const init = keccak256(concat(["0x3d602d80600a3d3981f3363d3d373d3d3d363d73", master, "0x5af43d82803e903d91602b57fd5bf3"])), a = new Uint8Array(64), b = new Uint8Array(85), seed = (BigInt(want) >> 32n) << 32n;
  a.set(hexToBytes(from), 12); b[0] = 255; b.set(hexToBytes(one), 1); b.set(hexToBytes(init), 53);
  for (let i = 0; i < 60000; i++) { const salt = numberToHex(seed + BigInt(i), { size: 32 }); a.set(hexToBytes(salt), 32); b.set(keccak256(a, "bytes"), 21); const h = keccak256(b, "bytes"); if (h[12] === 0 && h[13] < 16) { found = { key, salt }; return salt; } }
  return want;
}
export async function planOne(pub: PublicClient, f: Form & { cap: number; /** HYPE for the other side's own pool: half goes in as it is, half as shares. */ side?: number; /** Where the creator's side of the fees goes. */ plan?: { burn: number; hold: number } }, d: Deployed, from: Address, uri: string, reward: (a: string) => Promise<Token | null>): Promise<OnePlan> {
  const plan = d.start && d.steward ? { burn: f.plan?.burn ?? 0, hold: f.plan?.hold ?? 0, payees: [{ to: from, bps: 10000 }] } : null, to = (plan ? d.start : d.one)!;
  const by = plan ? d.start! : from, mine = plan ? (concat([from, `0x${f.salt.slice(42)}` as Hex]) as Hex) : f.salt; // there the salt begins with the launcher's own address
  const base = { name: f.coin!.name.trim(), symbol: f.coin!.symbol.trim(), uri, supply: f.supply, salt: d.master && lc(from) !== lc(WHYPE) ? lowSalt(d.one!, d.master as Address, by, mine) : mine, fee: f.tier.total, minCoins: 0n }; let l, b, value: bigint, legs: PlannedLeg[] = [], shares: bigint;
  if (facesOne(f.picks)) {
    const t = f.picks[0].token, hype = wei(f.fill), m = await makeShares(pub, { address: t.address as Address, value: t.hype ?? 0, hasPool: false, legs: t.parts!, routes: t.parts!.map((q) => q.route) }, hype); if (!m) throw Object.assign(new Error("no path"), { data: { errorName: "NoPath", args: [t.symbol] } });
    shares = (m.shares * BigInt(Math.floor((1 - Math.min(f.slip, 1.5) / 100) * 1e6))) / 1_000_000n; value = hype + TAG; l = { ...base, opening: wei(f.cap / t.hype!), pair: t.address as Address, shares, routes: m.routes }; b = NO_BASKET;
    legs = [{ token: t.address, symbol: t.symbol, hype, out: shares, path: [], routes: m.routes, claim: false, reward: false, impact: Math.max(0, 1 - ((Number(shares) / 1e18) * t.hype!) / f.fill) }];
  } else {
    const g = f.side ?? 0, p = await priceSide(pub, { ...f, coin: null, coinWeight: 0, keep: 0, fill: f.fill + g / 2, pool: g / 2, rule: null }, d, reward); shares = p.shares; legs = p.legs; value = p.value + TAG; b = { ...(p.args.basket as { legs: { token: string; path: readonly PoolKey[] }[] }), name: f.basket!.name.trim(), symbol: f.basket!.symbol.trim() };
    l = { ...base, opening: wei(f.cap / p.shareCost), pair: ZERO, shares: 0n, routes: inOrder((b as { legs: { token: string; path: readonly PoolKey[] }[] }).legs) };
  }
  // tried and measured in one trip. What is signed differs from this only in the least it may bring and in the name of the kept picture, which is as long as the one tried
  const data = encodeOne(l, b, plan, d), ask = { account: from, to, data, value }, [r, gas] = await Promise.all([pub.call(ask).catch((e) => { priced = null; throw e; }), pub.estimateGas(ask).then((g) => (g * 5n) / 4n, () => undefined)]), [, , out] = decodeFunctionResult({ abi: ONE_ABI, functionName: "launch", data: r.data! });
  return finish({ value, legs, shares, out, gas, args: { l, b, plan }, to, data }, f, d);
}
const encodeOne = (l: unknown, b: unknown, plan: FeePlan | null, d: Deployed) => concat([plan ? encodeFunctionData({ abi: START_ABI, functionName: "launch", args: [l as never, b as never, planArgs(plan)] }) : encodeFunctionData({ abi: ONE_ABI, functionName: "launch", args: [l as never, b as never] }), builderSuffix(d.builder)]);
/** The first buy may bring this much less than the chain just answered, and no less. */
const finish = (p: OnePlan, f: Form, d: Deployed): OnePlan => { const l = { ...p.args.l, minCoins: (p.out * BigInt(Math.round((100 - f.slip) * 100))) / 10000n }; return { ...p, args: { ...p.args, l }, data: encodeOne(l, p.args.b, p.args.plan, d) }; };
/** The same launch with its picture and words filled in. */
export const withUri = (p: OnePlan, d: Deployed, uri: string): OnePlan => { const l = { ...p.args.l, uri }; return { ...p, args: { ...p.args, l }, data: encodeOne(l, p.args.b, p.args.plan, d) }; };

export type OneSide = { pair: string; fee: number; value: number | null; routes: (Hop[] | null)[] };
const keys = (o: OneSide) => o.routes.map((r) => (r ?? []).map(keyOf)), less = (v: bigint, slip: number) => (v * BigInt(Math.round((100 - slip) * 100))) / 10000n;
/** HYPE for coins and back, through the coin's own HYPE pool, where every site can see the trade. One signature, no permission first. */
export async function tradeOne(pub: PublicClient, one: Address, door: Address, coin: Address, fee: number, buying: boolean, amount: bigint, slip: number): Promise<Quote> {
  const hop = [doorPool(coin, door, fee)], out = buying ? await quoteBuy(pub, hop, amount) : await quoteSell(pub, coin, hop, amount), min = less(out, slip); if (!out) throw new Error("no route");
  return { out, min, via: "one", other: null, calls: async (u) => ({ permits: [], call: { to: one, value: buying ? amount : 0n, data: encodeFunctionData({ abi: ONE_ABI, functionName: "trade", args: [coin, buying ? 0n : amount, min, u, soon()] }) } }) };
}
/** HYPE for coins: everything the other side holds is bought, its shares are made, and the coin is bought with them. */
export async function buyOne(pub: PublicClient, one: Address, coin: Address, o: OneSide, legs: { address: string; symbol: string }[], hype: bigint, slip: number): Promise<Quote> {
  const m = await makeShares(pub, { address: o.pair as Address, value: o.value ?? 0, hasPool: false, legs, routes: o.routes }, hype); if (!m) throw new Error("no route");
  const shares = less(m.shares, Math.min(slip, 1.5)), routes = keys(o), ask = (min: bigint, to: Address) => encodeFunctionData({ abi: ONE_ABI, functionName: "buy", args: [coin, shares, routes, min, to, soon()] });
  const r = await pub.call({ account: WHYPE, to: one, data: ask(0n, "0x00000000000000000000000000000000DeaDBeef"), value: hype }), out = decodeFunctionResult({ abi: ONE_ABI, functionName: "buy", data: r.data! }), min = less(out, slip);
  return { out, min, via: "one", other: null, calls: async (u) => ({ permits: [], call: { to: one, value: hype, data: ask(min, u) } }) };
}
/** Coins for HYPE. No permission to give first: the coin lets its own market take what its holder sells. */
export async function sellOne(pub: PublicClient, one: Address, coin: Address, o: OneSide, legs: { address: string; symbol: string }[], coins: bigint, slip: number): Promise<Quote> {
  const shares = await quoteSell(pub, coin, [onePool(coin, o.pair, o.fee)], coins), { out, skip, left } = await apart(pub, o, legs, shares), min = less(out, slip); if (!out) throw new Error("no route"); const routes = keys(o).map((r, i) => ((skip >> BigInt(i)) & 1n ? [] : r));
  return { out, min, via: "one", other: null, note: left.length ? `${left.join(", ")} cannot be sold right now, so that part would be lost. You could wait.` : undefined, calls: async (u) => ({ permits: [], call: { to: one, data: encodeFunctionData({ abi: ONE_ABI, functionName: "sell", args: [coin, coins, routes, skip, min, u, soon()] }) } }) };
}
/** What some shares bring in HYPE when they are taken apart and everything inside is sold. A token nobody buys any more is left out, so it never holds up the rest. */
async function apart(pub: PublicClient, o: OneSide, legs: { address: string; symbol: string }[], shares: bigint) {
  const got = await pub.readContract({ address: o.pair as Address, abi: COMPOSITE_ABI, functionName: "previewRedeem", args: [shares] }); let skip = 0n; const left: string[] = [];
  const v = await Promise.all(got.map(async (x, i) => { if (lc(legs[i].address) === lc(WHYPE)) return x; const y = x && o.routes[i]?.length ? await quoteSell(pub, legs[i].address as Address, o.routes[i]!, x).catch(() => 0n) : 0n; if (!y) { skip |= 1n << BigInt(i); if (x > 10_000_000n) left.push(legs[i].symbol); } return y; }));
  return { out: v.reduce((a, b) => a + b, 0n), skip, left };
}
export const claimOne = (one: Address, coin: Address, o: OneSide, min: bigint, to: Address) => ({ to: one, data: encodeFunctionData({ abi: ONE_ABI, functionName: "claimHype", args: [coin, keys(o), 0n, min, to, soon()] }) });
