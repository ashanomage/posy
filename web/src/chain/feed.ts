// Plugging a coin that already trades on Montra into a basket. Two signatures: first say where its fees go, then hand
// the fee slot over. In that order nothing can be lost: until the slot is handed over, nothing has changed.
import { encodeAbiParameters, encodeFunctionData, keccak256, parseAbiParameters, type Address, type Hex, type PublicClient } from "viem";
import { FEEDER_ABI, HOOK_ABI, isNative, lc, SPLITTER_ABI, TOKEN_ABI } from "./core.ts";
import type { Call } from "./wallet.ts";
export type Source = { coin: Address; hook: Address; id: Hex; splitter: Address | null; slot: Hex | null; native: boolean; bps: number; state: "mine" | "handed" | "none"; line: { owner: string; rules: string; share: number } | null; waiting: bigint };
/** Who is paid this coin's fees now, seen from one wallet: it, the feeder on its behalf, or someone else. */
export async function sourceOf(pub: PublicClient, coin: Address, me: Address, feeder: Address): Promise<Source> {
  const rd = <T,>(address: Address, abi: unknown, functionName: string, args: unknown[] = []) => pub.readContract({ address, abi, functionName, args } as never) as Promise<T>;
  const [hook, id, asset] = await Promise.all([rd<Address>(coin, TOKEN_ABI, "hook"), rd<Hex>(coin, TOKEN_ABI, "poolId"), rd<Address>(coin, TOKEN_ABI, "rewardAsset")]), to = await rd<Address>(hook, HOOK_ABI, "recipientOf", [id]), o: Source = { coin, hook, id, splitter: null, slot: null, native: isNative(asset), bps: 0, state: "none", line: null, waiting: 0n };
  const pend = await rd<bigint>(hook, HOOK_ABI, "pendingCreator", [id]).catch(() => 0n); let who: string | null = null;
  if (lc(to) === lc(me) || lc(to) === lc(feeder)) { who = to; o.slot = keccak256(encodeAbiParameters(parseAbiParameters("address, bytes32"), [hook, id])); o.bps = 10000; o.waiting = pend; }
  else {
    const [r, w] = await Promise.all([rd<Address[]>(to, SPLITTER_ABI, "recipients"), rd<number[]>(to, SPLITTER_ABI, "shares")]).catch(() => [[], []] as [Address[], number[]]);
    for (const x of [feeder, me]) { const i = r.findIndex((a) => lc(a) === lc(x)); if (i < 0) continue; who = x; o.splitter = to; o.bps = Number(w[i]); o.slot = keccak256(encodeAbiParameters(parseAbiParameters("address, uint256"), [to, BigInt(i)])); o.waiting = (await rd<bigint>(to, SPLITTER_ABI, "owed", [x]).catch(() => 0n)) + (pend * BigInt(w[i])) / 10000n; if (x === me) break; if (lc((await rd<[string, string, number]>(feeder, FEEDER_ABI, "lines", [o.slot]))[0]) === lc(me)) break; }
  }
  if (!who || !o.slot) return o; const [owner, rules, share] = await rd<[string, string, number]>(feeder, FEEDER_ABI, "lines", [o.slot]); if (!isNative(owner)) o.line = { owner: lc(owner), rules: lc(rules), share: Number(share) };
  o.state = lc(who) === lc(me) ? "mine" : o.line && o.line.owner === lc(me) ? "handed" : "none"; return o;
}
const f = (feeder: Address, functionName: string, args: unknown[]): Call => ({ to: feeder, data: encodeFunctionData({ abi: FEEDER_ABI, functionName, args } as never) });
export const point = (feeder: Address, coin: Address, rules: Address, share: number) => f(feeder, "point", [coin, rules, Math.round(share * 100)]);
/** The second signature. Never built unless the first one is on the chain and names this wallet and this basket. */
export function handOver(s: Source, me: Address, rules: Address, feeder: Address): Call {
  if (s.state !== "mine" || !s.line || s.line.owner !== lc(me) || s.line.rules !== lc(rules)) throw new Error("not pointed yet");
  return s.splitter ? { to: s.splitter, data: encodeFunctionData({ abi: SPLITTER_ABI, functionName: "rotate", args: [feeder] }) } : { to: s.hook, data: encodeFunctionData({ abi: HOOK_ABI, functionName: "updateRecipient", args: [s.id, feeder] }) };
}
export const run = (feeder: Address, coin: Address) => f(feeder, "run", [coin]);
export const takeBack = (feeder: Address, coin: Address, to: Address) => f(feeder, "takeBack", [coin, to]);
export const claimFed = (feeder: Address, to: Address) => f(feeder, "claim", [to]);
