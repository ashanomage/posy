// Two ways to the chain, so that one being down does not stop Posy: Montra's node, which answers fifty questions at once, and the chain's own
// public one (rpc.elysium.kinetiq.xyz, as the chain registry lists it), which wants them slowly. Used by the site and by the server.
import { createTransport, HttpRequestError, http, RpcRequestError, type Transport } from "viem";
export const MAIN = "https://rpc.montramarkets.xyz", SPARE = "https://rpc.elysium.kinetiq.xyz";
type Ask = { method: string; params: unknown; ok: (v: unknown) => void; no: (e: unknown) => void; tries: number };
type Answer = { id: number; result?: unknown; error?: { code: number; message: string; data?: unknown } };
/** The public node: questions wait their turn, go out in small groups, and come again when it says there were too many. */
function slowly(url: string) {
  const line: Ask[] = []; let busy = 0, calm = 0, timer: ReturnType<typeof setTimeout> | null = null; const pause = (n: number) => new Promise((r) => setTimeout(r, n));
  const later = (ms: number) => { timer ??= setTimeout(() => { timer = null; run(); }, ms); };
  const again = (x: Ask, e: unknown) => { if (++x.tries > 9) x.no(e); else { calm = Math.max(calm, Date.now() + 250 * x.tries); line.push(x); } };
  async function send(job: Ask[]) {
    try {
      const r = await fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(job.map((x, id) => ({ jsonrpc: "2.0", id, method: x.method, params: x.params ?? [] }))), signal: AbortSignal.timeout(15000) });
      const j = (await r.json().catch(() => null)) as Answer[] | null; if (!r.ok || !Array.isArray(j)) throw new HttpRequestError({ url, status: r.status, details: r.statusText || "no answer" });
      const by = new Map(j.map((y) => [y.id, y]));
      job.forEach((x, id) => { const y = by.get(id); if (!y || y.error?.code === -32017 || /rate limit/i.test(y.error?.message ?? "")) again(x, new HttpRequestError({ url, details: "too many questions" })); else if (y.error) x.no(new RpcRequestError({ body: { method: x.method, params: x.params }, error: y.error as never, url })); else x.ok(y.result); });
    } catch (e) { await pause(200); const f = e instanceof HttpRequestError ? e : new HttpRequestError({ url, details: String((e as Error)?.message ?? e) }); job.forEach((x) => { x.tries += 2; again(x, f); }); } finally { busy--; run(); }
  }
  function run() { while (line.length && busy < 3) { const wait = calm - Date.now(); if (wait > 0) return later(wait); busy++; send(line.splice(0, 12)); } }
  return (method: string, params: unknown) => new Promise<unknown>((ok, no) => { line.push({ method, params, ok, no, tries: 0 }); later(6); });
}
/** The line failed, not the question: a refusal by a contract or a wrong request is an answer, and asking elsewhere would not change it. */
const lost = (e: unknown) => { for (let x = e as { name?: string; message?: string; cause?: unknown } | undefined, i = 0; x && i < 6; x = x.cause as typeof x, i++) if (["HttpRequestError", "TimeoutError", "SocketClosedError"].includes(x.name ?? "") || /fetch failed/i.test(x.message ?? "")) return true; return false; };
export const both = (a: string = MAIN, b: string = SPARE): Transport => {
  const spare = slowly(b), make = http(a, { batch: { wait: 8, batchSize: 50 }, retryCount: 1, retryDelay: 250, timeout: 12000 }); let until = 0; // shared by everything that uses this line
  return ((o: Parameters<Transport>[0]) => {
    const main = make(o);
    return createTransport({ key: "both", name: "Montra or the chain itself", type: "both", retryCount: 0, async request({ method, params }: { method: string; params?: unknown }) {
      if (Date.now() >= until) try { return await main.request({ method, params } as never); } catch (e) { if (!lost(e)) throw e; until = Date.now() + 20000; }
      try { return await spare(method, params); } catch (e) { if (!lost(e)) throw e; return main.request({ method, params } as never); }
    } } as never);
  }) as unknown as Transport;
};
