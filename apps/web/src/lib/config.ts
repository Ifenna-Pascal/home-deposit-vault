import type { Deployment } from '@hdv/shared';
import { base, baseSepolia, foundry, sepolia } from 'viem/chains';

const files = import.meta.glob('../../../../deployments/*.json', { eager: true, import: 'default' }) as Record<
  string,
  Deployment
>;

const name = import.meta.env.VITE_CHAIN ?? 'base-sepolia';
const entry = Object.entries(files).find(([path]) => path.endsWith(`/${name}.json`));
if (!entry) throw new Error(`deployments/${name}.json not found`);

export const deployment: Deployment = entry[1];
export const contracts = deployment.contracts as Record<keyof Deployment['contracts'], `0x${string}`>;
export const isDeployed = deployment.deployed;
export const API_URL: string = import.meta.env.VITE_API_URL ?? 'http://localhost:4000';
export const RPC_URL: string | undefined = import.meta.env.VITE_RPC_URL || undefined;
export const WC_PROJECT_ID: string | undefined = import.meta.env.VITE_WALLETCONNECT_PROJECT_ID || undefined;

export const chain = [sepolia, baseSepolia, base, foundry].find((c) => c.id === deployment.chainId) ?? baseSepolia;

export const explorer = (kind: 'tx' | 'address', value: string): string | null => {
  const base = chain.blockExplorers?.default.url;
  return base ? `${base}/${kind}/${value}` : null;
};
