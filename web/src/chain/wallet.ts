// The visitor's own wallet, found the standard way (EIP-6963). Everything is built here and signed there; the site never
// holds funds or keys. Every transaction is tried on the chain first, so a wallet never opens for one that would fail.
import { createPublicClient, custom, createWalletClient, decodeErrorResult, defineChain, getAddress, http, parseAbi, type Address, type EIP1193Provider, type Hex, type TransactionReceipt } from "viem";
import { testWallet } from "./testwallet.ts";
import { CHAIN_ID, FEEDER_ABI, LAUNCHER_ABI, MULTICALL3, ONE_ABI, RULES_ABI, START_ABI, STEWARD_ABI, WORKS_ABI, ZAP_ABI, type Deployed } from "./core.ts";

import { both, MAIN, SPARE } from "./link.ts";
const OWN = import.meta.env.VITE_RPC as string | undefined, RPC = OWN ?? MAIN;
export const elysium = defineChain({ id: CHAIN_ID, name: "Elysium", nativeCurrency: { name: "HYPE", symbol: "HYPE", decimals: 18 }, rpcUrls: { default: { http: [RPC] } }, contracts: { multicall3: { address: MULTICALL3 } } });
// the node answers one question or fifty in the same time, so reads made together go together
export const pub = createPublicClient({ chain: elysium, batch: { multicall: { wait: 6, batchSize: 24576 } }, transport: OWN ? http(OWN, { batch: { wait: 8, batchSize: 50 }, retryCount: 4, retryDelay: 600, timeout: 30000 }) : both() });
/** The addresses are written into the page when it is built, so nothing waits for them; the file is only read while developing. */
const baked = (window as unknown as { __posy?: Deployed }).__posy;
export const deployed: Promise<Deployed> = baked ? Promise.resolve(baked) : fetch(import.meta.env.VITE_FORK ? "/posy.fork.json" : "/posy.json", { cache: "no-cache" }).then((r) => r.json());

export type WalletInfo = { id: string; name: string; icon: string; provider: EIP1193Provider };
export type Session = { address: Address; provider: EIP1193Provider; name: string; chain: number | null };
const found = new Map<string, WalletInfo>(), KEY = "posy.wallet";
window.addEventListener("eip6963:announceProvider", (e) => { const d = (e as CustomEvent).detail as { info: { uuid: string; name: string; icon: string; rdns: string }; provider: EIP1193Provider }; found.set(d.info.rdns || d.info.uuid, { id: d.info.rdns || d.info.uuid, name: d.info.name, icon: d.info.icon, provider: d.provider }); });
window.dispatchEvent(new Event("eip6963:requestProvider"));
export function wallets(): WalletInfo[] {
  window.dispatchEvent(new Event("eip6963:requestProvider"));
  // the private test copy never touches a real wallet: only its own, or the one the automated tests bring
  if (import.meta.env.VITE_FORK) return navigator.webdriver ? [...found.values()].filter((w) => w.id === "test.wallet") : [testWallet];
  const list = [...found.values()], eth = (window as unknown as { ethereum?: EIP1193Provider }).ethereum;
  if (!list.length && eth) list.push({ id: "injected", name: "Browser wallet", icon: "", provider: eth });
  return list;
}
const chainOf = async (p: EIP1193Provider) => parseInt((await p.request({ method: "eth_chainId" })) as string, 16);
async function session(w: WalletInfo, ask: boolean): Promise<Session | null> {
  const [a] = (await w.provider.request({ method: ask ? "eth_requestAccounts" : "eth_accounts" } as never)) as string[];
  return a ? { address: getAddress(a), provider: w.provider, name: w.name, chain: await chainOf(w.provider).catch(() => null) } : null;
}
export async function connect(w: WalletInfo) { const s = await session(w, true); if (s) localStorage.setItem(KEY, w.id); return s; }
export async function resume() { const id = localStorage.getItem(KEY); if (!id) return null; await new Promise((r) => setTimeout(r, 250)); const w = wallets().find((x) => x.id === id); return w ? session(w, false).catch(() => null) : null; }
export const forget = () => localStorage.removeItem(KEY);
export async function toElysium(p: EIP1193Provider) {
  const hex = ("0x" + CHAIN_ID.toString(16)) as Hex;
  if ((await chainOf(p)) === CHAIN_ID) return;
  try { await p.request({ method: "wallet_switchEthereumChain", params: [{ chainId: hex }] }); }
  catch (e) {
    const code = (e as { code?: number; data?: { originalError?: { code?: number } } }).data?.originalError?.code ?? (e as { code?: number }).code;
    if (code !== 4902 && code !== -32603) throw e;
    await p.request({ method: "wallet_addEthereumChain", params: [{ chainId: hex, chainName: "Elysium", nativeCurrency: elysium.nativeCurrency, rpcUrls: [SPARE, MAIN], blockExplorerUrls: ["https://elysium.kinetiq.xyz"] }] } as never);
  }
}

export type Call = { to: Address; data: Hex; value?: bigint };
const ERRORS = [...LAUNCHER_ABI, ...WORKS_ABI, ...RULES_ABI, ...FEEDER_ABI, ...ZAP_ABI, ...ONE_ABI, ...STEWARD_ABI, ...START_ABI, ...parseAbi(["error TooLittleReceived(uint256 got, uint256 min)", "error V4TooLittleReceived(uint256 min, uint256 got)"])].filter((x) => x.type === "error");
/** The contract's own error, named, out of whatever the node wrapped it in. */
export function known(e: unknown): Error & { data?: { errorName?: string; args?: readonly unknown[] } } {
  if ((e as { data?: { errorName?: string } })?.data?.errorName) return e as Error; let x = e as { data?: unknown; cause?: unknown } | undefined, raw: Hex | undefined;
  for (let i = 0; x && i < 8; i++) { const d = x.data as { data?: Hex } | Hex | undefined; if (typeof d === "string" && d.length >= 10) raw = d; else if (d && typeof d === "object" && typeof d.data === "string") raw = d.data; x = x.cause as typeof x; }
  if (raw) { try { const r = decodeErrorResult({ abi: ERRORS, data: raw }); return Object.assign(new Error(r.errorName), { data: { errorName: r.errorName, args: r.args ?? [] } }); } catch { return new Error("revert " + raw.slice(0, 74), { cause: e }); } }
  return e as Error;
}
/** Try it on the chain, exactly as it would be sent. Throws with the contract's own error named. */
export async function simulate(from: Address, c: Call): Promise<Hex> { try { return (await pub.call({ account: from, to: c.to, data: c.data, value: c.value })).data ?? "0x"; } catch (e) { throw known(e); } }
/** What the network charges now. Left to themselves, wallets add a tip of three times the price itself, which buys nothing here: the chain
 *  takes transactions in the order they come. A third is left above today's price, in case it moves before it lands; it is not paid otherwise. */
type Fee = { maxFeePerGas: bigint; maxPriorityFeePerGas: bigint }; let fee: { t: number; p: Promise<Fee | undefined> } | null = null;
export const fees = (): Promise<Fee | undefined> => { if (fee && Date.now() - fee.t < 12000) return fee.p; const old = fee && Date.now() - fee.t < 60000 ? fee.p : null, now = { t: Date.now(), p: pub.getBlock().then((b) => (b.baseFeePerGas == null ? undefined : { maxFeePerGas: (b.baseFeePerGas * 4n) / 3n + TIP, maxPriorityFeePerGas: TIP }), () => { if (fee === now) fee = null; return undefined; }) }; fee = now; return old ?? now.p; }; // a price up to a minute old is good enough, and the next one is on its way
const TIP = 1_000_000n; // a thousandth of a gwei: some wallets read none at all as "not set" and put their own
/** What so much gas costs today, in HYPE. */
export const gasCost = async (gas: bigint) => { const f = await fees(); return f ? Number(gas * ((f.maxFeePerGas - TIP) * 3n / 4n + TIP)) / 1e18 : 0; };
export type Stage = "checking" | "sign" | "landing";
/** Tries it on the chain and measures its gas, in one trip. A quarter is added: a wallet left to guess can cut it so fine that the launch
 *  runs out of gas while landing. What is not used is not paid. */
export async function check(from: Address, c: Call): Promise<bigint | undefined> {
  fees(); const gas = pub.estimateGas({ account: from, to: c.to, data: c.data, value: c.value }).then((g) => (g * 5n) / 4n, () => undefined); await simulate(from, c); return gas;
}
/** `tried`: these very bytes were checked a moment ago, and this is the gas they need. */
export async function send(s: Session, c: Call, on?: (x: Stage) => void, tried?: { gas?: bigint }): Promise<TransactionReceipt> {
  on?.("checking"); await toElysium(s.provider); const [gas, price] = await Promise.all([tried ? tried.gas : check(s.address, c), fees()]);
  on?.("sign"); const hash = await createWalletClient({ chain: elysium, transport: custom(s.provider), account: s.address }).sendTransaction({ to: c.to, data: c.data, value: c.value ?? 0n, gas, ...price });
  on?.("landing"); const r = await pub.waitForTransactionReceipt({ hash, timeout: 120000, pollingInterval: 350 });
  if (r.status !== "success") throw Object.assign(new Error("reverted on chain"), { data: { errorName: "LandedLate" } }); return r;
}
async function canBatch(s: Session) {
  const hex = ("0x" + CHAIN_ID.toString(16)) as Hex;
  try { const c = (await Promise.race([s.provider.request({ method: "wallet_getCapabilities", params: [s.address, [hex]] } as never), new Promise((r) => setTimeout(() => r(null), 2000))])) as Record<string, { atomic?: { status?: string } }> | null; return c?.[hex]?.atomic?.status === "supported"; } catch { return false; }
}
/** Several calls: one signature where the wallet can batch, one after another where it cannot. */
export async function sendMany(s: Session, calls: Call[], on?: (x: Stage, i: number) => void) {
  if (calls.length > 1 && (await canBatch(s))) {
    on?.("checking", 0); await toElysium(s.provider); on?.("sign", 0); const hex = ("0x" + CHAIN_ID.toString(16)) as Hex;
    const res = (await s.provider.request({ method: "wallet_sendCalls", params: [{ version: "2.0.0", chainId: hex, from: s.address, atomicRequired: true, calls: calls.map((c) => ({ to: c.to, data: c.data, value: c.value ? "0x" + c.value.toString(16) : undefined })) }] } as never)) as { id: string } | string, id = typeof res === "string" ? res : res.id;
    on?.("landing", 0);
    for (let i = 0; i < 100; i++) { await new Promise((r) => setTimeout(r, 1000)); const st = (await s.provider.request({ method: "wallet_getCallsStatus", params: [id] } as never)) as { status: number | string; receipts?: { status: string }[] }; if (st.status === 200 || st.status === "CONFIRMED") { if (st.receipts?.some((r) => r.status !== "0x1" && r.status !== "success")) throw new Error("reverted on chain"); return; } if (typeof st.status === "number" && st.status >= 400) throw new Error("reverted on chain"); }
    throw new Error("timeout");
  }
  for (let i = 0; i < calls.length; i++) await send(s, calls[i], (x) => on?.(x, i));
}
