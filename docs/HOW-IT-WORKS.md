# How Posy works

Posy has four moving parts: a static React site, a Node indexer/API, immutable Solidity contracts on Elysium, and a keeper. No part of the site holds a wallet key. The browser only asks the visitor's wallet to sign a launch or a trade.

```
Elysium RPC + Montra API + Posy contract events
                   |
        server/index.mjs -> posy.db (SQLite) -> /api/* -> web/dist (React 19 + Vite)
                   |
        server/house.mjs (profiles, reports, fee promises, panel sessions, aggregate counts)
                   |
        server/keeper.mjs (automated upkeep; calls only permissionless functions)

Browser wallet -> One / Door / PosyLauncher / Works / Feeder -> Uniswap v4 + Montra composites
       |
       +-> reads RPC and public APIs directly for quotes, balances and simulations
```

## 1. Contracts on Elysium

Elysium is chain `99901`; gas and the native asset are HYPE. The live address book is [`web/public/posy.json`](../web/public/posy.json); roles, addresses and deployment notes are in [`contracts/README.md`](../contracts/README.md).

The main path is a **one-market launch** through `One.sol`:

1. `PosyLauncher` creates a Montra composite from up to 12 chosen tokens (or `One` accepts an existing composite with no rules leg).
2. `Coin` is deployed as a fixed-supply EIP-1167 minimal proxy. There is no owner, mint or pause.
3. The whole coin supply is placed into one Uniswap v4 market against the composite with permanently locked liquidity.
4. The creator's first buy happens in the same transaction. If any step fails, the whole transaction reverts.
5. A `Door` HYPE gateway pool is deployed for the coin when routes are available. Its swaps always execute inside the coin's one market, which lets external Uniswap v4 routers and Montra's Swap page (by contract address) trade it without creating a second price.

`BasketLocker` locks a basket's own 1% HYPE pool and splits fees on the locked position between the creator and Posy; `Works` handles burn and floor operations; `Rules` provides zero-value rules legs and the fee-split rulebook; `Feeder` routes part of an older coin's fees into a rules basket.

See [supporting modules](../contracts/README.md#supporting-modules) for the fee management and factory integration source code.

The browser contains owner deployment pages (`/deploy.html`, `/new.html`, `/steward.html`, `/montra.html`). Deployment is manual and owner-operated.

## 2. Indexer and API (`server/`)

[`server/index.mjs`](../server/index.mjs) is a single Node 24 process:

- Opens SQLite with the built-in `node:sqlite` module (`posy.db` by default).
- Reads Elysium logs for Posy's contracts and pool activity from `fromBlock` in `posy.json`, and reads Montra's public API for tokens, baskets and metadata.
- Keeps launches, swaps, liquidity events, balances, price history, pool state and token/composite details in SQLite.
- Serves JSON over `/api/*` and server-sent events over `/api/stream`.

[`server/house.mjs`](../server/house.mjs) adds the features that are not purely chain-derived: fee promises and takeovers, creator profiles, reports, admin-panel sessions and aggregate visitor counts. Its visitor counting hashes the request IP and user agent with a daily salt and discards the salt; it does not set visitor cookies.

[`server/keeper.mjs`](../server/keeper.mjs) is the keeper. It moves earned fees and refreshes the public `Door` pool price when worthwhile, calling only functions that are open to anyone. It runs with a dedicated low-balance wallet via `KEEPER_KEY_FILE` and cannot take user funds. Never commit a keeper key.

The indexer itself holds no key and signs nothing.

### Important endpoints

| Endpoint | Returns |
| --- | --- |
| `GET /api/health` | Sync state, head block, indexed block, launch count. |
| `GET /api/config` | Public address book the site was built against. |
| `GET /api/stats` | Aggregate launch, volume, creator, holder and burn totals. |
| `GET /api/launches` | Launch cards; supports `q`, `creator`, `sort`, `hidden`. |
| `GET /api/tokens` | Token search and popular tokens. |
| `GET /api/pairs` | Pair list used by the launch form. |
| `GET /api/token/:address` | Token metadata and pricing. |
| `GET /api/t/:address` | Full coin/basket page data. |
| `GET /api/t/:address/candles`, `/trades`, `/history`, `/activity` | Chart, recent trades, historical prices and activity. |
| `GET /api/composites`, `/api/composites/:address` | Montra composite catalog and detail. |
| `GET /api/montra` | Montra baskets and HYPE/USD. |
| `GET /api/stream` | Server-sent events for new chain activity. |
| `GET /api/keep?n=...` / `POST /api/keep` | Images and metadata stored by the operator for coin pages. |
| `* /api/*` (panel, reports, profile, takeovers, quotes) | Handled by `house.mjs`. |

A fresh database takes a while to catch up from `fromBlock`; `GET /api/health` reports `synced: true` when it is current. Montra's API can be slow; the server memoizes the last good answers.

## 3. Website (`web/`)

The frontend is React 19, TypeScript, Vite 8 and Tailwind CSS 4. `viem` handles chain reads and writes; TradingView Lightweight Charts draws charts.

- `src/pages/` - Home, Explore, Launch, Token, Portfolio (`/me`), How it works, Takeovers and management pages.
- `src/chain/` - ABIs, addresses, quote and route logic, chain helpers.
- `src/components/`, `src/ui/` - interface components; `src/scenes/` and `src/art/` - the home page's sky/field/tulip scene.
- `src/brand/` - name, links and theme rules.
- `src/deploy/` - owner-only contract deployment pages.
- `public/` - icons, fonts, token logos, flower and sky assets, and the live `posy.json`.

Vite bakes `public/posy.json` into the production HTML as `window.__posy`, so the first API reads can start before the JavaScript bundle arrives. Footer links live in `src/brand/links.ts`.

Production build:

```bash
cd web
npm ci
npm run build          # type-checks with tsc --noEmit, then writes dist/
```

`web/.env.production` sets `VITE_SITE=https://posymarkets.xyz`, which is baked into canonical and social meta tags. Other build-time variables are documented in `web/.env.example`; `VITE_FORK` and `VITE_RPC` are for private local fork testing and are not needed for production.

## 4. Local development

Requirements: **Node 24 or newer** (the API uses `node:sqlite` and imports TypeScript files directly) and npm. For the contracts, Foundry (tested with `forge 1.11.0`) and Python 3 for regenerating test interfaces.

### Run the API and site

The Vite dev server proxies `/api` to `http://127.0.0.1:8798`, so start the API on that port.

```bash
# terminal 1 - API and indexer (first sync may take several minutes)
cd server
npm ci
PORT=8798 node index.mjs

# terminal 2 - website
cd web
npm ci
npm run dev            # http://127.0.0.1:5210
```

Windows PowerShell:

```powershell
# terminal 1
cd server; npm ci
$env:PORT = "8798"; node index.mjs

# terminal 2
cd web; npm ci
npm run dev
```

The server listens on `127.0.0.1` only. It reads `../web/public/posy.json` by default and writes `server/posy.db` by default; both paths are overridable. Open `http://127.0.0.1:5210`. Browsing works without a wallet; launching or trading requires a browser wallet on Elysium with HYPE for gas. The public deployment already runs the live indexer and API.

Other web scripts: `npm run preview` serves the built `dist/` locally, and `npm run deploy-page` opens the owner deployment page at `http://127.0.0.1:5211/deploy.html`.

### Server configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `PORT` | `8797` (`8798` for local Vite dev) | HTTP port; server binds `127.0.0.1`. |
| `CONFIG` | `../web/public/posy.json` | Public address book. |
| `DB` | `server/posy.db` | SQLite database path. |
| `RPC` | `https://rpc.montramarkets.xyz` | Elysium RPC endpoint; the client has a fallback. |
| `KEEP` | `server/kept` | Directory for uploaded coin images and metadata; back it up. |
| `LOGOS` | `../web/public/logos` | Optional local logo directory. |
| `ADMINS` | empty | Comma-separated extra admin wallet addresses for the panel. |
| `KEEPER_KEY_FILE` | none | File containing the keeper wallet's private key (keeper only). |
| `KEEPER_KEY` | none | Inline alternative to `KEEPER_KEY_FILE`; prefer the file. |
| `DRY=1` | off | Keeper prints what it would do without sending transactions. |

Keeper tuning defaults: `EVERY=45` seconds between rounds, `WORTH=12` (only move funds worth at least 12x gas), `FLOOR=0.02` HYPE minimum balance. `ONCE=1` runs one round and exits. A deployment script can run the keeper under a process supervisor; never place the key in the repository or web root.

## 5. Production shape

Build the site, copy `web/dist/` to the web root, and run `node index.mjs` on `127.0.0.1:8797` under an unprivileged user. A typical Caddy front:

```caddyfile
posymarkets.xyz {
  encode zstd gzip

  handle /api/* {
    reverse_proxy 127.0.0.1:8797 {
      flush_interval -1
    }
  }

  handle {
    root * /var/www/posy
    @fixed path /assets/* /real/* /pts/* /flowers/* /logos/*
    header @fixed Cache-Control "public, max-age=604800"
    try_files {path} /index.html
    file_server
  }
}
```

Operational notes:

- The site build contains `posy.json` baked in. Rebuild and redeploy after changing addresses, admins or links.
- Keep the SQLite database and the `KEEP` directory on persistent storage and back them up; uploaded coin images cannot be reconstructed from chain data.
- Do not serve `web/` source files or the server directory from the web root. Only `web/dist/` is public.
- The RPC endpoint, Montra API and the domain are external dependencies; if they fail, the API returns cached data where possible and `503` otherwise.
- The first production sync must run from `fromBlock` and may take a while; watch `/api/health`.

## 6. Build and verification

```bash
# contracts
cd contracts
forge build src
FOUNDRY_PROFILE=test forge test --match-contract '^OneTest$' --match-test '^test_one_shared_composite_independent_markets'

# website
cd ../web
npm ci
npm run build

# server syntax
cd ../server
node --check index.mjs
node --check house.mjs
node --check keeper.mjs
```

The Foundry suite covers launches, pricing, fees, liquidity locking, `Door` routing, rules, fee promises, adversarial cases, and invariant/fuzz checks. The fork tests default to `https://rpc.montramarkets.xyz` and pin Elysium at block `31066855`; set `FORK_URL` to use another archive RPC.

## 7. Repository layout

```
posy/
|-- README.md                   project overview, addresses, screenshots, quick start
|-- LICENSE / NOTICE            MIT for code; brand and third-party carve-outs
|-- docs/
|   |-- PITCH.md                market example, Montra integration and fees
|   |-- COMPOSITES.md           how one-market coins use Montra composites
|   |-- HOW-IT-WORKS.md         this file
|   |-- DATA.md                 browser storage, server data and privacy
|   |-- BRAND.md                brand and media kit, credits
|   |-- brand/                  banners, marks, avatar, share card
|   |-- screens/                web screenshots (1600x900 JPG)
|   |-- media/                  film covers
|-- web/                        React/Vite site, public assets, posy.json
|-- server/                     indexer/API, house features, keeper
|-- contracts/                  Solidity source, tests, freeze manifests, vendored forge-std
```

The original internal authoring scripts (local fork tooling, one-off E2E drivers, large working art folders and renderer projects) are not part of this repository. Rendered films, captions and film source archives live in the GitHub release.
