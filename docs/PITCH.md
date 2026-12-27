# Posy · Montra composites as a trading currency

[Open Posy](https://posymarkets.xyz) · [Launch a coin](https://posymarkets.xyz/launch) · [Watch a buy](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-follow-the-buy-v3-x.mp4)

**How do you launch a coin for a community that follows both memecoins and the stock market?** A single trading pair can represent both. On Posy the creator chooses the assets, and Montra composite shares become the currency the coin trades against.

The creator has up to 12 choices in one market. All 12 could be different memecoins. They could also mix stock tokens, crypto, community coins and entire Montra baskets. Each basket uses one slot. A creator who likes an existing composite can reuse it directly.

## Two communities, one new market

Imagine one group runs a basket of stock tokens and another maintains a basket of memecoins. A creator wants both in the same market, with 60% of the starting value in the stock basket and 40% in the memecoin basket.

Posy can create a new composite holding both groups’ shares. Neither group needs to change its basket. The new coin trades against that combined composite, and a HYPE buy can purchase shares of both original baskets. That gives each community a new way for people to use what it has already built.

If the stock basket rises 10% while the memecoin basket falls 5%, the combined basket gains 4% at those starting weights. The coin’s quoted value also gains 4% if nobody trades it. A trade in the coin can change how many composite shares it commands.

[See the launch and redemption paths](COMPOSITES.md#twelve-picks-in-one-market)

![Choosing assets in the Posy launch form](screens/05-launch-pick.jpg)

## A three-project community

Imagine a community choosing MONTRA, HERMES and UNSEEN with starting weights of 50%, 30% and 20%. This example uses round numbers to show how the market works.

| What changes | What follows |
| --- | --- |
| Someone buys the new coin with HYPE | The route buys the assets in the recipe, mints composite shares and swaps them for the coin. |
| Nobody trades the new coin, but MONTRA falls 10% | If the other two assets and pool ratio stay flat, the composite and the coin’s quoted value both fall about 5%. |
| Demand for the new coin changes | Trading changes how many composite shares the market quotes per coin. The coin can diverge from the composite. |

The weights describe the starting mix. Token quantities define the recipe, so weights drift as prices move. Composite shareholders can redeem their shares for the underlying assets. Coin holders trade against those shares.

## What Montra gains

**A first use for a composite with no trading pool.** A creator finds an existing Montra basket whose ingredients can be bought with HYPE. Even if nobody has seeded a pool for the basket, Posy can mint shares from those ingredients. A second creator can use the same basket without dividing the first coin’s liquidity.

[Walk through two independent launches against one composite](COMPOSITES.md#one-composite-two-markets) · [Inspect the fork test](../contracts/test/One.t.sol#L70)

**A route into the underlying markets.** A HYPE buy that mints new shares sources each asset in the recipe. A sale can unwind the same route. The creator’s choice of assets therefore affects which markets a trade touches.

**Access from other apps.** When the routes are available, Posy’s [Door](../contracts/src/Door.sol) gives a Uniswap v4 router a HYPE entry point. The swap still settles in the original coin market.

## How a community can use Posy

Consider a group that already publishes a basket tracking several projects. Three different people can use the same work.

- **The basket creator** publishes a redeemable Montra share with a public recipe. A standalone rules basket can instead set conditions for minting if the goal is to control issuance.
- **A community founder** uses an eligible unrestricted basket as the other side of a coin market. A second founder can reuse it by address. Each launch keeps its own liquidity and fee settings.
- **A trader** can buy either coin with HYPE. A sale can return composite shares through the contract or unwind them into HYPE. The trade can therefore create purchases or sales in the underlying markets.

There is a separate path for an established project. Its fee recipient can direct part of future trading fees to a rules basket through [Feeder](../contracts/src/Feeder.sol). This lets the project contribute to a shared basket while keeping its existing coin.

## What the creator signs

One transaction prepares the composite, creates a fixed-supply coin, locks the market liquidity and executes the first buy. A failure reverts the transaction. The creator can also launch a standalone basket on Posy.

[![The launch experience](screens/02-tied-with-one-signature.jpg)](https://posymarkets.xyz/launch)

## Where the fees go

For a one-market coin, the creator chooses a fee from 1% to 10%. On a $100 buy in the coin market at a 3% fee, the creator receives $2.60 worth of composite shares and Posy receives $0.40 worth. This example excludes underlying swap costs and gas. On a sale the fee is collected in the coin and burned. A change in quoted value alone creates no trading fees.

[Fee schedule and edge cases](COMPOSITES.md#fees) · [Elysium deployment](../contracts/README.md#live-deployment) · [Architecture](HOW-IT-WORKS.md) · [Films and media](BRAND.md)

## Where Posy can grow

Our starting point is a community that already follows several projects. A creator can publish the basket recipe alongside the new coin’s address. Anyone can see which projects a buy touches, then reuse that same basket for a different market.

For Montra, the useful measures are how many distinct composites serve as trading pairs, how often creators reuse a basket, how many shares trades mint and redeem, and how much volume reaches the underlying pools. A change in market cap alone says little about adoption.

| Direction | What it would add |
| --- | --- |
| Creator tools and analytics | Show creators how often others reuse their composites and where trades route. Make these details easier to inspect on mobile. |
| Fee commitments and community management | [Steward](../contracts/src/Steward.sol) and [Start](../contracts/src/Start.sol) implement fee promises, staking and a community takeover process. The [contract guide](../contracts/README.md#supporting-modules) explains the conditions. |
| Montra factory support | [AnyPair](../contracts/src/montra/AnyPair.sol) and [MontraLaunch](../contracts/src/montra/MontraLaunch.sol) provide a path to direct composite pairing through Montra’s own factory. Adoption is Montra’s decision. Door already provides a separate route through compatible swap interfaces. |

## Built by ash

[ash](https://github.com/ashanomage) built Posy as an independent project on Elysium. A posy is a small bunch of flowers. In the launch form each flower represents an asset, and the bouquet shows what the creator chose to put together.

[Explore markets](https://posymarkets.xyz/explore) · [Follow Posy](https://x.com/PosyXYZ) · [Watch the launch film](https://github.com/ashanomage/posy/releases/download/v1.0.0/posy-launch-v3-1080p.mp4) · [Browse the source](https://github.com/ashanomage/posy)

Outside audit pending. Digital assets can lose their entire value.
