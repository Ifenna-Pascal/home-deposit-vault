# Deploying Home Deposit Vault (Base Sepolia)

Testnet only. Everything below uses mock USDC and free test ETH.

```
contracts (Foundry)  ->  deployments/base-sepolia.json  ->  indexer (Node + MongoDB)  ->  web (Vite)
```

## 0. What you need to provide

| Item | Where it goes | How to get it |
|---|---|---|
| Base Sepolia RPC URL | `.env` `BASE_SEPOLIA_RPC_URL`, indexer `RPC_URL` | `https://sepolia.base.org` works for testing. For reliability use a free Alchemy/Infura/QuickNode key. |
| Funded deployer wallet | Foundry keystore | Create a NEW wallet used only for testnet. Fund with ~0.05 test ETH from a Base Sepolia faucet. |
| MongoDB connection string | indexer `MONGODB_URI` | Local: `docker compose up -d mongo`. Hosted: free MongoDB Atlas cluster. |
| Role wallets (optional) | `.env` `OWNER`, `VERIFIER`, `APPRAISER`, ... | Default is the deployer for everything. |
| BaseScan API key (optional) | `.env` `ETHERSCAN_API_KEY` | Enables contract verification. |
| WalletConnect project id (optional) | web `VITE_WALLETCONNECT_PROJECT_ID` | cloud.walletconnect.com (free). Without it only browser wallets (MetaMask etc.) connect. |

Never paste a private key anywhere, including chat. The steps below keep it in an encrypted Foundry keystore.

## 1. Prerequisites

```bash
curl -L https://foundry.paradigm.xyz | bash && foundryup
node -v          # 20 or newer
docker -v        # only if you run MongoDB locally
cd home-deposit-vault && npm install
```

## 2. Run the tests first

```bash
forge build && forge test -vv
```

Fix anything red before deploying. (The tests were written but never executed by the assistant, so expect to iterate here.)

## 3. Deploy the contracts

```bash
# one time: store the deployer key encrypted (you type it in, it is not shown)
cast wallet import deployer --interactive

cp .env.example .env     # then edit: BASE_SEPOLIA_RPC_URL, DEPLOYER_ACCOUNT=deployer
npm run deploy:base-sepolia
```

The script deploys MockUSDC, ComplianceRegistry, PropertyNFT, ShareSale, PropertyFactory and SavingsVault, wires the roles and approvals, creates one default program, and writes `deployments/base-sepolia.json` (addresses and start block).

The default program starts in 7 days and runs 12 monthly instalments. For a quick demo set these in `.env` before deploying: `START_DAYS=0 ENROLL_DAYS=1 INSTALLMENT_DAYS=1 INSTALLMENT_COUNT=5 GRACE_DAYS=0`.

If you set `OWNER` to a different wallet, that wallet must call `acceptOwnership()` on the vault, registry, nft, sale and factory (two-step transfer). Until then the deployer stays owner.

Commit `deployments/base-sepolia.json`. It holds only public addresses.

## 4. Regenerate ABIs (only if you change a contract)

```bash
forge build && npm run abis
```

## 5. Run the indexer + API

```bash
npm run db:up                                  # local MongoDB (skip if using Atlas)
cp apps/indexer/.env.example apps/indexer/.env # set RPC_URL and MONGODB_URI
npm run dev:indexer
curl localhost:4000/health                     # lagBlocks should fall to ~0
```

It starts from the deployment's `startBlock`, waits `CONFIRMATIONS` blocks behind the head (reorg safety), and keeps a cursor in MongoDB, so restarts resume where they stopped. To rebuild from scratch, drop the database and restart.

## 6. Run the web app

```bash
cp apps/web/.env.example apps/web/.env   # VITE_API_URL=http://localhost:4000
npm run dev:web                          # http://localhost:5173
```

Try it: connect MetaMask on Base Sepolia, click "Get 1,000 test USDC", open a plan, approve and deposit. Admin tab creates programs and properties. To buy shares, approve your wallet first (Admin, KYC approval, as the verifier).

## 7. Host it

**Web on Vercel.** Import the repo with the project root at the repository root (`vercel.json` already sets the build and SPA rewrite). Set env vars `VITE_CHAIN=base-sepolia`, `VITE_API_URL=<your indexer URL>`, optional `VITE_RPC_URL`, `VITE_WALLETCONNECT_PROJECT_ID`.

**Indexer on Railway / Render / Fly.** Build from the repo root with `apps/indexer/Dockerfile` (`docker build -f apps/indexer/Dockerfile -t hdv-indexer .`). Set `RPC_URL`, `MONGODB_URI` (Atlas), `NETWORK=base-sepolia`, `CORS_ORIGINS=<your Vercel URL>`, and `PORT` if the host requires one. Run exactly ONE instance.

**MongoDB on Atlas.** Free M0 cluster, add a database user, allow the host's IP (or 0.0.0.0/0 for testing), copy the SRV string.

## Troubleshooting

- `forge script` says `fs_permissions`: already set in `foundry.toml`; run from the repo root.
- Indexer `deployed=false`: deploy first (step 3).
- RPC rejects `eth_getLogs`: lower `BATCH_SIZE` (e.g. 500).
- Web shows "Could not load data": the indexer is not running or `VITE_API_URL` / CORS is wrong.
- Deposit reverts with `EnforcedPause`: deposits are paused (Admin tab).
