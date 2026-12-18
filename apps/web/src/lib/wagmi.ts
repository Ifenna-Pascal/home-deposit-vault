import { createConfig, http } from 'wagmi';
import { injected, walletConnect } from 'wagmi/connectors';
import { chain, RPC_URL, WC_PROJECT_ID } from './config';

export const wagmiConfig = createConfig({
  chains: [chain],
  connectors: [injected(), ...(WC_PROJECT_ID ? [walletConnect({ projectId: WC_PROJECT_ID })] : [])],
  transports: { [chain.id]: http(RPC_URL) } as Record<number, ReturnType<typeof http>>,
});
