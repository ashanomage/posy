// Uniswap reads what a pool's contract may do from the last 14 bits of its address, so the door has to be put at an address that
// ends right. The one-market contract makes it, with this number in hand.
import { concat, encodeDeployData, getContractAddress, keccak256, parseAbi, toHex, type Address, type Hex } from "viem";
const FLAGS = 0x28cc;
/** `from` is about to deploy the one-market contract with this nonce. */
export function doorSalt(from: Address, nonce: number, door: Hex, pm: Address, wrapped: Address): { salt: Hex; one: Address; door: Address } {
  const one = getContractAddress({ from, nonce: BigInt(nonce) }), code = keccak256(encodeDeployData({ abi: parseAbi(["constructor(address pm, address wrapped)"]), bytecode: door, args: [pm, wrapped] }));
  for (let i = 1; i < 1 << 20; i++) { const salt = toHex(i, { size: 32 }), h = keccak256(concat(["0xff", one, salt, code])); if ((parseInt(h.slice(-4), 16) & 0x3fff) === FLAGS) return { salt, one, door: getContractAddress({ opcode: "CREATE2", from: one, salt, bytecodeHash: code }) }; }
  throw new Error("no salt found");
}
