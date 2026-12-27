<p align="center"><a href="https://posymarkets.xyz"><img src="docs/brand/x-banner.png" alt="Posy — Launch a coin tied to anything" width="100%"></a></p>

<p align="center">
  <a href="https://posymarkets.xyz/launch"><b>Launch a coin</b></a> ·
  <a href="https://posymarkets.xyz/explore">Explore markets</a> ·
  <a href="https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-launch-v3-1080p.mp4">Watch the film</a> ·
  <a href="docs/COMPOSITES.md#twelve-picks-in-one-market">Composite walkthrough</a> ·
  <a href="docs/PITCH.md">Product brief</a> ·
  <a href="https://x.com/PosyXYZ">Follow Posy</a>
</p>

# Posy · Launch a coin against a Montra composite

**A memecoin and a stock token? Two entire Montra baskets? All four asset categories in one market?**

Posy lets you launch a coin against **up to 12 different assets**. Mix memecoins, tokenized stocks, crypto and existing Montra composites. You can also use all 12 slots for one category. Choose the starting weights and sign once.

Montra turns the mix into one tradable asset called a **composite**. Posy pairs your new coin with shares of that composite in a single Uniswap v4 pool. That keeps the coin’s liquidity together even when a dozen assets help determine its price.

## What fits in one market?

These examples show starting weights. The picker checks which assets have usable trading routes.

| You want to combine | Example mix for the other side of your coin |
| --- | --- |
| **Memecoin + stock token** | 50% PURR and 50% wNVDAx |
| **Two composites** | 60% of a tech basket and 40% of a community coin basket |
| **All four categories** | 30% BLOB, 25% wNVDAx, 20% WHYPE and 25% of an existing Montra basket |
| **One whole ecosystem** | 12 different community tokens, each starting at one twelfth of the mix |
| **An existing composite** | 100% of one eligible Montra basket, using its original address and recipe |

**We tested all 12 slots together.** On an Elysium fork we combined six community coins, two tokenized securities, WHYPE, USDC and two Montra baskets. We verified every holding, bought the coin with HYPE and sold it back. [Inspect the transaction test](contracts/test/Door.t.sol#L122-L164).

## A composite can hold other composites

Suppose a tech community has already built a basket of stock tokens. A second community has built a basket of memecoins. A third creator can select **both baskets** in Posy. Each basket takes one slot, regardless of how many tokens it holds.

```mermaid
flowchart LR
    A["Tech basket"] -->|60%| C["New Montra composite"]
    B["Memecoin basket"] -->|40%| C
    C -->|Shares| P["One trading pool"]
    D["Your new coin"] --> P
```

A 60/40 mix gives the tech basket 60% of the starting value and the memecoin basket 40%. The new composite holds shares of both. The creator can stop there and launch a **basket of baskets**, or use the combined basket as the asset their new coin trades against. The original baskets keep their own addresses, holdings and redemption rules.

**Traders can still pay in HYPE.** For a mixed basket, the router buys the selected tokens and any inner basket shares through their available routes. Montra mints the outer shares, and Posy swaps them for the coin. The buyer receives the coin. Only the holder of a composite share can redeem it for its contents.

[Explore the 12-asset example](docs/COMPOSITES.md#twelve-picks-in-one-market) · [Try the picker](https://posymarkets.xyz/launch) · [Watch a buy](#follow-one-buy)

[Launch modes](#what-you-can-launch) · [Basket tools](#what-a-basket-can-do) · [Fees](#where-the-fees-go) · [Contracts and addresses](#on-elysium) · [Films](#films) · [Developer setup](#build-and-verify)

## One composite, two independent markets

Two creators can use the same Montra composite **even if it has no HYPE pool of its own**. Posy can mint shares directly from the underlying assets when each has a route from HYPE and the composite has no [rules leg](docs/COMPOSITES.md#composites-with-rules).

| What changes | Coin A | Coin B |
| --- | --- | --- |
| A trader buys only Coin A | A’s price in shares changes | B’s price in shares stays put |
| The composite gains 5% with no coin trades | A’s quoted dollar value rises 5% | B’s quoted dollar value rises 5% |

[See the fork test](contracts/test/One.t.sol#L70-L102) · [Run the example](docs/COMPOSITES.md#one-composite-two-markets) · [Check the results](https://github.com/ashanomage/posy/actions/workflows/test.yml)

## What if nobody trades the coin?

Take the 50/50 PURR and wNVDAx example. If wNVDAx rises 10% and PURR stays flat, the basket gains 5%. With no trades in your coin, its quoted dollar price and market cap also rise 5%. A 10% drop in wNVDAx works the same way in reverse.

**Coin price in dollars = shares per coin × dollar value per share.** Trades change the first number. The tokens in the basket move the second. Starting weights drift as prices change.

[See the pricing example](docs/COMPOSITES.md#example) · [Read the pricing test](contracts/test/One.t.sol#L22)

## Follow one buy

[![Follow the Buy — watch the 34-second walkthrough](docs/media/follow-the-buy-cover.jpg)](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3-x.mp4)

1. **Pay in HYPE.** The router acquires the tokens or basket shares the recipe calls for.
2. **Mint shares.** Montra takes those tokens and issues composite shares.
3. **Get the coin.** Posy swaps the shares for the coin in its market. All three steps settle together or revert together.

Where HYPE routing is available, [Door](contracts/src/Door.sol) lets traders buy and sell through Montra’s Swap page by coin address. Those swaps settle in the original pool.

[Launch flow and fees](docs/COMPOSITES.md) · [How it works on the site](https://posymarkets.xyz/how)

A seller can take composite shares directly through [One.sellForShares](contracts/src/One.sol#L137) or redeem them through the HYPE route. The HYPE route can sell the underlying tokens, so trading activity can flow in either direction.

## What you can launch

Open the [launch studio](https://posymarkets.xyz/launch). The first choice determines what people will own when they buy.

| Choose | What you create | What the buyer holds |
| --- | --- | --- |
| **Coin against many** | A fixed-supply coin trading against a new or existing Montra composite. Pick up to 12 supported assets, including memecoins, tokenized stocks, crypto and eligible baskets. | A coin with its own market price. A holder can sell for shares through the contract. |
| **Basket only** | A Montra composite with its own HYPE market. The creator can add minting rules and include other baskets. | A share redeemable for the basket’s underlying assets. |
| **Coin only** | A coin against one of Montra’s listed pairs. The creator chooses how to divide fees between their wallet, holders and buybacks that burn coins. | The coin from a standard Montra launch. |

For a coin against many, the creator chooses the weights, fee and first buy. The launch transaction creates or verifies the composite, deploys the coin, locks the launch liquidity and makes that first purchase. If a step fails, the transaction reverts.

## What a basket can do

**Hold other baskets.** Imagine combining a basket of stock tokens with a basket of ecosystem tokens. The outer basket holds shares of each. Redeeming the outer share returns those inner shares, which holders can redeem separately. Available trading routes determine which combinations work.

**Set rules for new shares.** A standalone basket can charge a mint fee, cap supply or set an opening time. Posy puts these instructions in a zero-value component called a rules leg. Existing holders can still redeem. Coin markets require a composite without this leg so a mint cap cannot block a future buy.

**Receive fees from another coin.** An existing Montra creator can direct part of their fees into a rules basket through [Feeder](contracts/src/Feeder.sol). For example, a community can channel fees from its original coin into a shared basket without launching another coin. The creator controls future contributions. [Rules](contracts/src/Rules.sol) spreads each contribution over time.

**Compare two prices.** A basket’s HYPE pool can price a share differently from what its contents are worth. Posy checks both directions. When the numbers work, **Close the gap** can mint shares and sell them, or buy shares and redeem them. The transaction reverts if it returns less HYPE than it spends, before gas.

[How the pools interact](docs/COMPOSITES.md#which-pool-sets-the-price) · [Rules and fee streams](docs/COMPOSITES.md#composites-with-rules) · [Routing limits](docs/COMPOSITES.md#edge-cases)

## Where the fees go

The creator sets a **1% to 10% trading fee** for a coin against many. The contract takes the fee in the asset entering the pool.

| Example at a 3% fee | Result |
| --- | --- |
| Buy with $100 worth of composite shares | The creator earns $2.60 in shares and Posy earns $0.40 in shares. The $3 fee includes both amounts. |
| Sell 1,000 coins | The pool collects 30 coins in fees. The contract burns them when someone collects the fees. |
| The basket’s value changes without a trade | The coin’s quoted value can move. Nobody earns a trading fee. |

The examples exclude gas, underlying swaps and price impact. Posy charges no separate launch fee. The creator funds the first buy and any optional starting liquidity for the basket. A basket’s own HYPE pool uses a separate fee schedule.

[All fee splits and claims](docs/COMPOSITES.md#fees) · [Creator economics](docs/PITCH.md#where-the-fees-go)

## Inside Posy

Browse [Explore](https://posymarkets.xyz/explore) without an account or wallet. Open a market to inspect its contract address, candles, recent trades and holders. Check what one share contains and how much each asset contributes to its value.

For supported routes, pay with HYPE or a token in the basket. A first token payment can require approvals before the swap. The wallet signs each transaction. Creators can review positions and claim fees from [Portfolio](https://posymarkets.xyz/me).


![Posy home page](docs/screens/01-home.jpg)

| Choose the assets | Set the starting weights |
| --- | --- |
| ![Token picker](docs/screens/05-launch-pick.jpg) | ![Launch form](docs/screens/06-launch-form.jpg) |
| **One signature** | **Fee settings** |
| ![Launch in one signature](docs/screens/02-tied-with-one-signature.jpg) | ![Fees](docs/screens/03-fees.jpg) |
| **Night** | **Mobile** |
| ![Posy at night](docs/screens/09-home-night.jpg) | <img src="docs/screens/10-phone.jpg" width="260" alt="Posy on a phone"> |

[Bouquet preview](docs/screens/07-launch-bunch.jpg) · [How it works](docs/screens/08-how-it-works.jpg) · [The tulip story](docs/screens/04-the-first-memecoin.jpg) · [All ten screens](docs/BRAND.md#screenshot-gallery)

## Films

[![Watch the Posy launch film](docs/media/launch-film-cover.jpg)](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-launch-v3-1080p.mp4)

| Film | Watch | Extras |
| --- | --- | --- |
| Launch film · 31s | [1080p](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-launch-v3-1080p.mp4) | [Source](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-launch-v3-source.zip) |
| Follow the Buy · 34s | [1080p](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3-x.mp4) · [Vertical](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3-vertical.mp4) | [Captions](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3.srt) · [Source](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3-source.zip) |
| What would you pair? · 20s | [Social cut](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-what-would-you-pair.mp4) | [Poster](docs/media/what-would-you-pair.jpg) |

[All films and downloads](https://github.com/ashanomage/posy/releases/tag/v1.0.0) · [Screenshots and brand assets](docs/BRAND.md)

## On Elysium

Posy runs on Elysium, chain **99901**, with HYPE for gas. The [address book](web/public/posy.json) identifies the contracts the app uses. See [deployment details](contracts/README.md#live-deployment) for their roles.

| Component | Role |
| --- | --- |
| [One](contracts/src/One.sol) and [Coin](contracts/src/Coin.sol) | Create the fixed-supply coin, open its market against composite shares and account for trades and fees. |
| [Door](contracts/src/Door.sol) | Lets compatible routers reach that market through HYPE. Try a coin address in Montra Swap. Automatic inclusion in Montra’s coin list is a separate matter. |
| [PosyLauncher](contracts/src/PosyLauncher.sol) and [BasketLocker](contracts/src/BasketLocker.sol) | Create composites through Montra, seed a basket’s HYPE pool when requested and lock its initial position. |
| [Rules](contracts/src/Rules.sol), [Feeder](contracts/src/Feeder.sol) and [Works](contracts/src/Works.sol) | Set basket mint conditions, direct fees into baskets and execute creator-selected buybacks. |

<details>
<summary>View Elysium addresses and explorer links</summary>

| Contract or recipient | Address |
| --- | --- |
| `PosyLauncher` | [`0xaE6f348120C347486DAed40e4E751b2b536414ae`](https://elysium.kinetiq.xyz/address/0xaE6f348120C347486DAed40e4E751b2b536414ae) |
| `BasketLocker` | [`0x3C4F8BE6AD24C2F6aE2eD76aBBe8B8C0D51F8A38`](https://elysium.kinetiq.xyz/address/0x3C4F8BE6AD24C2F6aE2eD76aBBe8B8C0D51F8A38) |
| `Works` | [`0x6D9324A40Cf0c5345d3C22B8CA3Cf29f868A391b`](https://elysium.kinetiq.xyz/address/0x6D9324A40Cf0c5345d3C22B8CA3Cf29f868A391b) |
| `Rulebook` (`Rules`) | [`0x1573c20218F3222eEF9bEdD7c0ab26441FF87960`](https://elysium.kinetiq.xyz/address/0x1573c20218F3222eEF9bEdD7c0ab26441FF87960) |
| `Feeder` | [`0x193Fc6F58DE20d23B0263e0D5be71480347D0565`](https://elysium.kinetiq.xyz/address/0x193Fc6F58DE20d23B0263e0D5be71480347D0565) |
| `One` | [`0x8187869AA353b0B14a7502ca2d99d4A3174A6018`](https://elysium.kinetiq.xyz/address/0x8187869AA353b0B14a7502ca2d99d4A3174A6018) |
| `Coin` implementation (`master`) | [`0x6d88594D23828e9CFcd704864a32C87704bc65F8`](https://elysium.kinetiq.xyz/address/0x6d88594D23828e9CFcd704864a32C87704bc65F8) |
| `Door` | [`0x0532d61d2C758512c64F03b61241C6E1cDe2E8cc`](https://elysium.kinetiq.xyz/address/0x0532d61d2C758512c64F03b61241C6E1cDe2E8cc) |
| Platform fee recipient | [`0x480bAfb838C10b203AEBdE7Bc981898e9A573e97`](https://elysium.kinetiq.xyz/address/0x480bAfb838C10b203AEBdE7Bc981898e9A573e97) |

</details>

**Beyond the core contracts.** The repository also includes [Steward and Start](contracts/README.md#supporting-modules) for fee commitments, staking and community takeovers. [AnyPair and MontraLaunch](contracts/src/montra) show how Montra’s factory could accept composite pairs directly. Montra controls factory integration. [See the product direction](docs/PITCH.md#where-posy-can-grow).

[Architecture and API](docs/HOW-IT-WORKS.md) · [Privacy and storage](docs/DATA.md) · [Brand kit](docs/BRAND.md) · [Source licences](NOTICE)

## Build and verify

[GitHub checks](https://github.com/ashanomage/posy/actions/workflows/test.yml) cover twelve Elysium fork tests, contract source hashes, the web build, server syntax, local links and the deployment table.

Use Node.js 24, npm and Foundry. From the repository root, run each block in its own terminal.

```sh
cd server
npm ci
PORT=8798 node index.mjs
```

```sh
cd web
npm ci
npm run dev
```

See [local setup](docs/HOW-IT-WORKS.md) for the API port, initial sync, optional keeper and environment variables.

| Component | Where to start |
| --- | --- |
| [Web app](web) | [Launch form](web/src/pages/Launch.tsx) and [market view](web/src/pages/Token.tsx) |
| [API and indexer](server) | [Event indexing and pricing](server/index.mjs) · [Data and privacy](docs/DATA.md) |
| [Contracts](contracts) | [Market](contracts/src/One.sol) · [Build and tests](contracts/README.md#build-and-test) |
| Elysium · chain 99901 | [Deployment manifest](web/public/posy.json) · [Live configuration](https://posymarkets.xyz/posy.json) · [API health](https://posymarkets.xyz/api/health) |

[What CI runs and what it leaves out](contracts/README.md#scope-of-the-github-checks) · [Production configuration](docs/HOW-IT-WORKS.md#5-production-shape)

Posy is an independent project built on Montra. Montra controls its own factory, listings and Swap interface.

**Outside audit pending.** Digital assets can lose their entire value.

Built by [ash](https://github.com/ashanomage) · [MIT source licence](LICENSE) · [Brand and third-party notices](NOTICE)
