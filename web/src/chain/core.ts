// Addresses, interfaces and plain-word errors. Plain, erasable TypeScript: the browser, the server and the fork tests share it.
import { parseAbi, type Address, type Hex } from "viem";

export const CHAIN_ID = 99901;
export const NATIVE = "0x0000000000000000000000000000000000000000" as Address;
export const WHYPE = "0xbA876237B0F021A6c6D852d6c26E107997cC5E81" as Address;
export const PM = "0xE2e105d3F7209A9DA11f83cCf3E7398a753823F1" as Address;
export const FACTORY = "0x38D3ef3A06D18fA3286Fb5dEAfe611be725fcD15" as Address;
export const TERMS = "0xc2085DbDFf6b356ed3ACDe98348cf76b5f7A4cC3" as Address;
export const COMPOSITES = "0x8263E6DA770ee872c48A57E934Fc633f519205ab" as Address;
export const ZAP = "0x8D92c4691A737840C7555Fc00FbbB84df5190490" as Address;
export const UR = "0xA13f7611115752DEB2B13813BDDE16A5073e4b45" as Address;
export const QUOTER = "0x379F556c5a748BD7Cc9baF0F7A344094Ac1814f5" as Address;
export const LAUNCH_ROUTER = "0xc6E9a8E1a99023B67067B8A3605403b8d7B3A157" as Address;
export const PERMIT2 = "0x000000000022D473030F116dDEE9F6B43aC78BA3" as Address;
export const MULTICALL3 = "0xcA11bde05977b3631167028862bE2a173976CA11" as Address;
export const HOLDERS = "0x0000000000000000000000000000000000000001" as Address;
export const MONTRA_API = "https://api.montramarkets.xyz";

export type Hop = { currency0: string; currency1: string; fee: number; tickSpacing: number; hooks: string };
export type PoolKey = { currency0: Address; currency1: Address; fee: number; tickSpacing: number; hooks: Address };
/** Where the three contracts live. `launcher` is null until they are deployed. */
export type Deployed = { launcher: Address | null; locker: Address | null; works: Address | null; book: Address | null; feeder: Address | null; one: Address | null; /** The second way into a one-market coin, which other sites can trade. */ door: Address | null; /** The program every one-market coin is a copy of. */ master?: Address | null; /** Launches with a fee plan the steward keeps. */ start?: Address | null; /** Keeps fee promises and takeovers. */ steward?: Address | null; platform: Address | null; /** Other wallets that open the panel. */ admins?: string[]; platformBps: number; fromBlock: number; builder: string | null; api: string; fork?: boolean };

const KEY = "struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }";
export const LAUNCHER_ABI = parseAbi([
  KEY,
  "struct Socials { string telegram; string twitter; string discord; string website; string extra; }",
  "struct Profile { string logo; string description; Socials socials; }",
  "struct Permit { uint256 deadline; uint8 v; bytes32 r; bytes32 s; }",
  "struct Params { string name; string symbol; string metadataURI; Profile profile; uint256 configId; uint256 supply; bytes32 salt; address[] feeRecipients; uint16[] feeShares; uint256 firstBuyAmount; uint256 firstBuyMinOut; Permit permit; }",
  "struct Choice { address quote; uint8 epoch; uint8 shape; uint8 tier; uint8 window; int24 openTick; uint24 slackTicks; bytes32 ext; }",
  "struct Coin { Params params; Choice choice; PoolKey[] quotePath; uint256 firstBuyHype; uint16 toBasketBps; uint16[4] split; }",
  "struct Leg { address token; PoolKey[] path; uint256 hype; uint256 minOut; bool claim; PoolKey[][] routes; }",
  "struct Basket { string name; string symbol; Leg[] legs; uint256 shares; uint256 minShares; uint256 poolHype; Rule rule; uint8 skip; }", "struct Rule { bool on; uint256 fee; uint16 toHolders; uint256 cap; uint64 opensAt; }",
  "function launch(Coin c, Basket b) payable returns (address coin, address basket)", "function locker() view returns (address)", "function works() view returns (address)", "function book() view returns (address)", "function platform() view returns (address)", "function platformBps() view returns (uint16)",
  "event Launched(address indexed creator, address indexed coin, address indexed basket, bytes32 poolId, uint256 shares, uint256 poolHype, address rules)",
  "error BadSplit()", "error BadLeg(uint256 i)", "error NoPath(address token)", "error TooLittle(address token, uint256 got, uint256 min)", "error NeedMoreHype(uint256 sent, uint256 need)", "error TooFewShares(uint256 made, uint256 min)", "error Empty()", "error NoPool(bytes32 id)",
  "error TransferFailed(address token)", "error Locked()", "error Unauthorized()",
  // the locker's, the composite factory's and Montra's own refusals come through the same call
  "error AlreadyOpen()", "error PoolTaken()", "error BadPair()", "error TickLiquidityOverflow(int24 tick)", "error Short(address token)", "error NothingToLock()",
  "error BadAssets()", "error BelowFloor(address asset)", "error RewardNotHeld(address leg, address reward)", "error NoCode(address account)", "error Inexact(address asset)",
  "error OpeningMoved(int24 current)", "error WrongEpoch(uint8 epoch)", "error ShapeMoved()", "error TierNotOffered()", "error WindowNotOffered()", "error SupplyNotOffered()", "error NotListed()", "error QuotePaused()", "error QuoteRetired()", "error BookPaused()", "error ChoiceMismatch()", "error LaunchesPaused()", "error QuoteNotEnabled()", "error FirstBuySlippage()", "error InvalidRecipients()", "error IncorrectValue()", "error FailedDeployment()", "error BadRules()",
]);
/** One coin, one market, against a composite of many tokens. */
export const ONE_ABI = parseAbi([KEY,
  "struct Leg { address token; PoolKey[] path; uint256 hype; uint256 minOut; bool claim; PoolKey[][] routes; }", "struct Rule { bool on; uint256 fee; uint16 toHolders; uint256 cap; uint64 opensAt; }", "struct Basket { string name; string symbol; Leg[] legs; uint256 shares; uint256 minShares; uint256 poolHype; Rule rule; uint8 skip; }",
  "struct Launch { string name; string symbol; string uri; uint256 supply; bytes32 salt; uint24 fee; uint256 opening; uint256 minCoins; address pair; uint256 shares; PoolKey[][] routes; }",
  "function launch(Launch l, Basket basket) payable returns (address coin, address pair, uint256 out)", "function trade(address coin, uint256 coins, uint256 min, address to, uint256 deadline) payable returns (uint256 out)", "function master() view returns (address)", "function buy(address coin, uint256 shares, PoolKey[][] routes, uint256 minCoins, address to, uint256 deadline) payable returns (uint256 out)", "function sell(address coin, uint256 coins, PoolKey[][] routes, uint256 skip, uint256 minHype, address to, uint256 deadline) returns (uint256 out)",
  "function collect(address coin) returns (uint256 shares, uint256 burned)", "function sellForShares(address coin, uint256 coins, uint256 minShares, address to, uint256 deadline) returns (uint256 out)", "function claimHype(address coin, PoolKey[][] routes, uint256 skip, uint256 minHype, address to, uint256 deadline) returns (uint256 out)", "function owed(address who, address currency) view returns (uint256)", "function markets(address coin) view returns (address pair, address owner, uint24 fee, int24 lower, uint128 liquidity)",
  "event Launched(address indexed coin, address indexed pair, address indexed creator, bytes32 poolId, uint24 fee, uint256 supply, uint256 opening, uint256 firstShares, uint256 firstCoins)", "event Collected(address indexed coin, uint256 shares, uint256 burned)",
  "error BadLaunch()", "error BadRoute()", "error Unfilled()", "function door() view returns (address)", "error CoinPoolTaken()", "error PoolTaken()", "error NoMarket()", "error TooLittle(uint256 got, uint256 min)", "error Partial()", "error Expired()",
]);
/** Fee promises and takeovers (contracts/src/Steward.sol), and the launch that uses them (Start.sol). */
const PLAN = "struct Payee { address to; uint16 bps; }", PLAN2 = "struct Plan { uint16 burn; uint16 hold; Payee[] payees; }";
export const STEWARD_ABI = parseAbi([KEY, PLAN, PLAN2, "struct Next { uint16 burn; uint16 hold; uint40 at; Payee[] payees; }",
  "function judge() view returns (address)", "function nextJudge() view returns (address)", "function live(address coin) view returns (bool)", "function purseOf(address coin) view returns (address)", "function join(address coin, address lead, Plan p) returns (address)", "function payeesOf(address coin) view returns (Payee[])", "function nextOf(address coin) view returns (Next)",
  "function coins(address coin) view returns (address lead, uint16 burn, uint16 hold, uint40 seen, address pair, uint32 epoch, address nextLead, uint256 burnPot, uint256 burned, uint256 spent, uint192 eye, uint40 eyeAt)", "function stakes(address coin) view returns (uint256 total, uint256 waiting, uint256 acc, uint40 at, uint256 paid)", "function stakeOf(address coin, address who) view returns (uint256 coins, uint256 acc, uint256 backs)",
  "function change(address coin, Plan p)", "function enact(address coin)", "function drop(address coin)", "function here(address coin)", "function handOver(address coin, address to)", "function accept(address coin)", "function settle(address coin)", "function claim(address[] list, address to)", "function claimHype(address coin, PoolKey[][] routes, uint256 skip, uint256 minHype, address to, uint256 deadline) returns (uint256 out)",
  "function stake(address coin, uint256 v)", "function stakeWithPermit(address coin, uint256 v, uint256 deadline, uint8 yv, bytes32 r, bytes32 s)", "function unstake(address coin, uint256 v)", "function buyback(address coin) returns (uint256 used, uint256 out)", "function ask(address coin, address lead, string words) returns (uint256 id)", "function withdraw(uint256 id)", "function judged(uint256 id, bool yes, string words)", "function back(address coin, uint256 id)", "function needed(address coin) view returns (uint256)", "function circulating(address coin) view returns (uint256)", "function readyAt(uint256 id) view returns (uint256 bySilence, uint256 byBacking)", "function takeOver(uint256 id)", "function count() view returns (uint256)",
  "function requests(uint256 id) view returns (address coin, address by, address lead, uint32 epoch, uint40 at, uint40 okAt, uint40 fullAt, bool closed, uint256 backing, uint256 need)",
  "event Joined(address indexed coin, address indexed lead, address purse, uint16 burn, uint16 hold)", "event PlanSet(address indexed coin, uint16 burn, uint16 hold, Payee[] payees)", "event PlanAnnounced(address indexed coin, uint16 burn, uint16 hold, Payee[] payees, uint256 at)", "event PlanDropped(address indexed coin)", "event LeadMoved(address indexed coin, address indexed from, address indexed to, uint256 request)", "event Here(address indexed coin, address indexed lead)", "event Settled(address indexed coin, uint256 creator, uint256 burn, uint256 hold)", "event Burned(address indexed coin, uint256 spent, uint256 burned)", "event Staked(address indexed coin, address indexed who, uint256 coins)", "event Unstaked(address indexed coin, address indexed who, uint256 coins)", "event Claimed(address indexed who, address indexed pair, address to, uint256 shares, uint256 hype)", "event Asked(uint256 indexed id, address indexed coin, address indexed by, address lead, string words)", "event Judged(uint256 indexed id, bool yes, string words)", "event Backed(uint256 indexed id, address indexed who, uint256 backing)",
  "error BadPlan()", "error LessForCommunity()", "error NotLead()", "error NotHere()", "error TooSoon(uint256 readyAt)", "error NotReady()", "error Closed()", "error Nothing()", "error TooLittle(uint256 got, uint256 min)", "error Expired()", "error Unauthorized()",
]);
/** Parts of the creator's side, in hundredths of a percent; what neither names is the creator's own, shared by the payees. */
export type FeePlan = { burn: number; hold: number; payees: { to: string; bps: number }[] };
export const planArgs = (p: FeePlan) => ({ burn: p.burn, hold: p.hold, payees: p.payees.map((x) => ({ to: x.to as Address, bps: x.bps })) });
export const START_ABI = parseAbi([KEY, PLAN, PLAN2, "struct Leg { address token; PoolKey[] path; uint256 hype; uint256 minOut; bool claim; PoolKey[][] routes; }", "struct Rule { bool on; uint256 fee; uint16 toHolders; uint256 cap; uint64 opensAt; }", "struct Basket { string name; string symbol; Leg[] legs; uint256 shares; uint256 minShares; uint256 poolHype; Rule rule; uint8 skip; }", "struct Launch { string name; string symbol; string uri; uint256 supply; bytes32 salt; uint24 fee; uint256 opening; uint256 minCoins; address pair; uint256 shares; PoolKey[][] routes; }",
  "function launch(Launch l, Basket basket, Plan plan) payable returns (address coin, address pair, uint256 out)", "function steward() view returns (address)", "event Started(address indexed coin, address indexed creator)", "error NotYours()"]);
/** What the steward's rules are, in seconds and hundredths of a percent. */
export const RULES_OF = { notice: 3 * 86400, silence: 7 * 86400, stale: 30 * 86400, backing: 2000, drip: 3 * 86400 };
/** The other side's owner's right to hand a coin's fees on: used once, to give them to the steward. */
export const OWNER_ABI = parseAbi(["function moveOwner(address coin, address to)"]);
/** The pool other sites and routers trade: it keeps no price or stock of its own, and carries every trade out in the coin's one market. */
export const doorPool = (coin: string, door: string, fee: number): Hop => ({ currency0: NATIVE, currency1: coin, fee, tickSpacing: 1, hooks: door });
export const DOOR_ABI = parseAbi([KEY, "function wayOf(address coin) view returns (address pair, uint24 fee, uint256 kept, PoolKey[][] routes)", "function poke(address coin)", "function level(address coin, uint256 shares) payable returns (uint160)", "error NotEmpty()", "error NotHere()"]);
/** Posy's part of a buy of a one-market coin, in millionths of the trade: 0.4%, as Montra takes, out of the coin's own fee. */
export const ONE_CUT = 4000;
/** Uniswap's own contract for liquidity that its owner can take out again. */
export const POSM = "0x1d1C51b9d07fD27d36412A2b66CC23D19Eb3E518" as Address;
/** The coin's one pool. */
export const onePool = (a: string, b: string, fee: number): Hop => { const z = lc(a) < lc(b); return { currency0: z ? a : b, currency1: z ? b : a, fee, tickSpacing: 200, hooks: NATIVE }; };
export const COIN_ABI = parseAbi(["function metadataURI() view returns (string)", "function name() view returns (string)", "function symbol() view returns (string)"]);
export const LOCKER_ABI = parseAbi([
  "function locks(address basket) view returns (address creator, int24 lower, int24 upper, uint128 near, uint128 wide)",
  "function owed(address who, address currency) view returns (uint256)",
  "function collect(address basket) returns (uint256 hype, uint256 shares)",
  "function claim(address currency, address to) returns (uint256)",
  "function claimMany(address[] baskets, address to)",
  "event Opened(address indexed basket, address indexed creator, uint128 near, uint128 wide, uint160 sqrtPriceX96, uint256 hype, uint256 shares)",
  "event Collected(address indexed basket, uint256 hype, uint256 shares)",
  "event Claimed(address indexed who, address indexed currency, address to, uint256 amount)",
  "event CreatorMoved(address indexed basket, address indexed from, address indexed to)",
]);
export const WORKS_ABI = parseAbi([
  "function run(address coin) returns (uint256 used, uint256 out)", "function raise(address coin) returns (uint256 used, uint256 out)",
  "function worth(address coin, uint256 coins) view returns (uint256)", "function cashIn(address coin, uint256 coins, uint256 minShares, address to) returns (uint256 shares)",
  "function jobs(address coin) view returns (address splitter, address basket, uint16 floorBps, uint256 burnPot, uint256 floorPot, uint256 shares, uint256 burned, uint256 spentOnBurn, uint256 spentOnFloor)",
  "function eyes(bytes32 poolId) view returns (uint192 seen, uint64 at)",
  "event Burned(address indexed coin, uint256 spent, uint256 burned)", "event Raised(address indexed coin, address indexed basket, uint256 spent, uint256 shares)", "event CashedIn(address indexed coin, address indexed who, uint256 coins, uint256 shares)",
  "error TooSoon(uint256 readyAt)", "error NotOurs()", "error MovedTooFar()", "error LessThanAsked(uint256 got, uint256 min)",
]);
export const FEEDER_ABI = parseAbi([
  "function point(address coin, address rules, uint16 share)", "function run(address coin) returns (uint256 toBasket, uint256 toOwner)", "function takeBack(address coin, address to)", "function claim(address to) returns (uint256)", "function owed(address who) view returns (uint256)", "function fed(address coin) view returns (uint256)", "function lines(bytes32 slot) view returns (address owner, address rules, uint16 share)",
  "event Pointed(address indexed coin, address indexed rules, address indexed owner, uint16 share)", "event Ran(address indexed coin, address indexed rules, uint256 toBasket, uint256 toOwner)", "event TakenBack(address indexed coin, address to)", "event Claimed(address indexed who, address to, uint256 amount)",
  "error OnlyHypePairs()", "error NotGhost()", "error NotYours()", "error NotHandedOver()",
]);
export const BOOK_ABI = parseAbi(["function isGhost(address leg) view returns (bool)"]);
/** The rules leg: worth nothing, it charges and limits the making of new shares. */
export const RULES_ABI = parseAbi([
  "function maker() view returns (address)", "function fee() view returns (uint256)", "function toHolders() view returns (uint16)", "function cap() view returns (uint256)", "function opensAt() view returns (uint64)", "function left() view returns (uint256)", "function cost(uint256 shares) view returns (uint256)",
  "function streaming() view returns (uint256)", "function fedTotal() view returns (uint256)", "function feed() payable",
  "event Entered(uint256 shares, uint256 paid, uint256 toMaker, uint256 toShares)", "event Fed(address indexed by, uint256 amount)",
  "error NotOpenYet(uint256 opensAt)", "error SoldOut(uint256 left)", "error WrongPayment(uint256 sent, uint256 need)", "error Unpaid()", "error OneWay()", "error NoSuchUnits()",
]);
export const SPLITTER_ABI = parseAbi([
  "function distribute() returns (uint256)", "function collect(address to, uint256 amount) returns (uint256)", "function owed(address) view returns (uint256)", "function rotate(address to)",
  "function recipients() view returns (address[])", "function shares() view returns (uint16[])", "function quote() view returns (address)",
  "event Distributed(uint256 amount)", "event Collected(address indexed recipient, address indexed to, uint256 amount)",
]);
export const HOOK_ABI = parseAbi([
  "function recipientOf(bytes32 poolId) view returns (address)", "function pendingCreator(bytes32 poolId) view returns (uint256)", "function claim(bytes32 poolId, address to) returns (uint256)", "function updateRecipient(bytes32 poolId, address newRecipient)", "function currentBuyFeeRate(bytes32 poolId) view returns (uint256)",
  "event FeeAccrued(bytes32 indexed poolId, bool zeroForOne, int256 amountSpecified, uint256 fee, uint256 protocolPart)",
]);
export const TOKEN_ABI = parseAbi([
  "function name() view returns (string)", "function symbol() view returns (string)", "function decimals() view returns (uint8)", "function totalSupply() view returns (uint256)",
  "function balanceOf(address) view returns (uint256)", "function allowance(address owner, address spender) view returns (uint256)", "function approve(address spender, uint256 amount) returns (bool)", "function transfer(address to, uint256 amount) returns (bool)",
  "function poolId() view returns (bytes32)", "function hook() view returns (address)", "function rewardAsset() view returns (address)", "function distribute() returns (uint256)", "function earned(address) view returns (uint256)", "function claimRewards() returns (uint256)", "function taxRatePips() view returns (uint256)",
  "struct Socials { string telegram; string twitter; string discord; string website; string extra; }",
  "function getTokenInfo() view returns (address creator_, string logo_, string description_, Socials socials_)", "function metaURI() view returns (string)",
  "event Transfer(address indexed from, address indexed to, uint256 value)",
]);
export const COMPOSITE_ABI = parseAbi([
  "function assets() view returns (address[])", "function claimMask() view returns (uint256)", "function harvest(uint256 mask)", "function previewMint(uint256 shares) view returns (uint256[])", "function previewRedeem(uint256 shares) view returns (uint256[])",
  "function redeem(uint256 shares, address to, uint256 skipMask, uint256[] minOut) returns (uint256[])",
]);
export const ZAP_ABI = parseAbi([
  KEY,
  "struct Buy { address composite; uint256 shares; PoolKey[][] routes; uint256[] maxSpend; address to; uint256 deadline; }",
  "struct Sell { address composite; uint256 shares; uint256 skipMask; uint256[] minAssets; PoolKey[][] routes; uint256[] minOut; address to; uint256 deadline; }",
  "function zapIn(Buy b) payable returns (uint256[] spent)", "function zapOut(Sell s) returns (uint256[] amounts, uint256[] out)",
  "error Expired(uint256 deadline)", "error BadRoute(uint256 index)", "error PartialFill(uint256 index)", "error Slipped(uint256 index, uint256 amount, uint256 bound)", "error Short(uint256 sent, uint256 needed)",
]);
export const TERMS_ABI = parseAbi(["function EPOCH() view returns (uint8)", "function predictToken(address sender, bytes32 salt, uint8 shapeId) view returns (address)"]);
export const FACTORY_ABI = parseAbi([
  "function launchFee() view returns (uint256)",
  "event TokenLaunched(address indexed token, address indexed creator, bytes32 indexed poolId, uint256 configId, address quote, bool quoteIsCurrency0, uint256 supply, int24 startTick, address feeRecipient, bool feeLocked, uint256 firstBuyIn, uint256 firstBuyOut)",
]);
export const PM_ABI = parseAbi([
  "event Swap(bytes32 indexed id, address indexed sender, int128 amount0, int128 amount1, uint160 sqrtPriceX96, uint128 liquidity, int24 tick, uint24 fee)",
  "function extsload(bytes32 slot) view returns (bytes32)", "function extsload(bytes32[] slots) view returns (bytes32[])",
]);
export const QUOTER_ABI = parseAbi([
  "struct PathKey { address intermediateCurrency; uint24 fee; int24 tickSpacing; address hooks; bytes hookData; }",
  "struct QuoteExactParams { address exactCurrency; PathKey[] path; uint128 exactAmount; }",
  "function quoteExactInput(QuoteExactParams params) returns (uint256 amountOut, uint256 gasEstimate)",
]);

export const lc = (a: string) => a.toLowerCase();
export const isNative = (a: string) => /^0x0{40}$/.test(a);
export const keyOf = (h: Hop): PoolKey => ({ currency0: h.currency0 as Address, currency1: h.currency1 as Address, fee: h.fee, tickSpacing: h.tickSpacing, hooks: h.hooks as Address });
/** A Posy basket's own pool: plain Uniswap v4, 1%, no hook. */
export const basketPool = (basket: string): Hop => ({ currency0: NATIVE, currency1: basket, fee: 10000, tickSpacing: 200, hooks: NATIVE });
export const HOOK = "0x6b1216A40B65c83e9c9e18a562C446697B8cf8EC" as Address;
/** A Montra coin's own pool. */
export const coinPool = (coin: string, quote: string, hook: string = HOOK): Hop => (BigInt(quote) < BigInt(coin) ? { currency0: quote, currency1: coin, fee: 0x800000, tickSpacing: 200, hooks: hook } : { currency0: coin, currency1: quote, fee: 0x800000, tickSpacing: 200, hooks: hook });
/** How Montra's zap buys permission from a rules leg: wrap HYPE, then the leg itself, which answers like an outside pool. */
export const rulesRoute = (leg: string): Hop[] => { const [a, b] = BigInt(WHYPE) < BigInt(leg) ? [WHYPE, leg] : [leg, WHYPE]; return [{ currency0: NATIVE, currency1: WHYPE, fee: 0, tickSpacing: 0, hooks: NATIVE }, { currency0: a, currency1: b, fee: 0, tickSpacing: 0, hooks: leg }]; };
/** Our pools only go through v4: plain pools and Montra's launch pools. */
export const usable = (hops: Hop[] | null | undefined): hops is Hop[] => !!hops?.length && hops.every((h) => h.tickSpacing !== 0) && isNative(hops[0].currency0);

/** An ERC-8021 tail that credits a launch to the builder programme. The contracts never read it. */
export function builderSuffix(code: string | null): Hex {
  if (!code || !/^[a-z0-9][a-z0-9-]{2,31}$/.test(code)) return "0x";
  const h = [...code].map((c) => c.charCodeAt(0).toString(16).padStart(2, "0")).join("");
  return ("0x" + h + code.length.toString(16).padStart(2, "0") + "00" + "80218021802180218021802180218021") as Hex;
}

type Err = { name?: string; shortMessage?: string; message?: string; code?: number; data?: { errorName?: string; args?: readonly unknown[] }; cause?: unknown; walk?: (f: (e: unknown) => boolean) => unknown };
const units = (v: unknown, d = 4) => (Number(v as bigint) / 1e18).toLocaleString("en-US", { maximumFractionDigits: d });
/** What went wrong, in words a person can act on. `sym` turns an address into a token's symbol. */
export function plain(e: unknown, sym: (a: string) => string = (a) => a.slice(0, 6) + "…" + a.slice(-4)): string {
  let x = e as Err | undefined, name: string | undefined, args: readonly unknown[] = [], text = "", code: number | undefined;
  for (let i = 0; x && i < 9; i++) { if (x.data?.errorName) { name = x.data.errorName; args = x.data.args ?? []; } if (typeof x.code === "number") code ??= x.code; text += " " + (x.shortMessage ?? x.message ?? ""); x = x.cause as Err | undefined; }
  switch (name) {
    case "NeedMoreHype": return `This needs ${units(args[1])} HYPE and ${units(args[0])} was sent.`;
    case "BadLaunch": return "One of the numbers does not fit: the supply, the fee, or what it is paired with. Change it and try again.";
    case "NoMarket": return "This coin has no market here.";
    case "Partial": return "That is more than the market can take at once. Try less.";
    case "TooLittle": if (typeof args[0] === "bigint") return "A price moved past your limit, so nothing changed. Try again for a fresh quote.";
      return `${sym(args[0] as string)} moved in price, or its pool cannot fill that much. Nothing was spent. Try again, or give it a smaller share.`;
    case "BelowFloor": return `One share would hold too little ${sym(args[0] as string)}. Put more HYPE in the basket, or give that token more weight.`;
    case "RewardNotHeld": return `${sym(args[0] as string)} pays its holders in a token this basket does not hold. Add ${sym(args[1] as string)}.`;
    case "Inexact": return `${sym(args[0] as string)} takes a fee when it moves, so a basket cannot hold it.`;
    case "NoPool": return "One of the prices inside that basket cannot be read, so it cannot be used here. Nothing was spent.";
    case "NoPath": case "NoCode": return `There is no pool that reaches ${sym(args[0] as string)} from HYPE.`;
    case "BadLeg": return "One token's pool path does not lead to it. Remove it and add it again.";
    case "BadAssets": return "A basket holds 1 to 16 different tokens. One is in twice, or there are too many.";
    case "BadSplit": return "The fee shares must add up to 100%.";
    case "OpeningMoved": case "ChoiceMismatch": case "WrongEpoch": case "ShapeMoved": return "Montra moved the opening price for this pair a moment ago. Try again with the new one.";
    case "TierNotOffered": case "WindowNotOffered": case "SupplyNotOffered": return "Montra does not offer that fee, window or supply for this pair.";
    case "NotListed": case "QuotePaused": case "QuoteRetired": case "QuoteNotEnabled": return "Montra is not taking launches with this pair right now. Choose HYPE or another pair.";
    case "BookPaused": case "LaunchesPaused": return "Montra has paused launches for now. Nothing was sent.";
    case "BadRules": return "The basket's rules do not fit: the limit must be at least the shares you make now, and the opening time within a year.";
    case "NotOpenYet": return `New shares can be made from ${new Date(Number(args[0]) * 1000).toLocaleString()}. Until then the basket trades in its pool.`;
    case "SoldOut": return `Only ${units(args[0], 2)} more shares can be made. Buy from the pool, or make fewer.`;
    case "OnlyHypePairs": return "Only coins paired with HYPE can feed a basket.";
    case "NotYours": return "This wallet is not paid that coin's fees, so it cannot point them anywhere.";
    case "NotHandedOver": return "The fees have not been handed over yet. Finish the second signature.";
    case "LessThanAsked": return "The floor pays less than a moment ago. Try again.";
    case "FirstBuySlippage": return "The first buy would get fewer coins than the limit you set. Try again.";
    case "PoolTaken": case "CoinPoolTaken": case "AlreadyOpen": case "TooFewShares": return "Someone tampered with the address this basket would get. Try again in a minute.";
    case "NothingToLock": return "The amount for the basket pool is too small to open it. Add a little more HYPE there.";
    case "TransferFailed": return `${sym(args[0] as string)} refused to move. It may be paused.`;
    case "InvalidRecipients": return "Montra refused the fee split.";
    case "Slipped": case "PartialFill": return "A price moved past your limit, so nothing changed. Try again for a fresh quote.";
    case "Short": return "A price moved and the HYPE sent no longer covers it. Try again.";
    case "LandedLate": return "Someone traded first and the price moved past your limit while this was landing. Only gas was spent. Try again, or allow more slippage.";
    case "Expired": return "The quote ran out of time. Try again.";
    case "LessForCommunity": return "The part promised to the community can only grow. That is a rule of the contract, for everybody.";
    case "NotLead": return "Only the coin's lead can do this.";
    case "NotReady": return "It cannot be carried out yet. The page says what is still missing.";
    case "Closed": return "This request is closed.";
    case "BadPlan": return "The parts of the plan must add up, with one to five wallets.";
    case "Nothing": return "There is nothing here to do that with.";
    case "TooSoon": if (typeof args[0] === "bigint" && Number(args[0]) * 1000 > Date.now() + 60000) return `Not before ${new Date(Number(args[0]) * 1000).toLocaleString()}.`; return "This burn ran less than a minute ago, or the coin is still in its opening window.";
  }
  if (code === 4001 || /user rejected|user denied|rejected the request|cancell?ed/i.test(text)) return "You cancelled it in your wallet. Nothing was sent.";
  if (code === -32002) return "Your wallet already has a request open. Finish that one first.";
  if (/insufficient funds|exceeds the balance|OutOfFund/i.test(text)) return "Not enough HYPE in this wallet for that plus gas.";
  if (/TooLittleReceived|0x8b063d73|0x2c19b8b8/i.test(text)) return "The price moved past your limit, so nothing changed. Try again for a fresh quote.";
  if (/429|rate limit|too many requests/i.test(text)) return "The network is busy. Wait a few seconds and try again.";
  if (/fetch|timeout|timed out|network|disconnected/i.test(text)) return "Could not reach the network. Check your connection and try again.";
  if (/revert/i.test(text)) return "The chain refused this. Nothing was spent. Change an amount or a token and try again.";
  return "Something went wrong in the wallet or the network. Nothing was changed. Try again.";
}
