// Posy's keeper: moves earned fees to where they belong. Every call it makes is open to anyone; it can take nothing.
//   KEEPER_KEY=… RPC=… CONFIG=…/posy.json API=http://127.0.0.1:8797 node keeper.mjs     (DRY=1 only says what it would do)
import fs from "fs"; import path from "path"; import { fileURLToPath } from "url"; import { createPublicClient, createWalletClient, http, encodeAbiParameters, encodeFunctionData, formatEther, getAddress, keccak256, parseAbi } from "viem"; import { privateKeyToAccount } from "viem/accounts"; import * as C from "../web/src/chain/core.ts"; import { sourceOf } from "../web/src/chain/feed.ts";
const here = path.dirname(fileURLToPath(import.meta.url)), RPC = process.env.RPC ?? "https://rpc.montramarkets.xyz", cfg = JSON.parse(fs.readFileSync(process.env.CONFIG ?? path.join(here, "../web/public/posy.json"))), API = process.env.API ?? "http://127.0.0.1:8797", DRY = process.env.DRY === "1";
const key = process.env.KEEPER_KEY ?? (process.env.KEEPER_KEY_FILE ? fs.readFileSync(process.env.KEEPER_KEY_FILE, "utf8").trim() : null); if (!key && !DRY) { console.error("Set KEEPER_KEY_FILE to the keeper wallet's key file. Use a new wallet with a little HYPE for gas, never your own."); process.exit(1); }
const chain = { id: 99901, name: "Elysium", nativeCurrency: { name: "HYPE", symbol: "HYPE", decimals: 18 }, rpcUrls: { default: { http: [RPC] } } }, pub = createPublicClient({ chain, transport: http(RPC, { retryCount: 4, retryDelay: 800, timeout: 30000, batch: { wait: 10, batchSize: 50 } }) }), acct = key ? privateKeyToAccount(key) : null, w = acct && createWalletClient({ chain, account: acct, transport: http(RPC, { retryCount: 0, timeout: 30000 }) });
const WORTH = +(process.env.WORTH ?? 12);      // move money only when it is this many times the gas it takes
const FLOOR = +(process.env.FLOOR ?? 0.02);    // stop when the wallet holds less HYPE than this
const log = (...a) => console.log(new Date().toISOString().slice(0, 19), ...a), lc = C.lc, E = (v) => Number(v) / 1e18;
const rd = (address, abi, functionName, args = []) => pub.readContract({ address, abi, functionName, args });
const EXT = parseAbi(["function extsload(bytes32) view returns (bytes32)"]);
const last = new Map(), due = (k, s) => Date.now() - (last.get(k) ?? 0) > s * 1000;
async function act(what, to, abi, functionName, args, worth) {
  const data = encodeFunctionData({ abi, functionName, args }); let gas; try { gas = await pub.estimateGas({ account: acct ?? cfg.platform, to, data }); } catch { return false; }
  const price = await pub.getGasPrice(), cost = E(gas * price); if (worth != null && worth < cost * WORTH) return false;
  log(what, "moves", worth?.toFixed(6) ?? "-", "HYPE, gas", cost.toFixed(6)); if (DRY) return true;
  const r = await pub.waitForTransactionReceipt({ hash: await w.sendTransaction({ to, data, gas: (gas * 13n) / 10n }) }); if (r.status !== "success") log("  reverted"); return r.status === "success";
}
export async function round() {
  if (acct && E(await pub.getBalance({ address: acct.address })) < FLOOR) { if (due("low", 3600)) { last.set("low", Date.now()); log("gas wallet is nearly empty:", acct.address); } return 0; }
  const { launches } = await (await fetch(API + "/api/launches")).json(); let n = 0;
  for (const l of launches) {
    try {
      const d = await (await fetch(`${API}/api/t/${l.coin?.address ?? l.basket.address}`)).json(), rate = d.quote?.hype ?? 1, dec = d.quote?.decimals ?? 18, u = (v) => (Number(v) / 10 ** dec) * rate;
      if (d.splitter) {
        // the pool's fees into the splitter; from there holders' part into their stream, burn part into the burner
        const pend = u(await rd(C.HOOK, C.HOOK_ABI, "pendingCreator", [d.pool])); if (await act(`${l.coin.symbol} divide`, d.splitter, C.SPLITTER_ABI, "distribute", [], pend)) n++;
        const holders = d.split.some((s) => s.to === lc(C.HOLDERS) || s.to === l.coin.address), burns = d.split.some((s) => s.to === lc(cfg.works));
        if (holders && due("h" + l.id, 600)) { const o = u((await rd(d.splitter, C.SPLITTER_ABI, "owed", [getAddress(l.coin.address)])) + (await rd(d.splitter, C.SPLITTER_ABI, "owed", [C.HOLDERS]))); if (await act(`${l.coin.symbol} to holders`, l.coin.address, C.TOKEN_ABI, "distribute", [], o)) { last.set("h" + l.id, Date.now()); n++; } }
        if (burns) { const o = u((await rd(d.splitter, C.SPLITTER_ABI, "owed", [cfg.works])) + (await rd(cfg.works, C.WORKS_ABI, "jobs", [l.coin.address]).then((j) => j[3] + j[4]))); if (await act(`${l.coin.symbol} burn`, cfg.works, C.WORKS_ABI, "run", [l.coin.address], o)) n++; if (d.floorBps > 0 && (await act(`${l.coin.symbol} floor`, cfg.works, C.WORKS_ABI, "raise", [l.coin.address], o))) n++; }
      }
      if (d.one && cfg.one && due("o" + l.id, 600)) { // one market: the creator's part set aside, the coin's part burned
        const [sh, burned] = await pub.simulateContract({ address: cfg.one, abi: C.ONE_ABI, functionName: "collect", args: [getAddress(l.coin.address)], account: cfg.platform }).then((r) => r.result, () => [0n, 0n]);
        if (d.one.funded) await act(`${l.coin.symbol} pool fees`, cfg.locker, C.LOCKER_ABI, "collect", [d.one.pair], d.pending.hype + d.pending.shares * (d.one.value ?? 0));
        if (await act(`${l.coin.symbol} fees and burn`, cfg.one, C.ONE_ABI, "collect", [getAddress(l.coin.address)], E(sh) * (d.one.value ?? 0) + E(burned) * (l.coin.hype ?? 0))) { last.set("o" + l.id, Date.now()); n++; }
      }
      // the price tag other sites read off the door: brought up to date when it is a few percent out. Trades do it by themselves.
      if (d.one?.door && cfg.door && l.coin.hype > 0 && due("p" + l.id, 600)) {
        const id = keccak256(encodeAbiParameters([{ type: "address" }, { type: "address" }, { type: "uint24" }, { type: "int24" }, { type: "address" }], [C.NATIVE, getAddress(l.coin.address), d.one.fee, 200, getAddress(cfg.door)])), s = BigInt(await rd(C.PM, EXT, "extsload", [keccak256(encodeAbiParameters([{ type: "bytes32" }, { type: "uint256" }], [id, 6n]))])) & ((1n << 160n) - 1n), shown = 1 / (Number(s) / 2 ** 96) ** 2;
        if (Math.abs(shown / d.coin.hype - 1) > 0.03 && (await act(`${l.coin.symbol} price tag, ${((shown / d.coin.hype - 1) * 100).toFixed(1)}% out,`, cfg.door, C.DOOR_ABI, "poke", [getAddress(l.coin.address)]))) { last.set("p" + l.id, Date.now()); n++; }
      }
      if (l.basket) {
        if (await act(`${l.basket.symbol} pool fees`, cfg.locker, C.LOCKER_ABI, "collect", [l.basket.address], d.pending.hype + d.pending.shares * (l.basket.value ?? 0))) n++;
        // other coins that feed this basket: divide what they have earned
        for (const f of d.rules?.feeders ?? []) { const { waiting } = await sourceOf(pub, getAddress(f.address), cfg.feeder, cfg.feeder); if (waiting > 0n && (await act(`${f.symbol} feeds ${l.basket.symbol}`, cfg.feeder, C.FEEDER_ABI, "run", [getAddress(f.address)], E(waiting)))) n++; }
        // what the coins inside have earned, into every share
        if (due("v" + l.id, 1800)) { const mask = await rd(l.basket.address, C.COMPOSITE_ABI, "claimMask"); if (mask) { const as = await rd(l.basket.address, C.COMPOSITE_ABI, "assets"); let worth = 0, m = 0n; for (let i = 0; i < as.length; i++) if (mask & (1n << BigInt(i))) { const e = await rd(as[i], C.TOKEN_ABI, "earned", [l.basket.address]).catch(() => 0n); if (!e) continue; const ra = await rd(as[i], C.TOKEN_ABI, "rewardAsset"), t = C.isNative(ra) ? { hype: 1, decimals: 18 } : await (await fetch(`${API}/api/token/${ra}`)).json(); worth += (Number(e) / 10 ** t.decimals) * (t.hype ?? 0); m |= 1n << BigInt(i); } if (m && (await act(`${l.basket.symbol} harvest`, l.basket.address, C.COMPOSITE_ABI, "harvest", [m], worth))) { last.set("v" + l.id, Date.now()); n++; } } }
      }
    } catch (e) { log(l.coin?.symbol ?? l.basket?.symbol, (e.shortMessage ?? e.message).slice(0, 140)); }
  }
  return n;
}
if (process.env.ONCE) { log("did", await round()); process.exit(0); }
log("keeper", acct ? formatEther(await pub.getBalance({ address: acct.address })) + " HYPE for gas" : "dry run"); for (;;) { await round().catch((e) => log(e.message.slice(0, 140))); await new Promise((r) => setTimeout(r, +(process.env.EVERY ?? 45) * 1000)); }
