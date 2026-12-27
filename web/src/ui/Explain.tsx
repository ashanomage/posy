import { Tooltip } from "@/components/motion/tooltip"; import { Question } from "./icons";
/** What the words on this site mean, in one place. */
export const MEANS = {
  basket: "One token that holds your coin and the tokens you pick. Anyone can buy it, sell it, or hand it back for what is inside.",
  share: "One unit of the basket. Every share holds the same fixed amounts.",
  within: "Your trade also buys or sells every token on the other side, and each has a fee in its own pool. That goes to their creators and to Montra, not to us. This is what it comes to together.",
  sidepool: "The tokens you pick become one basket token. A small pool of it against HYPE gives it a price that any site can read. Without one, other sites may show your coin without a dollar value. The pool itself is free. If you add HYPE, half buys basket shares and half goes in as HYPE.",
  pool: "HYPE and basket shares put in a market together, so people can trade the basket. They stay there for good. Its trades pay a 1% fee, and nine tenths of that is yours.",
  other: "How much everything the coin is paired with has moved since launch, taken together. The coin's price moves with it, trades or not.",
  keep: "Coins bought for your own wallet in the same transaction, on top of what the basket buys.",
  floor: "Part of the fees buys basket shares and keeps them behind the coin. Anyone can burn coins to take their part. It is not a promised price.",
  rules: "A fee for making new shares, a limit on how many, or a date they open. Trades in the market never pay them, and they cannot change later.",
  slippage: "If the price moves by more than this before your trade lands, nothing is traded. Only gas is spent.",
  impact: "What you lose to fees and to your own order moving the price. Bigger orders in small pools cost more.",
  holders: "The part of each trade's fee that goes to everyone who holds the coin.",
  burned: "Coins bought back with fees and destroyed. They can never be sold again.",
  locked: "HYPE in the basket's market that nobody can take out, the creator included.",
  stake: "Put coins aside to earn the part of the fees that was promised to holders. They stay yours, and you can take them out at any moment.",
  promise: "The part of the creator's fees that goes to the community. It can be raised, never lowered, by anyone.",
  takeover: "When a creator leaves, the community can ask to lead the coin and earn its fees. It needs a yes from Posy, and either a silent creator or enough coins behind it.",
  backing: "Coins that holders staked and put behind this request. A fifth of all coins in circulation is needed.",
  inside: "What the tokens in one share would sell for right now.",
} as const;
/** A small question mark that says what a word means: on hover, on focus, or with a tap. */
export const Explain = ({ k }: { k: keyof typeof MEANS }) => <Tooltip content={MEANS[k]} side="top" delay={80} className="max-w-[270px] text-[0.8125rem] leading-snug font-normal"><button type="button" className="why" aria-label="What is this?"><Question size={14} /></button></Tooltip>;
