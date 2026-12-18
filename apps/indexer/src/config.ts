import 'dotenv/config';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import type { Address } from 'viem';
import type { Deployment } from '@hdv/shared';

const network = process.env.NETWORK ?? 'base-sepolia';
const deploymentFile =
  process.env.DEPLOYMENT_FILE ?? resolve(process.cwd(), '../../deployments', `${network}.json`);

const deployment = JSON.parse(readFileSync(deploymentFile, 'utf8')) as Deployment;

function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`Missing required environment variable ${name}`);
  return v;
}

export const config = {
  network,
  deployment,
  chainId: deployment.chainId,
  rpcUrl: required('RPC_URL'),
  mongoUri: required('MONGODB_URI'),
  mongoDb: process.env.MONGODB_DB ?? 'home_deposit_vault',
  port: Number(process.env.PORT ?? 4000),
  corsOrigins: (process.env.CORS_ORIGINS ?? 'http://localhost:5173').split(',').map((s) => s.trim()),
  confirmations: BigInt(process.env.CONFIRMATIONS ?? 3),
  batchSize: BigInt(process.env.BATCH_SIZE ?? 2000),
  pollIntervalMs: Number(process.env.POLL_INTERVAL_MS ?? 4000),
  addr: {
    usdc: deployment.contracts.usdc as Address,
    registry: deployment.contracts.registry as Address,
    nft: deployment.contracts.nft as Address,
    sale: deployment.contracts.sale as Address,
    factory: deployment.contracts.factory as Address,
    vault: deployment.contracts.vault as Address,
  },
};

if (!deployment.deployed) {
  throw new Error(
    `deployments/${network}.json says deployed=false. Run the deployment first (see DEPLOY.md).`,
  );
}
