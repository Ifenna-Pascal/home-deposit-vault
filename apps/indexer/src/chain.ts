import { createPublicClient, http, type Chain } from 'viem';
import { base, baseSepolia, foundry, sepolia } from 'viem/chains';
import { config } from './config';

const chains: Record<number, Chain> = {
  [baseSepolia.id]: baseSepolia,
  [base.id]: base,
  [sepolia.id]: sepolia,
  [foundry.id]: foundry,
};

export const chain: Chain = chains[config.chainId] ?? {
  id: config.chainId,
  name: `chain-${config.chainId}`,
  nativeCurrency: { name: 'Ether', symbol: 'ETH', decimals: 18 },
  rpcUrls: { default: { http: [config.rpcUrl] } },
};

export const client = createPublicClient({
  chain,
  transport: http(config.rpcUrl, { retryCount: 4, retryDelay: 500 }),
});
