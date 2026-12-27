// Buying and selling a coin or a basket for HYPE. Quotes come from the chain at the moment they are asked for.
import { encodeAbiParameters, encodeFunctionData, maxUint256, parseAbi, parseAbiParameters, type Address, type Hex, type PublicClient } from "viem";
import { basketPool, COMPOSITE_ABI, isNative, keyOf, LAUNCH_ROUTER, lc, NATIVE, PERMIT2, rulesRoute, QUOTER, QUOTER_ABI, TOKEN_ABI, UR, WHYPE, ZAP, ZAP_ABI, type Hop } from "./core.ts";
import { pathFrom, quoteBuy } from "./plan.ts";
import type { Call } from "./wallet.ts";

const UR_ABI = parseAbi(["function execute(bytes commands, bytes[] inputs, uint256 deadline) payable"]);
const LR_ABI = parseAbi(["struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }", "struct Swap { PoolKey key; bool zeroForOne; uint128 amountIn; uint128 minAmountOut; address recipient; uint256 deadline; }", "function swapExactIn(Swap s) payable returns (uint256)"]);
const P2_ABI = parseAbi(["function allowance(address owner, address token, address spender) view returns (uint160 amount, uint48 expiration, uint48 nonce)", "function approve(address token, address spender, uint160 amount, uint48 expiration)"]);
/** Quotes are asked from WHYPE's address, which holds HYPE, for an address that is no part of any basket (the zap refuses one that is). */
const ANYONE = "0x00000000000000000000000000000000DeaDBeef" as Address;
const PATH = "(address intermediateCurrency, uint24 fee, int24 tickSpacing, address hooks, bytes hookData)";
type Path = ReturnType<typeof pathFrom>;
const back = (token: string, hops: Hop[]): Path => { let cur = lc(token); return [...hops].reverse().map((h) => { const next = lc(h.currency0) === cur ? h.currency1 : h.currency0; cur = lc(next); return { intermediateCurrency: next as Address, fee: h.fee, tickSpacing: h.tickSpacing, hooks: h.hooks as Address, hookData: "0x" as Hex }; }); };
export async function quoteSell(pub: PublicClient, token: Address, hops: Hop[], amount: bigint): Promise<bigint> {
  const { result } = await pub.simulateContract({ address: QUOTER, abi: QUOTER_ABI, functionName: "quoteExactInput", args: [{ exactCurrency: token, path: back(token, hops), exactAmount: amount }] }); return result[0];
}
const less = (v: bigint, slip: number) => (v * BigInt(Math.round((100 - slip) * 100))) / 10000n;
export const soon = () => BigInt(Math.floor(Date.now() / 1000) + 1200);
function v4(from: Address, to: Address, path: Path, amount: bigint, min: bigint, native: boolean): Hex {
  const v = encodeAbiParameters(parseAbiParameters("bytes, bytes[]"), ["0x070c0f", [
    encodeAbiParameters(parseAbiParameters(`(address currencyIn, ${PATH}[] path, uint256[] minHopPriceX36, uint128 amountIn, uint128 amountOutMinimum)`), [{ currencyIn: from, path, minHopPriceX36: [], amountIn: amount, amountOutMinimum: min }]),
    encodeAbiParameters(parseAbiParameters("address, uint256"), [from, amount]), encodeAbiParameters(parseAbiParameters("address, uint256"), [to, min])]]);
  const sweep = encodeAbiParameters(parseAbiParameters("address, address, uint256"), [NATIVE, "0x0000000000000000000000000000000000000001", 0n]);
  return encodeFunctionData({ abi: UR_ABI, functionName: "execute", args: native ? ["0x1004", [v, sweep], soon()] : ["0x10", [v], soon()] });
}
export type Quote = { out: bigint; min: bigint; via: "pool" | "mint" | "redeem" | "one" | "door"; other: bigint | null; note?: string; calls: (user: Address) => Promise<{ call: Call; permits: Call[] }> };

export async function buyCoin(pub: PublicClient, coin: Address, hops: Hop[], hype: bigint, slip: number): Promise<Quote> {
  const out = await quoteBuy(pub, hops, hype), min = less(out, slip);
  return { out, min, via: "pool", other: null, calls: async () => ({ permits: [], call: { to: UR, data: v4(NATIVE, coin, pathFrom(hops), hype, min, true), value: hype } }) };
}
async function sellCalls(pub: PublicClient, user: Address, token: Address, hops: Hop[], amount: bigint, min: bigint) {
  const permits: Call[] = [], h = hops[0], allow = (who: Address) => pub.readContract({ address: token, abi: TOKEN_ABI, functionName: "allowance", args: [user, who] }), approve = (who: Address): Call => ({ to: token, data: encodeFunctionData({ abi: TOKEN_ABI, functionName: "approve", args: [who, maxUint256] }) });
  if (hops.length === 1 && isNative(h.currency0)) { if ((await allow(LAUNCH_ROUTER)) < amount) permits.push(approve(LAUNCH_ROUTER)); return { permits, call: { to: LAUNCH_ROUTER, data: encodeFunctionData({ abi: LR_ABI, functionName: "swapExactIn", args: [{ key: keyOf(h), zeroForOne: false, amountIn: amount, minAmountOut: min, recipient: user, deadline: soon() }] }) } }; }
  const [a, p] = await Promise.all([allow(PERMIT2), pub.readContract({ address: PERMIT2, abi: P2_ABI, functionName: "allowance", args: [user, token, UR] })]);
  if (a < amount) permits.push(approve(PERMIT2));
  if (p[0] < amount || BigInt(p[1]) < soon()) permits.push({ to: PERMIT2, data: encodeFunctionData({ abi: P2_ABI, functionName: "approve", args: [token, UR, (1n << 160n) - 1n, Number(soon()) + 365 * 86400] }) });
  return { permits, call: { to: UR, data: v4(token, NATIVE, back(token, hops), amount, min, false) } };
}
export async function sellCoin(pub: PublicClient, coin: Address, hops: Hop[], amount: bigint, slip: number): Promise<Quote> {
  const out = await quoteSell(pub, coin, hops, amount), min = less(out, slip);
  return { out, min, via: "pool", other: null, calls: (u) => sellCalls(pub, u, coin, hops, amount, min) };
}
export type BasketInfo = { address: Address; value: number; hasPool: boolean; legs: { address: string; symbol: string; kind?: string }[]; routes: (Hop[] | null)[] };
export const zapRoutes = (b: BasketInfo) => b.legs.map((l, i) => (lc(l.address) === lc(WHYPE) ? [] : l.kind === "rules" ? rulesRoute(l.address).map(keyOf) : (b.routes[i] ?? []).map(keyOf)));
const zappable = (b: BasketInfo) => b.legs.every((l, i) => lc(l.address) === lc(WHYPE) || l.kind === "rules" || !!b.routes[i]?.length);

/** How many shares of a basket this HYPE can make, by buying every token inside through Montra's zap. Asked from the chain. */
export async function makeShares(pub: PublicClient, b: BasketInfo, hype: bigint): Promise<{ shares: bigint; spent: readonly bigint[]; routes: ReturnType<typeof zapRoutes> } | null> {
  if (!zappable(b) || !(b.value > 0)) return null; const routes = zapRoutes(b), max = 1n << 200n, sum = (x: readonly bigint[]) => x.reduce((p, q) => p + q, 0n);
  const ask = async (shares: bigint) => (await pub.simulateContract({ account: WHYPE, address: ZAP, abi: ZAP_ABI, functionName: "zapIn", value: hype * 3n, args: [{ composite: b.address, shares, routes, maxSpend: b.legs.map(() => max), to: ANYONE, deadline: max }] })).result;
  // three sizes asked in one go give the price curve; the size that spends the HYPE is read off it, then checked
  const H = Number(hype) * 0.999, try_ = (await Promise.all([0.8, 0.94, 0.985].map(async (k) => { const n = BigInt(Math.floor((Number(hype) / b.value) * k)); return ask(n).then((v) => [Number(n), Number(sum(v)) / Number(n)] as const, () => null); }))).filter((x) => x != null);
  if (!try_.length) return null; const [p, q] = [try_[0], try_.at(-1)!], each = (n: number) => (q[0] === p[0] ? p[1] : Math.max(p[1] * 0.5, p[1] + ((q[1] - p[1]) * (n - p[0])) / (q[0] - p[0])));
  let n = q[0]; for (let i = 0; i < 30; i++) n = (n + H / each(n)) / 2; let shares = BigInt(Math.floor(n)), spent = await ask(shares);
  for (let i = 0; i < 3 && (sum(spent) > hype || (i === 0 && sum(spent) * 100n < hype * 98n)); i++) { shares = (shares * hype * (sum(spent) > hype ? 9950n : 9990n)) / (sum(spent) * 10000n); spent = await ask(shares); }
  return { shares, spent, routes };
}
/** Two ways in: the basket's own pool, or buying every token inside and minting. The better one is taken. */
export async function buyBasket(pub: PublicClient, b: BasketInfo, hype: bigint, slip: number): Promise<Quote> {
  const routes = zapRoutes(b), zap = () => makeShares(pub, b, hype);
  const [p, z] = await Promise.all([b.hasPool ? quoteBuy(pub, [basketPool(b.address)], hype).catch(() => null) : null, zap().catch(() => null)]);
  if (p == null && !z) throw new Error("no route");
  if (z && (p == null || z.shares > p)) {
    // A mint asks for an exact number of shares, so the room for a price move is on the HYPE side: ask for a little under
    // what the HYPE could buy; whatever is not spent comes back in the same transaction.
    const shares = less(z.shares, Math.min(slip, 1.5));
    return { out: shares, min: shares, via: "mint", other: p, calls: async (u) => ({ permits: [], call: { to: ZAP, value: hype, data: encodeFunctionData({ abi: ZAP_ABI, functionName: "zapIn", args: [{ composite: b.address, shares, routes, maxSpend: z.spent.map(() => hype), to: u, deadline: soon() }] }) } }) };
  }
  const min = less(p!, slip); return { out: p!, min, via: "pool", other: z?.shares ?? null, calls: async () => ({ permits: [], call: { to: UR, data: v4(NATIVE, b.address, pathFrom([basketPool(b.address)]), hype, min, true), value: hype } }) };
}

/** Two ways out: the pool, or handing the shares back and selling what is inside. */
export async function sellBasket(pub: PublicClient, b: BasketInfo, shares: bigint, slip: number): Promise<Quote> {
  const routes = zapRoutes(b);
  const redeem = async () => {
    const got = await pub.readContract({ address: b.address, abi: COMPOSITE_ABI, functionName: "previewRedeem", args: [shares] });
    let skip = 0n; const outs = await Promise.all(got.map(async (v, i) => { if (lc(b.legs[i].address) === lc(WHYPE)) return v; if (!v || !b.routes[i]?.length) { skip |= 1n << BigInt(i); return 0n; } const o = await quoteSell(pub, b.legs[i].address as Address, b.routes[i]!, v).catch(() => 0n); if (!o) skip |= 1n << BigInt(i); return o; }));
    return { got, outs, skip, sum: outs.reduce((x, y) => x + y, 0n) };
  };
  const [p, r] = await Promise.all([b.hasPool ? quoteSell(pub, b.address, [basketPool(b.address)], shares).catch(() => null) : null, redeem().catch(() => null)]);
  if (p == null && !r?.sum) throw new Error("no route");
  if (r && (p == null || r.sum > p)) return { out: r.sum, min: less(r.sum, slip), via: "redeem", other: p, calls: async (u) => {
    const permits: Call[] = []; if ((await pub.readContract({ address: b.address, abi: TOKEN_ABI, functionName: "allowance", args: [u, ZAP] })) < shares) permits.push({ to: b.address, data: encodeFunctionData({ abi: TOKEN_ABI, functionName: "approve", args: [ZAP, maxUint256] }) });
    const off = (i: number) => (r.skip >> BigInt(i)) & 1n;
    return { permits, call: { to: ZAP, data: encodeFunctionData({ abi: ZAP_ABI, functionName: "zapOut", args: [{ composite: b.address, shares, skipMask: r.skip, minAssets: r.got.map((v, i) => (off(i) ? 0n : v)), routes: routes.map((x, i) => (off(i) ? [] : x)), minOut: r.outs.map((v, i) => (off(i) || lc(b.legs[i].address) === lc(WHYPE) ? 0n : less(v, slip))), to: u, deadline: soon() }] }) } };
  } };
  const min = less(p!, slip); return { out: p!, min, via: "pool", other: r?.sum ?? null, calls: (u) => sellCalls(pub, u, b.address, [basketPool(b.address)], shares, min) };
}

/** What Uniswap's router needs before it may move a token of the user's. */
async function urPermits(pub: PublicClient, user: Address, token: Address, amount: bigint): Promise<Call[]> {
  const [a, p] = await Promise.all([pub.readContract({ address: token, abi: TOKEN_ABI, functionName: "allowance", args: [user, PERMIT2] }), pub.readContract({ address: PERMIT2, abi: P2_ABI, functionName: "allowance", args: [user, token, UR] })]), out: Call[] = [];
  if (a < amount) out.push({ to: token, data: encodeFunctionData({ abi: TOKEN_ABI, functionName: "approve", args: [PERMIT2, maxUint256] }) });
  if (p[0] < amount || BigInt(p[1]) < soon()) out.push({ to: PERMIT2, data: encodeFunctionData({ abi: P2_ABI, functionName: "approve", args: [token, UR, (1n << 160n) - 1n, Number(soon()) + 365 * 86400] }) }); return out;
}
/** One token for another along these pools, in one swap: a coin inside for the coin itself, or the other way round. */
export async function swapAlong(pub: PublicClient, from: Address, hops: Hop[], amount: bigint, slip: number): Promise<Quote> {
  let cur = lc(from); const path: Path = hops.map((h) => { const next = lc(h.currency0) === cur ? h.currency1 : h.currency0; cur = lc(next); return { intermediateCurrency: next as Address, fee: h.fee, tickSpacing: h.tickSpacing, hooks: h.hooks as Address, hookData: "0x" as Hex }; }), to = path.at(-1)!.intermediateCurrency;
  const { result } = await pub.simulateContract({ address: QUOTER, abi: QUOTER_ABI, functionName: "quoteExactInput", args: [{ exactCurrency: from, path, exactAmount: amount }] }), out = result[0], min = less(out, slip); if (!out) throw new Error("no route");
  return { out, min, via: "door", other: null, calls: async (u) => ({ permits: await urPermits(pub, u, from, amount), call: { to: UR, data: v4(from, to, path, amount, min, false) } }) };
}
