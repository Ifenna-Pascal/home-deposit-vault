# Home Deposit Vault

> **Testnet only. Unaudited. No returns guaranteed.** Property share tokens are likely regulated securities.
> Do not use with real money until a lawyer and an independent security review say otherwise.

A savings app: commit to a goal, quitting early costs a fee that goes to the people who stayed, and at the end
you withdraw — or spend your savings on shares in a rented property.

## Contracts

| Contract | Stage | Purpose |
|---|---|---|
| `src/SavingsVault.sol` | 1 + 3 | Programs, plans, groups, deposits, early exit, bonus pool, withdrawals, `buyShares` |
| `src/libraries/ScheduleLib.sol` | 1 | Pure installment math (`planStatus`, `expectedByNow`) |
| `src/compliance/ComplianceRegistry.sol` | 2 | Approved-wallet list (stand-in for ID checks) |
| `src/property/PropertyNFT.sol` | 2 | One NFT per property: the **record**, not the ownership. Transfers locked. |
| `src/property/PropertyShares.sol` | 2 | 0-decimal shares of one property, restricted transfers, rent payouts |
| `src/property/ShareSale.sol` | 2 | Sells shares; payments go **straight to the treasury** (never held) |
| `src/property/PropertyFactory.sol` | 2 | One call: NFT + share token + offering |

## Golden rule

Money in the vault can only go back to the person who deposited it — or be spent on shares in an approved
sale, and only when that same person signs the transaction. No admin function can move user principal.

## Commands

```bash
forge build
forge test -vv
forge coverage
anvil                                   # local chain, in another terminal
forge script script/DeploySavingsVault.s.sol --rpc-url http://127.0.0.1:8545 --account <name> --broadcast
forge script script/DeployProperty.s.sol     --rpc-url http://127.0.0.1:8545 --account <name> --broadcast
```
Never use a raw private key: create one with `cast wallet import <name> --interactive`.

## Design decisions

- **Schedule is advisory.** Missing an installment only changes status to `Late`. You need to be fully funded
  at maturity to earn a bonus.
- **Bonus:** fees from early exits, split at maturity among plans that are fully funded and never exited,
  pro rata to target. Rounds down; dust (< 1 unit per stayer) stays in the vault.
- **Stranded bonus:** if no plan qualifies, the owner may call `sweepUnclaimedBonus`. It only works after
  finalize **and** when no funded plan exists, and it can only move fee money, never principal.
- **Groups:** up to 5 members; money stays per person. **Group members' plan statuses are public by design**
  (accountability).
- **Rent rounding:** the division remainder is carried into the next deposit, so no rent is lost over time.
- **Property NFT transfers are locked** — the NFT stays with the issuer as the official record.

## Threat model (what each party can do)

| Party | Can | Cannot |
|---|---|---|
| Vault owner | Create programs, allow tokens, pause **deposits**, approve sale contracts, sweep a stranded bonus | Move principal, change a plan/program, pause exits or withdrawals |
| User | Open, deposit, exit, withdraw, buy shares | Touch another user's plan |
| Malicious user | Grief only themselves (fees) | Withdraw twice, exceed target, drain pool (see invariant tests) |
| Approved sale contract | **The vault's one trust point.** Receives an allowance of exactly `maxCost` during `buyShares` | Take more than `cost` — the vault checks its balance delta and reverts (`SaleMisbehaved`) |
| Share token owner | Pause share transfers, `forceTransfer` (lost wallet / court order) | Block `claimRent`, take credited rent |
| Verifier | Approve / remove / freeze wallets | Mint shares or move funds |
| Issuer / manager | List properties, close offerings, deposit rent (expenses paid to manager) | Take user savings or shares |
| Malicious token | — | Only owner-approved plain ERC-20s are allowed; fee-on-transfer/rebasing tokens are **not supported** |

**Recommended before any mainnet use:** multisig owner, a timelock on `setApprovedSale`, Slither, a professional audit.

## Legacy

Old files (`Realty.sol`, `RealtyNFTT.sol`, `RealtyVault.sol`, `Vault.sol`) contain known bugs. Do not import from them.
