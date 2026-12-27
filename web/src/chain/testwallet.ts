// Only on the private test copy (VITE_FORK): a wallet with play money. The copy has the same chain number as the real one, so a
// real wallet could send real money from it. That is why this is the only wallet the test copy accepts. Its key is made here, for play, and is worth nothing.
import { getAddress, type EIP1193Provider, type Hex } from "viem"; import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
const RPC = import.meta.env.VITE_RPC as string, KEY = "posy.test.address", ID = "posy.test";
const rpc = async (method: string, params: unknown[] = []) => { const j = await (await fetch(RPC, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) })).json(); if (j.error) throw Object.assign(new Error(j.error.message), j.error); return j.result; };
const key = () => { let a = localStorage.getItem(KEY); if (!a || a.length !== 66) { a = generatePrivateKey(); localStorage.setItem(KEY, a); } return privateKeyToAccount(a as Hex); }, mine = () => getAddress(key().address);
let ready: Promise<unknown> | null = null;
/** The account is made on the copy the first time, with 500 play HYPE, and again after the copy is restarted. */
const prepare = () => (ready ??= (async () => { const a = mine(); await rpc("anvil_impersonateAccount", [a]); if (BigInt(await rpc("eth_getBalance", [a, "latest"])) < 10n ** 16n) await rpc("anvil_setBalance", [a, "0x" + (500n * 10n ** 18n).toString(16)]); })().catch((e) => { ready = null; throw e; }));
/** Stands in for the wallet's own window: nothing goes through until it is approved. */
function approve(value: string | undefined) {
  return new Promise<boolean>((done) => {
    const d = document.createElement("dialog"), v = Number(BigInt(value ?? "0x0")) / 1e18; d.className = "sheet testwallet"; d.setAttribute("aria-label", "Test wallet");
    d.innerHTML = `<p class="mono dim">Test wallet, play money</p><h2>Sign this?</h2><p>${v ? `It sends <b>${v.toLocaleString("en-US", { maximumFractionDigits: 5 })} play HYPE</b> on the test copy.` : "It sends no HYPE."} Your own wallet asks in its own window.</p><div><button type="button" class="btn plain" value="">Cancel</button><button type="button" class="btn main" value="1">Sign</button></div>`;
    let yes = false; d.querySelectorAll("button").forEach((b) => b.addEventListener("click", () => { yes = !!b.value; d.close(); })); d.addEventListener("close", () => { d.remove(); done(yes); }); document.body.append(d); d.showModal(); (d.querySelector(".main") as HTMLElement).focus();
  });
}
const provider = { on: () => {}, removeListener: () => {}, request: async ({ method, params = [] }: { method: string; params?: unknown[] }) => {
  if (method === "eth_accounts" || method === "eth_requestAccounts") { await prepare(); return [mine()]; }
  if (method === "eth_chainId") return "0x1863d"; if (method === "wallet_switchEthereumChain") return null; if (/^wallet_/.test(method)) throw Object.assign(new Error("Not supported"), { code: 4200 });
  if (method === "eth_sendTransaction") { const tx = params[0] as { value?: string }; await prepare(); if (!(await approve(tx.value))) throw Object.assign(new Error("User rejected the request."), { code: 4001 }); return rpc(method, [tx]); }
  if (method === "personal_sign") { if (!(await approve(undefined))) throw Object.assign(new Error("User rejected the request."), { code: 4001 }); return key().signMessage({ message: { raw: params[0] as Hex } }); } if (method === "eth_signTypedData_v4") { const j = JSON.parse(params[1] as string); delete j.types.EIP712Domain; return key().signTypedData(j); }
  return rpc(method, params); } } as unknown as EIP1193Provider;
export const testWallet = { id: ID, name: "Test wallet, play money", icon: "/mark.svg", provider };
