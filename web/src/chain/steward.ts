// Fee promises, staking and takeovers: what the pages ask of the steward contract. Every rule is the contract's own; this only writes the calls.
import { encodeFunctionData, parseSignature, type Address, type Hex } from "viem";
import { CHAIN_ID, planArgs, type FeePlan, keyOf, ONE_ABI, OWNER_ABI, STEWARD_ABI, type Hop } from "./core.ts"; import { pub, type Call, type Session } from "./wallet.ts"; import type { OneSide } from "./one.ts";
export type Payee = { to: string; bps: number };
export type { FeePlan };
export type Ask = { id: number; coin: string; by: string; lead: string; words: string; t: number; yes: number | null; yt: number | null; answer: string | null; backing?: number; need?: number; okAt?: number | null; bySilence?: number | null; byBacking?: number | null; readyAt?: number | null; seen?: number; state: "waiting" | "agreed" | "counting" | "refused" | "done" | "closed" | "?" };
export type Steward = { lead: string; nextLead: string | null; burn: number; hold: number; payees: Payee[]; next: (FeePlan & { at: number }) | null; seen: number; pot: number; burned: number; spent: number; runAt: number; staked: number; waiting: number; paid: number; circulating: number; stakers: number; top: { who: string; v: number }[]; paidSoFar: { creator: number; burn: number; hold: number }; log: Entry[]; requests: Ask[] };
export type Entry = { t: number; kind: "joined" | "plan" | "announced" | "dropped" | "takeover" | "handed" | "here" | "asked" | "agreed" | "refused"; who: string | null; burn?: number; hold?: number; payees?: Payee[]; at?: number; id?: number; from?: string };
const A = planArgs;
const say = (to: Address, functionName: string, args: unknown[]): Call => ({ to, data: encodeFunctionData({ abi: STEWARD_ABI, functionName, args } as never) as Hex });
export const soon_ = () => BigInt(Math.floor(Date.now() / 1000) + 1200);
export const change = (s: Address, coin: string, p: FeePlan) => say(s, "change", [coin, A(p)]), enact = (s: Address, coin: string) => say(s, "enact", [coin]), drop = (s: Address, coin: string) => say(s, "drop", [coin]), here = (s: Address, coin: string) => say(s, "here", [coin]);
export const handOver = (s: Address, coin: string, to: string) => say(s, "handOver", [coin, to]), accept = (s: Address, coin: string) => say(s, "accept", [coin]), buyback = (s: Address, coin: string) => say(s, "buyback", [coin]);
export const askFor = (s: Address, coin: string, lead: string, words: string) => say(s, "ask", [coin, lead, words]), judge = (s: Address, id: number, yes: boolean, words: string) => say(s, "judged", [BigInt(id), yes, words]), back = (s: Address, coin: string, id: number) => say(s, "back", [coin, BigInt(id)]), takeOver = (s: Address, id: number) => say(s, "takeOver", [BigInt(id)]), unstake = (s: Address, coin: string, v: bigint) => say(s, "unstake", [coin, v]);
/** Two signatures, once, for a coin that was launched without a plan: the owner names it, then hands the fees over. The second cannot be undone. */
export const joinWith = async (one: Address, s: Address, coin: string, p: FeePlan, lead: string): Promise<Call[]> => { const purse = await pub.readContract({ address: s, abi: STEWARD_ABI, functionName: "purseOf", args: [coin as Address] }); return [say(s, "join", [coin, lead, A(p)]), { to: one, data: encodeFunctionData({ abi: OWNER_ABI, functionName: "moveOwner", args: [coin as Address, purse] }) }]; };
/** Stakes with one free signature and one transaction: the first lets the contract take just these coins. */
export async function stake(s: Address, me: Session, coin: Address, name: string, v: bigint): Promise<Call> {
  const deadline = soon_(), nonce = await pub.readContract({ address: coin, abi: [{ type: "function", name: "nonces", stateMutability: "view", inputs: [{ type: "address" }], outputs: [{ type: "uint256" }] }] as const, functionName: "nonces", args: [me.address] });
  const T = { EIP712Domain: [{ name: "name", type: "string" }, { name: "version", type: "string" }, { name: "chainId", type: "uint256" }, { name: "verifyingContract", type: "address" }], Permit: [{ name: "owner", type: "address" }, { name: "spender", type: "address" }, { name: "value", type: "uint256" }, { name: "nonce", type: "uint256" }, { name: "deadline", type: "uint256" }] };
  const sig = (await me.provider.request({ method: "eth_signTypedData_v4", params: [me.address, JSON.stringify({ types: T, primaryType: "Permit", domain: { name, version: "1", chainId: CHAIN_ID, verifyingContract: coin }, message: { owner: me.address, spender: s, value: v.toString(), nonce: nonce.toString(), deadline: deadline.toString() } })] } as never)) as Hex, { r, s: z, v: yv, yParity } = parseSignature(sig);
  return say(s, "stakeWithPermit", [coin, v, deadline, Number(yv ?? BigInt(27 + yParity)), r, z]);
}
const routes = (o: { routes: (Hop[] | null)[] }) => o.routes.map((r) => (r ?? []).map(keyOf));
/** Everything this wallet is owed from a coin, as creator or as staker, paid in HYPE. */
export const claim = (s: Address, coin: string, o: OneSide, min: bigint, to: Address) => say(s, "claimHype", [coin, routes(o), 0n, min, to, soon_()]);
/** What that would bring now, asked from the chain. */
export const owed = (s: Address, coin: string, o: OneSide, me: Address) => pub.call({ account: me, ...claim(s, coin, o, 0n, me) }).then((r) => BigInt(r.data && r.data !== "0x" ? r.data : 0), () => 0n);
export const myStake = (s: Address, coin: string, me: Address) => pub.readContract({ address: s, abi: STEWARD_ABI, functionName: "stakeOf", args: [coin as Address, me] }).then(([coins, , backs]) => ({ coins, backs: Number(backs) }));
export const ownerOf = (one: Address, coin: string) => pub.readContract({ address: one, abi: ONE_ABI, functionName: "markets", args: [coin as Address] }).then((x) => x[1] as string);
/** A message the wallet signs. It costs nothing and moves nothing. */
export const signText = async (me: Session, text: string) => (await me.provider.request({ method: "personal_sign", params: ["0x" + [...new TextEncoder().encode(text)].map((b) => b.toString(16).padStart(2, "0")).join(""), me.address] } as never)) as Hex;
/** The words the server expects to have been signed for a change of a coin's page. */
export const profileWords = (b: { coin: string; image: string; x: string; telegram: string; website: string; about: string; news: string; t: number }) => `Posy: change the page of ${b.coin.toLowerCase()}\n\nPicture: ${b.image || "as it is"}\nX: ${b.x || "none"}\nTelegram: ${b.telegram || "none"}\nWebsite: ${b.website || "none"}\nAbout: ${b.about || "none"}\nNews: ${b.news || "none"}\n\nTime: ${b.t}\nThis costs nothing and moves nothing.`;
