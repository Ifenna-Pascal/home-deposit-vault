import { mockUsdcAbi } from '@hdv/abis';
import { formatUnits6 } from '@hdv/shared';
import { useAccount, useReadContract } from 'wagmi';
import { contracts } from '../lib/config';
import { TxButton } from './TxButton';

/** Mock USDC has an open mint, so anyone can top up. Only useful when the deployment used MockUSDC. */
export function Faucet() {
  const { address } = useAccount();
  const { data } = useReadContract({
    address: contracts.usdc,
    abi: mockUsdcAbi,
    functionName: 'balanceOf',
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });
  if (!address) return null;
  return (
    <div className="card">
      <div className="row">
        <span>
          Your test USDC: <strong>{formatUnits6((data as bigint | undefined) ?? 0n)}</strong>
        </span>
        <TxButton
          secondary
          label="Get 1,000 test USDC"
          request={{ address: contracts.usdc, abi: mockUsdcAbi, functionName: 'mint', args: [address, 1_000_000_000n] }}
        />
      </div>
    </div>
  );
}
