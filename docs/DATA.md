# Data and privacy

**No account, no email, no analytics SDK, no API key.** Browsing Posy needs no wallet. A wallet is connected only when the visitor chooses to launch or trade, and every transaction is signed in the visitor's own wallet.

## What the browser reads and stores

- **Public data only.** The frontend reads Elysium RPC, Montra's public API and Posy's own public `/api/*` endpoints. No private key, seed phrase or password is ever sent to the browser.
- **Wallet connection.** Wallet discovery uses EIP-6963. The wallet provider is asked for accounts and signatures only when the visitor presses a button. The site does not hold keys and cannot sign for the visitor.
- **Local storage.** The browser keeps small interface state: the chosen day/night theme, the connected wallet's identifier, a launch draft, flower-colour cache, and progress through the owner-only deploy pages. There are no advertising cookies.
- **Signatures.** Admin panel login and creator page edits use a wallet signature. Logging in to the admin panel creates a server-side session token; it does not grant access to funds.

## What the Posy server stores

`server/index.mjs` indexes public chain activity into a SQLite database:

- launches: transaction hash, block, time, creator address, coin and composite addresses, pool identifiers, metadata URI and creator/launch records;
- swaps and liquidity events: pool, time, amounts, price, trader address, fees;
- derived balances, historical price snapshots and event rows needed to serve pages;
- fee-promise, staking, takeover, report and profile records for the `Steward` features.

Coin images and descriptions uploaded at launch are stored by the operator (for example under `server/kept`) and served publicly by `/api/keep`. They are pointed to by the coin's metadata for good, so the operator backs that folder up. Do not upload private or personal information as a coin image or description.

`server/house.mjs` also keeps:

- **Visitor counts that do not identify anyone.** A daily salt is generated, used to hash a request's IP address and user-agent into a short value, and discarded at the next UTC day. Only aggregate counts are kept. There are no visitor cookies and no cross-site tracking.
- **Admin panel sessions.** Short-lived session tokens for wallets listed as admins, the platform address or the judge, plus an audit log of panel actions.
- **Reports and profiles.** Public reports submitted about coins and page edits signed by a coin's lead.

## What is never in this repository

- Wallet private keys, seed phrases, keeper keys, SSH keys, server credentials or `.env` secrets.
- Production database files, server backups, uploaded user images or logs.

The keeper is a separate process (`server/keeper.mjs`) that runs from the operator's server with a dedicated low-balance wallet via `KEEPER_KEY_FILE`. It calls only functions that are permissionless and cannot take funds. The server indexer holds no key and signs nothing.

## Public by nature

Elysium is a public blockchain. Wallet addresses, trades, token balances, contract interactions and any metadata written on-chain are public permanently. Posy cannot delete on-chain data. Off-chain images and profile text may be changed by the coin's lead where the interface supports it, but earlier copies may remain in caches or archives.

## Third parties

- **Montra:** public API and contracts; token names, logos, prices and composite recipes belong to Montra and their respective owners.
- **Elysium RPC providers:** the site uses `rpc.montramarkets.xyz` with a fallback to `rpc.elysium.kinetiq.xyz`.
- **Wallets:** your wallet provider sees requests to connect and sign, under its own privacy policy.
- **Hosting / reverse proxy:** the public deployment is hosted behind a standard web server; ordinary access logs may be kept by the hosting operator for security and operations.

Questions or removal requests for off-chain pages can be sent through the [@PosyXYZ](https://x.com/PosyXYZ) account. On-chain data cannot be removed.
