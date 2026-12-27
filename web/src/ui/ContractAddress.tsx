import { useRef, type ReactNode } from "react";
import { Copy } from "./icons";
import { toast } from "./kit";


export function ContractAddress({ address, symbol, children }: { children: ReactNode; address: string; symbol: string }) {

  const field = useRef<HTMLInputElement>(null);
  function select() {
    field.current?.focus({ preventScroll: true });
    field.current?.select();
    field.current?.setSelectionRange(0, address.length);
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(address);
    } catch {
      select();
      try {
        if (!document.execCommand("copy")) throw new Error();
        field.current?.blur();
      } catch {

        requestAnimationFrame(select);
        toast("Select and copy the contract address below");
        return;
      }
    }
    toast(symbol + " contract address copied");
  }
  return <div className="min-w-0 w-full max-w-[27rem]" style={{ containerType: "inline-size" }}>
    <div className="flex items-center justify-between gap-2">
      {children}
      <button type="button" aria-label={'Copy CA for ' + symbol} onClick={copy}
        className="flex min-h-11 shrink-0 items-center gap-1.5 rounded-lg px-2 text-sm font-medium hover:bg-(--well)">
        <Copy size={16} />Copy CA
      </button>
    </div>
    <input ref={field} aria-label={symbol + ' full contract address'} value={address} readOnly
      onClick={select} spellCheck={false} dir="ltr"
      style={{ fontFamily: 'Consolas, ui-monospace, monospace', fontSize: 'min(15px, 3.78cqw)', letterSpacing: 0, padding: 0 }}
      className="block min-h-8 w-full min-w-0 select-all border-0 bg-transparent" />
  </div>;
}
