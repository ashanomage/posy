// Elysium takes at most 32768 bytes in one transaction, and two of the contracts are bigger than that. So each goes up in two: the
// first piece is stored on the chain as it is, then the second transaction carries the rest, puts the two together and makes the
// contract. What comes out is byte for byte the frozen contract; the joining contract that made it can do nothing afterwards.
import { concat, getContractAddress, numberToHex, size, slice, type Address, type Hex } from "viem";
export const LIMIT = 32768, PIECE = 24575; // a stored piece is code: at most 24576 bytes, the first of them a stop
const n2 = (n: number) => numberToHex(n, { size: 2 });
/** The first piece of `code`, as it stands on the chain. */
export const piece = (code: Hex): Hex => concat(["0x00", slice(code, 0, PIECE)]);
/** The transaction that stores it: copies everything after itself into the new contract's code. */
export const store = (code: Hex): Hex => { const p = piece(code); return concat(["0x61", n2(size(p)), "0x80600a5f395ff3", p]); };
/** The transaction that makes the contract out of the stored piece at `at` and the rest of `code`, which it carries. */
export function join(code: Hex, at: Address): Hex {
  const rest = slice(code, PIECE), HEAD = 69, head = concat([
    "0x61", n2(PIECE), "0x60016000", "0x73", at, "0x3c", // extcodecopy(at, 0, 1, PIECE)
    "0x61", n2(size(rest)), "0x60", numberToHex(HEAD, { size: 1 }), "0x61", n2(PIECE), "0x39", // codecopy(PIECE, HEAD, rest)
    "0x61", n2(size(code)), "0x60006000", "0xf0", // create(0, 0, all)
    "0x80", "0x60", "0x3c", "0x57", // made: go on
    "0x3d600060003e3d6000fd", // not made: fail, saying why
    "0x5b", "0x600052", "0x60206000f3", // its own code is only the address of what it made
  ]);
  if (size(head) !== HEAD) throw new Error(`head is ${size(head)}`);
  return concat([head, rest]);
}
/** Where the contract lands that a joining transaction from `from` with this nonce makes. */
export const joiner = (from: Address, nonce: number) => getContractAddress({ from, nonce: BigInt(nonce) });
export const child = (joining: Address) => getContractAddress({ from: joining, nonce: 1n });
