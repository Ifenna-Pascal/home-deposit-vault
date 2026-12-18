import { useQueryClient } from '@tanstack/react-query';
import { useState, type ReactNode } from 'react';
import { useAccount, usePublicClient, useWriteContract } from 'wagmi';
import { explorer } from './config';
import { decodeError } from './errors';

export interface TxRequest {
  address: `0x${string}`;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  abi: any;
  functionName: string;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  args?: any[];
}

type State = { status: 'idle' | 'wallet' | 'mining' | 'done' | 'error'; hash?: string; error?: string };

/** simulate (so reverts decode nicely) -> wallet prompt -> wait for receipt -> refresh data. */
export function useTx(onSuccess?: () => void) {
  const { address } = useAccount();
  const publicClient = usePublicClient();
  const { writeContractAsync } = useWriteContract();
  const qc = useQueryClient();
  const [state, setState] = useState<State>({ status: 'idle' });

  async function send(req: TxRequest) {
    if (!address || !publicClient) {
      setState({ status: 'error', error: 'Connect your wallet first.' });
      return;
    }
    try {
      setState({ status: 'wallet' });
      const { request } = await publicClient.simulateContract({ ...req, account: address } as never);
      const hash = await writeContractAsync(request as never);
      setState({ status: 'mining', hash });
      const receipt = await publicClient.waitForTransactionReceipt({ hash });
      if (receipt.status !== 'success') throw new Error('Transaction failed on-chain.');
      setState({ status: 'done', hash });
      await qc.invalidateQueries();
      // The indexer trails the chain by a few blocks; refresh again shortly.
      setTimeout(() => qc.invalidateQueries(), 8000);
      onSuccess?.();
    } catch (err) {
      setState({ status: 'error', error: decodeError(err) });
    }
  }

  const busy = state.status === 'wallet' || state.status === 'mining';
  return { send, state, busy, reset: () => setState({ status: 'idle' }) };
}

export function TxStatus({ state }: { state: State }): ReactNode {
  if (state.status === 'idle') return null;
  const link = state.hash ? explorer('tx', state.hash) : null;
  const tx = link ? (
    <a href={link} target="_blank" rel="noreferrer">
      view tx
    </a>
  ) : null;
  if (state.status === 'wallet') return <p className="muted">Confirm in your wallet…</p>;
  if (state.status === 'mining') return <p className="muted">Waiting for confirmation… {tx}</p>;
  if (state.status === 'done') return <p className="ok">Done. {tx}</p>;
  return <p className="err">{state.error}</p>;
}
