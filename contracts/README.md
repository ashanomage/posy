# Posy contracts

Solidity 0.8.28, Foundry. The contracts connect to Montra's composite factory and Uniswap v4 on Elysium mainnet (chain `99901`, HYPE for gas).

**Status:** Live on Elysium mainnet. Outside audit pending.

## Live deployment

The core contracts are live on Elysium and power [posymarkets.xyz](https://posymarkets.xyz). The canonical address book is [`web/public/posy.json`](../web/public/posy.json).

| Contract | Live address | Role |
| --- | --- | --- |
| `PosyLauncher` | [`0xaE6f348120C347486DAed40e4E751b2b536414ae`](https://elysium.kinetiq.xyz/address/0xaE6f348120C347486DAed40e4E751b2b536414ae) | Launches a coin, a basket and the basket's pool in one transaction; creates new composites for one-market launches. |
| `BasketLocker` | [`0x3C4F8BE6AD24C2F6aE2eD76aBBe8B8C0D51F8A38`](https://elysium.kinetiq.xyz/address/0x3C4F8BE6AD24C2F6aE2eD76aBBe8B8C0D51F8A38) | Opens a basket's 1% HYPE pool, locks its liquidity for good and splits the locked position’s fees between creator and platform. |
| `Works` | [`0x6D9324A40Cf0c5345d3C22B8CA3Cf29f868A391b`](https://elysium.kinetiq.xyz/address/0x6D9324A40Cf0c5345d3C22B8CA3Cf29f868A391b) | Burn and floor slot: buys the coin back and burns it, or buys basket shares for the floor. |
| `Rulebook` (`Rules`) | [`0x1573c20218F3222eEF9bEdD7c0ab26441FF87960`](https://elysium.kinetiq.xyz/address/0x1573c20218F3222eEF9bEdD7c0ab26441FF87960) | The rules leg: mint fee, supply limit, opening time, slow feeding. Worth exactly zero. |
| `Feeder` | [`0x193Fc6F58DE20d23B0263e0D5be71480347D0565`](https://elysium.kinetiq.xyz/address/0x193Fc6F58DE20d23B0263e0D5be71480347D0565) | Lets an older Montra coin send part of its fees into a basket, and take them back. |
| `One` | [`0x8187869AA353b0B14a7502ca2d99d4A3174A6018`](https://elysium.kinetiq.xyz/address/0x8187869AA353b0B14a7502ca2d99d4A3174A6018) | One-market launches: one coin, one locked market against a Montra composite of up to 12 tokens. |
| `Coin` implementation (`master`) | [`0x6d88594D23828e9CFcd704864a32C87704bc65F8`](https://elysium.kinetiq.xyz/address/0x6d88594D23828e9CFcd704864a32C87704bc65F8) | Fixed-supply coin program copied as EIP-1167 minimal proxies. No owner, no mint, no pause. |
| `Door` | [`0x0532d61d2C758512c64F03b61241C6E1cDe2E8cc`](https://elysium.kinetiq.xyz/address/0x0532d61d2C758512c64F03b61241C6E1cDe2E8cc) | HYPE gateway pool for each one-market coin: every trade in it resolves inside the coin's one market. Makes the coin tradable by Uniswap v4 routers and Montra's Swap page by address. |
| Platform fee recipient | [`0x480bAfb838C10b203AEBdE7Bc981898e9A573e97`](https://elysium.kinetiq.xyz/address/0x480bAfb838C10b203AEBdE7Bc981898e9A573e97) | Receives Posy's share; a wallet, not a contract. |

## Supporting modules

This table describes the source code. The [deployment manifest](../web/public/posy.json) lists the addresses used by the app.

| Source | Role |
| --- | --- |
| [`src/Steward.sol`](src/Steward.sol) | Owns a coin's fee slot for good and enforces a fee promise: the promised share (burn + stakers) can only grow, any other change is public for 3 days, and a takeover needs the judge's yes plus either long creator silence or 20% of circulating supply staking for 3 days. |
| [`src/Start.sol`](src/Start.sol) | Launches a one-market coin with a Steward-managed fee plan in one signature. |
| [`src/montra/AnyPair.sol`](src/montra/AnyPair.sol) | Read-only plug-in for Montra's own factory: accepts any Montra composite as a quote pair, using HYPE's own menu and tiers. |
| [`src/montra/MontraLaunch.sol`](src/montra/MontraLaunch.sol) | One-signature composite launch through Montra's factory with `AnyPair`. |

`FROZEN.sha256`, `FROZEN-steward.sha256` and `FROZEN-montra.sha256` record the hashes of the frozen sources, and `FROZEN-v7.sha256` is the previous one-market freeze.

## What a one-market launch does

1. **Make or select the composite.** The creator picks up to 12 tokens (memecoins, stocks, crypto or Montra composites) and their starting weights. `One` calls `PosyLauncher` to create the composite, or uses an existing composite that has no rules leg.
2. **Launch the coin.** `Coin` is deployed as a fixed-supply minimal proxy with the creator's metadata. The whole supply is placed in one Uniswap v4 market against the composite. Nobody can take that liquidity out or mint more coins.
3. **First buy.** The creator's first buy is executed atomically in the same transaction. All steps happen in one signature, or nothing happens.
4. **Trade.** Buys with HYPE go through `One`: HYPE buys the composite's assets, mints composite shares, and buys the coin in the same market. Holders can also pay with any token in the composite. `Door` exposes a HYPE pool whose trades are always routed into the one market, so standard Uniswap v4 routers and Montra's Swap page (by contract address) can trade the coin too.
5. **Follow the market.** The coin’s price in dollars equals its price in composite shares multiplied by the dollar value of one share. A trade can change the first number. The underlying assets can change the second.
6. **Fees.** The creator chooses the coin fee at launch (1-10%). On a buy, Posy takes a flat 0.4% of the trade and the rest of the creator fee goes to the creator. On a sell, the fee is paid in the coin and burned. The buy fee accrues in composite shares. For a 3% fee the creator gets 2.6 percentage points and Posy gets 0.4. The optional composite / HYPE pool charges 1%. Its initial locked position stays locked. Other providers can withdraw their own positions.
7. **Publicly checkable.** Each composite is a real Montra composite with a public recipe and share supply. The coin's market, locked liquidity and fee parameters are readable from the deployed contracts.

## Other launch modes

`PosyLauncher` remains the path for:

- **Basket only:** a Montra composite plus its own pool, optionally with a rules leg.
- **Coin only:** a plain Montra coin against one pair from Montra's list, with the creator's fee split.

The site's main mode is the one-market launch described above.

## Mechanics and technical notes

- **Fixed supply.** The coin uses a minimal proxy with a fixed implementation. The launch liquidity stays locked.
- **Exposure.** The coin trades against shares. Holding the coin does not confer redemption rights over the composite.
- **Frozen or illiquid tokens.** If a token on the other side freezes transfers or has no market, buying the coin can pause; selling remains possible without that token's share. A composite without its own market can only be used alone as the other side.
- **Baskets of baskets.** A marketless basket that holds another marketless basket can be bought through its own pool; redeeming returns the inner basket's shares, not the inner assets.
- **Rules legs.** Baskets with a rules leg are valid Posy baskets and are surfaced directly by Posy; `Feeder` lets an existing coin feed a rules basket.
- **Montra distribution.** Where routes exist, a trader can enter the coin address on Montra’s Swap page. `Door` routes the HYPE swap through the original market.
- **Keeper.** Fees accrue without the keeper and anyone can call the public functions; the keeper automates them and refreshes the public `Door` pool price.

## Build and test

Requirements: Foundry (tested with forge 1.11), Python 3 for regenerating interfaces, and network access for the RPC fork tests. `forge-std` 1.18.0 is vendored in `lib/forge-std` under its MIT/Apache-2.0 licenses.

```bash
cd contracts
forge build src
FOUNDRY_PROFILE=test forge build test
FOUNDRY_PROFILE=test forge test --match-contract '^OneTest$'
python test/make_types.py             # optional: regenerate test/Types.sol after interface changes
```

`Posy.t.sol` forks Elysium at block `31066855` through `FORK_URL` (default `https://rpc.montramarkets.xyz`). Set `FORK_URL` to use another archive RPC.

### Test coverage

The Foundry suite in `test/` covers:

- `Posy.t.sol` - launches, fees, pricing, floor, burn, rules.
- `One.t.sol` - one-market launch, buys and sells, market-cap pass-through, liquidity locking, platform cut, existing composites, edge cases.
- `Door.t.sol` - HYPE gateway pool, external router trades, payments in composite tokens, Montra swap integration.
- `Steward.t.sol` - fee promises, staking, takeovers, timing and limits.
- `AnyPair*.t.sol` - Montra factory plug-in against live-contract behaviour on a fork.
- `Attack`, `Review8`, `ReviewAP`, `Hard`, `Nest`, `Thief`, `Milk`, `Pump`, `Rules`, `Floor`, `Feeder` - adversarial and invariant checks.

### Scope of the GitHub checks

[GitHub Actions](../.github/workflows/test.yml) builds production contracts, compiles the test tree and executes twelve selected tests on an Elysium fork. It verifies the current source manifests separately. The historical v7 snapshot describes a different build.

| Suite | Checks that run on each push to main |
| --- | --- |
| [OneTest](test/One.t.sol) | Launch, HYPE buy, price movement without a coin trade, existing basket, shared composite with independent markets, locked liquidity, fee collection and the 0.4% cut. |
| [DoorTest](test/Door.t.sol) | A 12-asset launch with two composites, redemption of a basket of baskets, an external router round trip and comparison with the direct route. |

Run the wider suite from `contracts/` after the production build with `FOUNDRY_PROFILE=test forge test`. A green GitHub check covers the twelve named cases only. The broader suite includes historical tests with different expectations.

- Earlier runs reported failures in inherited copies of `test_one_edge_dust_cannot_block_the_next_basket` and `test_one_edge_filling_our_own_edge_is_dear`. Compare the derived fixtures with the original [OneTest](test/One.t.sol) fixture when interpreting those results.
- [ReviewAP](test/ReviewAP.t.sol) records earlier behavior for paused assets and coins outside Montra’s factory. [AnyPair3](test/AnyPair3.t.sol) contains the updated rejection checks. Historical counts include inherited cases and do not describe the current CI run.

## Deployment notes

Deployment is owner-operated. The browser deployment pages (`/deploy.html`, `/new.html`, `/steward.html`, `/montra.html`) build deployment transactions and require the owner's wallet to sign. `web/public/posy.json` is the live address book consumed by the site and server.

Never commit private keys, keeper keys, SSH keys or server backups. The repository's `.gitignore` excludes them.
