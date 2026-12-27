# The market behind a Posy coin

A **Montra composite** is an ERC-20 token that holds a fixed recipe of underlying assets. A share represents a pro-rata claim on its legs; minting requires the legs, redeeming returns them. Some composites can also have a **rules leg**.

Posy makes a composite the other side of a coin's only market. This page explains the model and the edge cases in plain language.

## Twelve picks in one market

The [launch studio](https://posymarkets.xyz/launch) lets a creator pick up to **12 distinct assets** for **Coin against many**. The [picker](../web/src/ui/Picker.tsx) filters by Stocks, Coins, Baskets and Crypto. Switching categories keeps the previous selections. Decide what belongs in the mix, then set the starting weights to total 100%.

Here is a working example from the [Elysium fork test](../contracts/test/Door.t.sol#L122-L164). The test creates two baskets with different weights, then uses both alongside ten individually selected tokens. The names below describe the test at block `31066855`. The live picker depends on available routes.

| Selections | Assets in the new composite | Number of picks |
| --- | --- | ---: |
| Community coins and memecoins | MONTRA, BLOB, LEASH, CHAMELEON, PURR, UNSEEN | 6 |
| Tokenized stocks and funds | wNVDAx, wSPYx | 2 |
| Crypto and stablecoins | WHYPE, USDC | 2 |
| Montra composites | Two separately created baskets holding wNVDAx, wSPYx and WHYPE in different proportions | 2 |
| **Total** | **One new composite on the other side of the coin** | **12** |

The test checks the balance of every selection inside the outer composite. It then buys the coin with HYPE, checks that Montra minted additional shares and sells the coin back for HYPE. These are local fork transactions, not customer trades.

### When two picks are themselves composites

Suppose a creator selects **60% Basket A** and **40% Basket B**.

| Outer holding | What the inner basket holds | Exposure through the outer share at launch |
| --- | --- | --- |
| Basket A at 60% | 50% wNVDAx and 50% wSPYx | 30% wNVDAx and 30% wSPYx |
| Basket B at 40% | 75% PURR and 25% WHYPE | 30% PURR and 10% WHYPE |

This simplified example assumes each share trades at the value of its contents. It illustrates why a basket can count as one selection while representing several assets. If an asset appears directly and inside a basket, both positions contribute to the exposure.

**What actually trades?** Posy creates an outer composite that holds A and B. In **Basket only**, its shareholders can redeem it for shares of A and B. In **Coin against many**, the new coin trades against the outer share. Neither path opens an A/B exchange pool. The [redemption test](../contracts/test/Nest.t.sol#L33-L36) checks that the holder receives inner shares back.

**What does a HYPE buy purchase?** A mixed route can buy an existing basket share in its own market. That trade does not necessarily buy every token inside the inner basket. A direct mint instead sources the assets required by the recipe. The [launch planner](../web/src/chain/one.ts) distinguishes reusing a single composite from building a new one out of multiple selections.

### Which combinations work?

- **Mixing picks.** Each selected basket needs a usable trading route when combined with other picks for a coin. Categories can mix freely within that constraint.
- **Reusing one basket.** An eligible basket without its own pool can still be the entire quote asset if its contents can be sourced. A rules leg makes a basket ineligible for direct reuse in this path.
- **Sizing shares.** Each initial share needs at least 1,000,000 raw units of each component. For a token with six decimals that is one whole token. The [planner](../web/src/chain/plan.ts#L89-L94) reduces the starting share count when needed. A selection can still require a larger allocation.
- **Counting selections.** The limit of 12 refers to the coin launch form. In the [standalone basket form](../web/src/pages/Launch.tsx#L38), the limit is 13 without rules and 12 with rules. Rewards can require additional underlying assets. The number of distinct assets inside nested baskets can differ from the number of selections.

Reproduce the mixed launch and the basket redemption from the repository root.

```sh
cd contracts
forge build src
FOUNDRY_PROFILE=test forge test --match-contract '^DoorTest$' --match-test '^test_(twelve_picks_with_two_composites|basket_made_only_of_baskets)\(' -vv
```

## One composite, two markets

A Montra composite can exist before it has a HYPE pool. Posy can put those shares to work as soon as there are routes to the underlying assets. A creator can use an eligible composite from another wallet without creating a duplicate basket or first seeding a separate market for it.

The [fork example](../contracts/test/One.t.sol#L70) uses three wallets to create a composite and launch two coins. A fourth wallet trades. The test runs against a local fork of Elysium at block `31066855`. It does not represent live trading volume.

| Step | What to check |
| --- | --- |
| Create a basket | [The fixture](../contracts/test/Nest.t.sol#L17) creates a composite with two stock tokens and wrapped HYPE through Montra’s factory. It never seeds a HYPE pool for the composite. |
| Launch A and B | Both launches return the original composite address. Each coin gets a separate pool against those same shares. |
| Buy A with HYPE | The buyer receives A and the composite’s total share supply increases. |
| Compare the pools | A’s price in shares changes. B’s price in shares stays fixed. The dollar value of B can still move if the underlying assets change price. |

Run from the repository root with [Foundry and an archive RPC](../contracts/README.md#build-and-test).

```sh
cd contracts
forge build src
FOUNDRY_PROFILE=test forge test --match-contract '^OneTest$' --match-test '^test_one_shared_composite_independent_markets' -vv
```

## Which pool sets the price?

| Pair | Purpose |
| --- | --- |
| Coin / composite | The coin’s liquidity and price in shares live here. [One](../contracts/src/One.sol) opens and locks this position. |
| Composite / HYPE | An optional market for the shares themselves. Its price can differ from the value of the underlying assets. |
| Coin / HYPE via [Door](../contracts/src/Door.sol) | A gateway for external routers. Its swaps settle in the coin / composite pool. It does not set an independent coin price. |

## Follow the transaction in the code

1. [Launch](../contracts/src/One.sol#L58) checks an existing composite against the Montra factory or creates a fresh one. The `Launched` event records the coin, composite address, creator and pool ID.
2. [Buy](../contracts/src/One.sol#L122) uses Montra’s zap to acquire shares from HYPE and swaps those shares for the coin. [The round-trip test](../contracts/test/One.t.sol#L25-L27) checks the buyer’s balance and the effect on a constituent market.
3. [Sell for shares](../contracts/src/One.sol#L137) transfers the shares directly to the seller. The HYPE exit instead redeems the shares and routes the underlying assets back to HYPE.
4. [The gateway tests](../contracts/test/Door.t.sol#L39-L44) exercise an external router and compare it with a direct Posy buy from the same initial state. The comparison allows a 2% tolerance in that fixture. It is not a guarantee for live trades.

## One coin, one market

A normal market has two sides, for example `COIN / HYPE`. Posy replaces the quote side with a composite:

```
COIN  /  (HERMES + UNSEEN + MONTRA + BLOB + LiquidV + EQTR)
```

- The composite can be **new**, made from up to 12 picked tokens, or **existing**, if it has no rules leg.
- Posy deposits the supply into one Uniswap v4 market at launch and locks the launch position. The HYPE gateway routes orders to this same market.
- The coin’s price in dollars equals its price in composite shares multiplied by the dollar value of one share. A trade can change the first number. The underlying assets can change the second.
- The composite is a real Montra composite: its recipe, supply and share value are readable on-chain.

### Example

Suppose the composite is equally weighted across six tokens. If one token doubles and the others stand still, the composite rises by about 1/6. The coin tied to it rises by about 17% as well, even if nobody buys or sells the coin. If that token halves, the coin falls by about 8–9%, and the same is true for every leg in the composite.

The [pricing test](../contracts/test/One.t.sol#L22-L24) trades just one underlying asset and checks that the coin’s pool price in shares stays fixed while its calculated market cap in HYPE changes.

## The launch transaction

A one-market launch is one wallet signature. Depending on the mode, it does all of this atomically:

1. Create a Montra composite from the selected tokens and weights (or verify an existing composite).
2. Create the fixed-supply coin: 18 decimals, ERC-20 with permit, no owner, no mint, no pause, no tax. The coin contract is a minimal proxy of a single `Coin` implementation.
3. Open the coin's only market against the composite and place all of the supply into it. Liquidity is locked forever.
4. Execute the creator's first buy.
5. Optionally seed and lock the composite's own 1% HYPE pool, or leave it empty for anyone to seed later.
6. Deploy a `Door` HYPE gateway for the coin when the routes are available.

If any step fails, the whole transaction reverts. The user only signs once.

## Trading

### On Posy

A trader can pay for a one-market coin with:

- **HYPE**, or
- **any token held in the composite**.

Under the hood, HYPE buys the composite's underlying tokens through the recorded routes, the assets mint composite shares, and the shares buy the coin in the coin's market — all in one transaction. Sells run the reverse path.

The first payment with a non-HYPE token can require token approvals plus the trade (up to three wallet prompts on the first trade, one afterwards). After that, buys and sells are one confirmation.

### Through `Door` and other apps

When routes are available, the coin has a `Door` HYPE pool whose hook has no independent price or inventory. Every swap in that pool is carried out in the coin's single market within the same transaction, and the pool's liquidity is transient. That gives the coin a standard Uniswap v4 pool that external routers can use, including Montra's Swap page by pasting the coin address.

Both routes reach the same market. Execution amounts can differ with routing, rounding and price impact. Between trades the Door pool holds a negligible amount of liquidity so indexers can discover it.

## Fees

| Event | Who is paid | Rate |
| --- | --- | --- |
| Someone buys a one-market coin | Posy receives 0.4% of the buy amount and the creator receives the rest of the fee in composite shares | 1–10%, set at launch |
| Someone sells a one-market coin | Nobody — the fee is paid in the coin and burned | 1–10%, set at launch |
| Trade in a basket’s own HYPE pool | Of fees earned by the locked position, 90% goes to the creator and 10% to Posy | 1% pool fee |
| Mint shares in a rules basket with an entry fee | Posy receives 10% of that fee. The rule divides the rest between the maker and the basket. | Creator sets a HYPE amount per new share |
| Plain Montra launch | Montra 0.4%; remainder split as chosen; Posy takes 10% of the creator side | 1–10% |
| A coin feeds a basket via `Feeder` | Into every basket share; Posy takes 10% of the fed part | Chosen by feeder owner |

Posy charges no separate launch fee. The creator funds the first buy, gas and any optional pool seed. Underlying swaps can incur fees and price impact.

### Fee collection and ownership

The [address book](../web/public/posy.json) records `platformBps` as 1,000, or 10%. This percentage applies to the specified fee streams above. [One](../contracts/src/One.sol) uses a separate constant of 4,000 parts per million of the buy amount, or 0.4%.

- **Coin trades.** Anyone can call `collect` to credit the recipients and burn the accumulated sell fees. The creator can claim shares or use `claimHype` to convert them through the underlying routes. `moveOwner` changes the creator fee recipient in one call. Previously credited balances stay with the recipient who earned them. The platform uses a separate two-step handover.
- **Basket liquidity.** [BasketLocker](../contracts/src/BasketLocker.sol) credits fees in HYPE and basket shares separately. If the locked position earns 10 HYPE in pool fees, the creator receives 9 HYPE and Posy receives 1 HYPE. The 10% applies to those fees, not the size of the trade. Moving the recipient does not unlock the position.
- **Ordinary coin launches.** [PosyLauncher](../contracts/src/PosyLauncher.sol) divides the creator side according to the launch settings after the platform share. [Works](../contracts/src/Works.sol) can buy and burn coins. Its separate reserve mechanism for compatible legacy launches lets people burn coins for a portion of accumulated basket shares. The current launch form keeps that reserve option off.

## Composites with rules

A rules leg is a zero-value program that sits inside a composite. It can add:

- a fee on creating new shares;
- a supply cap;
- an opening time;
- slow feeding by outside coins.

The creator fixes these settings at launch. The opening time and cap govern minting. They do not restrict redemption or trading of existing shares. Posy displays the rules separately from the priced holdings.

`Feeder` lets an existing Montra coin's creator point part of that coin's fees at a rules basket. Anyone can push what has accrued into every share; the creator retains the right to change the share or take fees back.

### A worked example of feeding a basket

Suppose an eligible Montra coin generates 10 HYPE in creator fees and the creator directs 40% to a basket. [Feeder](../contracts/src/Feeder.sol) sets aside 6 HYPE for the owner. Of the remaining 4 HYPE, 0.4 HYPE goes to the platform and 3.6 HYPE enters the basket’s reward stream.

[Rules](../contracts/src/Rules.sol) wraps the HYPE and releases a fresh contribution over one day. If contributions overlap, the contract adjusts the release period by amount. The composite collects available rewards during a harvest or mint. They become part of the basket’s holdings. An individual shareholder does not need to claim a separate payment.

This feature is for rules baskets. A coin against many uses a composite without a rules leg. The same basket cannot serve both purposes in that launch path.

## Two prices for one basket

A composite's own pool can trade at a price that differs from the summed value of its legs. Posy's token page shows both and offers a one-signature close-the-gap action: buy the cheap side and sell the other, all-or-nothing. If the round trip returns less than it costs, the transaction reverts and only gas is spent.

## Edge cases

- **Composite without a market.** An existing composite with no HYPE pool can only be the entire other side; it cannot be mixed with other tokens in the same one-market launch, because later HYPE buyers would not be able to route into it.
- **Frozen tokens.** If a token inside a composite freezes transfers, buying the coin can halt. Selling still works without that token's share.
- **Nested baskets.** A basket without its own market that holds another marketless basket can be bought through its own pool. Redeeming returns the inner basket's shares, not the inner basket's assets.
- **Thin pools.** Buying or selling the composite's legs can move their prices; the launch form warns when a pool is thin.
- **Dust balances.** Tokens with 6–8 decimals are judged by value, not raw units. Montra composites require at least 1,000,000 raw units per share.
- **Montra distribution.** Where routes exist, a trader can enter the coin address on Montra’s Swap page. `Door` routes the HYPE swap through the original market.


## Contract map

| Source | Role |
| --- | --- |
| [`One.sol`](../contracts/src/One.sol) | One-market launches, market creation, buy/sell routing, fee accounting, collect/burn. |
| [`Coin.sol`](../contracts/src/Coin.sol) | Minimal fixed-supply ERC-20 implementation; no owner, mint or pause. |
| [`Door.sol`](../contracts/src/Door.sol) | HYPE gateway pool for external routers; routes every trade into `One`. |
| [`PosyLauncher.sol`](../contracts/src/PosyLauncher.sol) | Legacy one-signature coin+basket launches, basket-only and coin-only launches; creates composites used by `One`. |
| [`BasketLocker.sol`](../contracts/src/BasketLocker.sol) | Locks basket pool liquidity forever and splits the fees from its locked position. |
| [`Works.sol`](../contracts/src/Works.sol) | Burn buys and floor buys with per-minute, price-bounded execution. |
| [`Rules.sol`](../contracts/src/Rules.sol) | Rules leg (`Rules`) and fee-split rulebook (`Rulebook`). |
| [`Feeder.sol`](../contracts/src/Feeder.sol) | Routes an older coin's fees into a rules basket. |
| [`Steward.sol`](../contracts/src/Steward.sol) / [`Start.sol`](../contracts/src/Start.sol) | Fee promises, staking and community takeovers. |
| [`montra/AnyPair.sol`](../contracts/src/montra/AnyPair.sol) / [`montra/MontraLaunch.sol`](../contracts/src/montra/MontraLaunch.sol) | Montra factory integration for composite quote pairs. |

Live addresses and technical notes are in [contracts/README.md](../contracts/README.md).
