import { useQuery } from '@tanstack/react-query';
import { API_URL } from './config';

export async function api<T>(path: string): Promise<T> {
  const res = await fetch(`${API_URL}${path}`);
  if (!res.ok) throw new Error(`API ${res.status}: ${(await res.json().catch(() => ({}))).error ?? res.statusText}`);
  return res.json() as Promise<T>;
}

/** Indexed data lags the chain by a few blocks, so poll gently. */
export function useApi<T>(path: string | null) {
  return useQuery({
    queryKey: ['api', path],
    queryFn: () => api<T>(path as string),
    enabled: path !== null,
    refetchInterval: 8000,
  });
}

/* ---- response types (uint256 values are decimal strings) ---- */
export interface Program {
  id: string;
  token: string;
  name: string;
  enrollmentEnd: number;
  startTime: number;
  maturityTime: number;
  installmentCount: number;
  installmentInterval: number;
  graceSeconds: number;
  earlyExitFeeBps: number;
  minTarget: string;
  maxTarget: string;
  bonusPool: string;
  fundedPrincipal: string;
  finalized: boolean;
  phase: 'enrolling' | 'saving' | 'matured';
  planCount: number;
  totalDeposited?: string;
}
export interface Plan {
  id: string;
  owner: string;
  programId: string;
  groupId: string;
  target: string;
  deposited: string;
  lastDepositAt: number;
  state: 'Active' | 'Exited' | 'Closed';
  status: string;
  expectedNow: string;
  program: Program | null;
  history?: ActivityEvent[];
}
export interface Group {
  id: string;
  name: string;
  creator: string;
  members: string[];
  invited: string[];
  isMember?: boolean;
  isInvited?: boolean;
  planIds: string[];
  plans?: Plan[];
  totalTarget?: string;
  totalDeposited?: string;
}
export interface Property {
  id: string;
  issuer: string;
  metadataURI: string;
  status: number;
  sharesAddress: string | null;
  valuations: { amount: string; date: number }[];
  shares: null | { name: string; symbol: string; totalSupply: string; offeringClosed: boolean; manager: string; paymentToken: string };
  offering: null | {
    pricePerShare: string;
    sharesRemaining: string;
    startTime: number;
    endTime: number;
    minPurchase: string;
    maxPerWallet: string;
    state: number;
  };
  rentHistory?: ActivityEvent[];
  holders?: { holder: string; balance: string }[];
}
export interface Holding {
  id: string;
  tokenId: string;
  balance: string;
  property: Property | null;
}
export interface ActivityEvent {
  id: string;
  contract: string;
  event: string;
  args: Record<string, string>;
  blockNumber: number;
  blockTimestamp: number;
  txHash: string;
}
