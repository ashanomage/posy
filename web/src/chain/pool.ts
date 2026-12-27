// Liquidity anyone can add to a basket's HYPE pool, and take out again. It goes through Uniswap's own contract, which gives the
// owner a position in the form of an NFT; nothing of ours holds it.
import { encodeAbiParameters, encodeFunctionData, encodeAbiParameters as enc, keccak256, maxUint256, parseAbi, parseAbiParameters, type Address, type Hex, type PublicClient } from "viem";
import { basketPool, DOOR_ABI, keyOf, NATIVE, PERMIT2, PM, POSM, TOKEN_ABI } from "./core.ts"; import { makeShares, soon, type BasketInfo } from "./trade.ts"; import { ZAP, ZAP_ABI } from "./core.ts"; import type { Call } from "./wallet.ts";
const ABI = parseAbi(["function modifyLiquidities(bytes data, uint256 deadline) payable", "function ownerOf(uint256 id) view returns (address)", "function getPositionLiquidity(uint256 id) view returns (uint128)"]);
const P2 = parseAbi(["function allowance(address owner, address token, address spender) view returns (uint160 amount, uint48 expiration, uint48 nonce)", "function approve(address token, address spender, uint160 amount, uint48 expiration)"]), EXT = parseAbi(["function extsload(bytes32) view returns (bytes32)"]);
/** Not the very widest: a stranger could use up the last ticks with dust. The same edge our own locked pools have. */
const EDGE = 500000, KEY = "(address currency0, address currency1, uint24 fee, int24 tickSpacing, address hooks)", Q96 = 1n << 96n;
export type Position = { id: bigint; liquidity: bigint; hype: number; shares: number };
/** The pool's price as Uniswap keeps it: the square root of shares for one HYPE. */
async function sqrtOf(pub: PublicClient, basket: Address): Promise<bigint> { const k = keyOf(basketPool(basket)), id = keccak256(enc(parseAbiParameters("address, address, uint24, int24, address"), [k.currency0, k.currency1, k.fee, k.tickSpacing, k.hooks])); return BigInt(await pub.readContract({ address: PM, abi: EXT, functionName: "extsload", args: [keccak256(enc(parseAbiParameters("bytes32, uint256"), [id, 6n]))] })) & ((1n << 160n) - 1n); }
const pack = (codes: Hex, params: Hex[]) => encodeFunctionData({ abi: ABI, functionName: "modifyLiquidities", args: [encodeAbiParameters(parseAbiParameters("bytes, bytes[]"), [codes, params]), soon()] });
/** How much liquidity is at work in the pool right now. */
async function depth(pub: PublicClient, basket: Address): Promise<bigint> { const k = keyOf(basketPool(basket)), id = keccak256(enc(parseAbiParameters("address, address, uint24, int24, address"), [k.currency0, k.currency1, k.fee, k.tickSpacing, k.hooks])), slot = keccak256(enc(parseAbiParameters("bytes32, uint256"), [id, 6n])); return BigInt(await pub.readContract({ address: PM, abi: EXT, functionName: "extsload", args: [("0x" + (BigInt(slot) + 3n).toString(16).padStart(64, "0")) as Hex] })) & ((1n << 128n) - 1n); }
/** What the pool's price would be if a share cost exactly what it is worth. */
const fairOf = (value: number) => BigInt(Math.floor(2 ** 48 / Math.sqrt(value))) << 48n, off = (now: bigint, fair: bigint) => (now ? Math.abs((Number(now) / Number(fair)) ** 2 - 1) : 1);
export type Own = { door: Address; coin: Address } | undefined;
/** The first half: buy what the basket holds and make shares of it, give the permissions, and, when the pool's price is not what a share is worth, bring it there. */
export async function planAdd(pub: PublicClient, b: BasketInfo, user: Address, hype: bigint, own: Own): Promise<{ calls: Call[]; shares: bigint; half: bigint }> {
  const half = hype / 2n, [m, now, L] = await Promise.all([makeShares(pub, b, half), sqrtOf(pub, b.address), depth(pub, b.address)]); if (!m) throw new Error("no route"); const shares = (m.shares * 985n) / 1000n, fair = fairOf(b.value), calls: Call[] = [];
  calls.push({ to: ZAP, value: half, data: encodeFunctionData({ abi: ZAP_ABI, functionName: "zapIn", args: [{ composite: b.address, shares, routes: m.routes, maxSpend: m.spent.map(() => half), to: user, deadline: soon() }] }) });
  if (off(now, fair) > 0.01) fix: {
    // never with more than a fiftieth of what is being put in. A pool with real money in it may stand a few percent out, which is
    // fine to add to; one further out than that is somebody else's to trade back
    const far = off(now, fair) > 0.03; if (!own) { if (far) throw new Error("price out"); break fix; } const buys = fair < now, spend = !now || !L ? 0n : buys ? (((L * Q96) / fair - (L * Q96) / now) * 102n) / 100n + 1000n : (((L * (fair - now)) / Q96) * 102n) / 100n + 1000n; if (spend > (buys ? half : shares) / 50n) { if (far) throw new Error("price out"); break fix; }
    if (!buys && spend) calls.push({ to: b.address, data: encodeFunctionData({ abi: TOKEN_ABI, functionName: "approve", args: [own.door, spend] }) });
    calls.push({ to: own.door, value: buys ? spend : 0n, data: encodeFunctionData({ abi: DOOR_ABI, functionName: "level", args: [own.coin, buys ? 0n : spend] }) });
  }
  const [a, q] = await Promise.all([pub.readContract({ address: b.address, abi: TOKEN_ABI, functionName: "allowance", args: [user, PERMIT2] }), pub.readContract({ address: PERMIT2, abi: P2, functionName: "allowance", args: [user, b.address, POSM] })]);
  if (a < shares) calls.push({ to: b.address, data: encodeFunctionData({ abi: TOKEN_ABI, functionName: "approve", args: [PERMIT2, maxUint256] }) });
  if (q[0] < shares || BigInt(q[1]) < soon()) calls.push({ to: PERMIT2, data: encodeFunctionData({ abi: P2, functionName: "approve", args: [b.address, POSM, (1n << 160n) - 1n, Number(soon()) + 365 * 86400] }) });
  return { calls, shares, half };
}
/** The second half, made when the first has landed: the price is looked at once more, and only then does the money go in. Covers every price that matters, so it never stops working. */
export async function planMint(pub: PublicClient, basket: Address, value: number, user: Address, half: bigint, slip: number): Promise<Call> {
  const [p, have] = await Promise.all([sqrtOf(pub, basket), pub.readContract({ address: basket, abi: TOKEN_ABI, functionName: "balanceOf", args: [user] })]); if (off(p, fairOf(value)) > 0.03) throw new Error("price moved");
  // what the shares and the HYPE each allow; the smaller one is taken, with room for the price to move a little before it lands
  const beside = (((((half * p) / Q96) * p) / Q96) * 102n) / 100n, shares = beside < have ? beside : have, byHype = (half * p) / Q96, byShares = (shares * Q96) / p, room = BigInt(Math.round((100 - Math.min(slip, 5)) * 100)), liquidity = ((byHype < byShares ? byHype : byShares) * room) / 10000n, mostH = (((liquidity * Q96) / p) * 102n) / 100n + 1000n;
  const mint = encodeAbiParameters(parseAbiParameters(`${KEY}, int24, int24, uint256, uint128, uint128, address, bytes`), [keyOf(basketPool(basket)), -EDGE, EDGE, liquidity, mostH < half ? mostH : half, shares, user, "0x"]);
  // make the position, pay both sides, send the HYPE that was not needed back
  return { to: POSM, value: half, data: pack("0x020d14", [mint, encodeAbiParameters(parseAbiParameters("address, address"), [NATIVE, basket]), encodeAbiParameters(parseAbiParameters("address, address"), [NATIVE, user])]) };
}
/** The positions of one wallet in this pool. `ids`: every one ever made in it. */
export async function mine(pub: PublicClient, basket: Address, user: Address, ids: string[]): Promise<Position[]> {
  if (!ids.length) return []; const p = Number(await sqrtOf(pub, basket)) / 2 ** 96, r = await Promise.all(ids.map(async (x) => { const id = BigInt(x), who = await pub.readContract({ address: POSM, abi: ABI, functionName: "ownerOf", args: [id] }).catch(() => null); if (who?.toLowerCase() !== user.toLowerCase()) return null; const l = await pub.readContract({ address: POSM, abi: ABI, functionName: "getPositionLiquidity", args: [id] }); return { id, liquidity: l, hype: Number(l) / p / 1e18, shares: (Number(l) * p) / 1e18 }; }));
  return r.filter((x): x is Position => !!x && x.liquidity > 0n);
}
/** All of a position back to its owner: HYPE and shares, with every fee it has earned. */
export const takeOut = (basket: Address, x: Position, user: Address, slip: number): Call => { const k = (v: number) => BigInt(Math.floor(v * 1e6 * (1 - slip / 100))) * 10n ** 12n; return { to: POSM, data: pack("0x0311", [encodeAbiParameters(parseAbiParameters("uint256, uint128, uint128, bytes"), [x.id, k(x.hype), k(x.shares), "0x"]), encodeAbiParameters(parseAbiParameters("address, address, address"), [NATIVE, basket, user])]) }; };
