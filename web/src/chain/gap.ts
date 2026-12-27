// A basket has two prices: what its own pool asks, and what is inside a share. When they drift apart anyone may buy the
// cheap side and sell the other in a single transaction, which pulls them together. The route contract keeps nothing,
// has no owner, and gives everything back unless it returns at least what was sent in.
import { encodeFunctionData, parseAbi, type Address, type PublicClient } from "viem";
import { basketPool, keyOf, lc, WHYPE } from "./core.ts";
import { soon, zapRoutes, type BasketInfo } from "./trade.ts";
import type { Call } from "./wallet.ts";
export const ROUTER = "0xa7A5AD16B896028725fa398b94D3E8Fe66Ea9908".toLowerCase() as Address;
const ABI = parseAbi([
  "struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }",
  "function arbPoolToRedeem(address composite, PoolKey pool, PoolKey[][] routes, uint256 minOut, uint256 deadline) payable returns (uint256 out)",
  "function arbMintToPool(address composite, uint256 shares, PoolKey[][] routes, uint256[] maxSpend, PoolKey pool, uint256 minOut, uint256 deadline) payable returns (uint256 out)",
]);
export type Close = { way: "make" | "redeem"; put: bigint; gain: bigint; tried: number; call: Call };
const MAX = 1n << 200n, wei = (n: number) => BigInt(Math.floor(n * 1e9)) * 10n ** 9n;
/** The best size to close a basket's gap with, or null when every size would cost more than it brings, gas included. */
export async function closeGap(pub: PublicClient, b: BasketInfo, pool: number, poolHype: number, most = Infinity): Promise<Close | null> {
  const way = pool > b.value ? "make" : "redeem", key = keyOf(basketPool(b.address)), room = Math.min(most, poolHype), gap = Math.abs(pool / b.value - 1);
  // moving a pool's price by g takes about half of g of its HYPE; look on both sides of that
  const sizes = [0.12, 0.25, 0.4, 0.6, 0.8, 1, 1.3].map((k) => Math.min(room, k * (gap / 2) * poolHype)).filter((x, i, a) => x > 1e-4 && a.indexOf(x) === i); if (!sizes.length) return null;
  const make = (put: number, min: bigint, value: bigint): Call => { const routes = zapRoutes(b); return { to: ROUTER, value, data: way === "redeem"
    ? encodeFunctionData({ abi: ABI, functionName: "arbPoolToRedeem", args: [b.address, key, routes.map((r, i) => (b.legs[i].kind === "rules" ? [] : r)), min, soon()] })
    : encodeFunctionData({ abi: ABI, functionName: "arbMintToPool", args: [b.address, wei(put / b.value), routes, routes.map(() => MAX), key, min, soon()] }) }; };
  const got = await Promise.all(sizes.map(async (put) => { const value = way === "make" ? wei(put * 1.6 + 0.01) : wei(put), c = make(put, 0n, value); try { const r = await pub.call({ account: WHYPE, to: c.to, data: c.data, value }); return { put, value, gain: BigInt(r.data ?? "0x0") - value }; } catch { return null; } }));
  const best = got.filter((x) => x != null).sort((x, y) => (y!.gain > x!.gain ? 1 : -1))[0]; const gas = (await pub.getGasPrice().catch(() => 0n)) * 1_300_000n; // measured: 0.8 to 1.2 million
  if (!best || best.gain <= gas) return null; void lc;
  return { way, put: best.value, gain: best.gain, tried: sizes.length, call: make(best.put, best.value + best.gain / 2n, best.value) };
}
