#!/usr/bin/env bash
# Deploys all contracts and writes deployments/<network>.json.
#   bash scripts/deploy.sh base-sepolia     (needs .env; see .env.example and DEPLOY.md)
#   bash scripts/deploy.sh anvil            (local chain: run `anvil` in another terminal first)
set -euo pipefail
cd "$(dirname "$0")/.."

NETWORK="${1:-base-sepolia}"

if [ -f .env ]; then set -a; . ./.env; set +a; fi

case "$NETWORK" in
  base-sepolia)
    : "${BASE_SEPOLIA_RPC_URL:?Set BASE_SEPOLIA_RPC_URL in .env}"
    : "${DEPLOYER_ACCOUNT:?Set DEPLOYER_ACCOUNT in .env (a keystore made with: cast wallet import <name> --interactive)}"
    RPC="$BASE_SEPOLIA_RPC_URL"
    ACCOUNT_FLAGS=(--account "$DEPLOYER_ACCOUNT")
    ;;
  anvil)
    RPC="${ANVIL_RPC_URL:-http://127.0.0.1:8545}"
    # anvil's first account is unlocked, so no key is needed
    ACCOUNT_FLAGS=(--unlocked --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266)
    ;;
  *) echo "Unknown network: $NETWORK (use base-sepolia or anvil)"; exit 1 ;;
esac

VERIFY_FLAGS=()
if [ "$NETWORK" = "base-sepolia" ] && [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  VERIFY_FLAGS=(--verify --etherscan-api-key "$ETHERSCAN_API_KEY" --chain base-sepolia)
fi

echo "==> Building"
forge build

echo "==> Deploying to $NETWORK"
NETWORK_NAME="$NETWORK" forge script script/DeployAll.s.sol:DeployAll \
  --rpc-url "$RPC" "${ACCOUNT_FLAGS[@]}" --broadcast ${VERIFY_FLAGS[@]+"${VERIFY_FLAGS[@]}"} -vvv

echo
echo "Done. Addresses are in deployments/$NETWORK.json"
echo "Next: start the database + indexer, then the web app (see DEPLOY.md)."
