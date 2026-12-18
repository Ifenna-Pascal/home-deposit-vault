import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { useAccount, usePublicClient, useWriteContract } from 'wagmi';
import { useToast } from '../components/Toast';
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

/** simulate (so reverts decode nicely) -> wallet prompt -> wait for receipt -> refresh data. Progress shows as a toast. */
export function useTx(onSuccess?: () => void, title = 'Transaction') {
  const { address } = useAccount();
  const publicClient = usePublicClient();
  const { writeContractAsync } = useWriteContract();
  const qc = useQueryClient();
  const toast = useToast();
  const [busy, setBusy] = useState(false);

  async function send(req: TxRequest) {
    if (!address || !publicClient) {
      toast.push({ kind: 'error', title: 'Connect your wallet first' });
      return;
    }
    const id = toast.push({ kind: 'pending', title, body: 'Confirm in your wallet' });
    setBusy(true);
    try {
      const { request } = await publicClient.simulateContract({ ...req, account: address } as never);
      const hash = await writeContractAsync(request as never);
      toast.update(id, { body: 'Waiting for confirmation…', href: explorer('tx', hash) });
      const receipt = await publicClient.waitForTransactionReceipt({ hash });
      if (receipt.status !== 'success') throw new Error('The transaction failed on-chain.');
      toast.update(id, { kind: 'success', title: `${title} done`, body: undefined }, 7000);
      await qc.invalidateQueries();
      // The indexer trails the chain by a few blocks; refresh again shortly.
      setTimeout(() => qc.invalidateQueries(), 8000);
      onSuccess?.();
    } catch (err) {
      toast.update(id, { kind: 'error', title: `${title} failed`, body: decodeError(err), href: null }, 10000);
    } finally {
      setBusy(false);
    }
  }

  return { send, busy };
}
