import { erc20Abi } from 'viem';
import { savingsVaultAbi } from '@hdv/abis';
import { formatUnits6, parseUnits6 } from '@hdv/shared';
import { useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { useAccount, useReadContract } from 'wagmi';
import { Faucet } from '../components/Faucet';
import { TxButton } from '../components/TxButton';
import { Badge, Loading, Money, Progress, statusTone } from '../components/ui';
import { type Plan, type Property, useApi } from '../lib/api';
import { contracts } from '../lib/config';
import { date } from '../lib/format';

function tryParse(v: string): bigint | null {
  try {
    return v ? parseUnits6(v) : null;
  } catch {
    return null;
  }
}

function PlanCard({ plan, properties }: { plan: Plan; properties: Property[] }) {
  const { address } = useAccount();
  const program = plan.program!;
  const token = program.token as `0x${string}`;
  const [amount, setAmount] = useState('');
  const [propId, setPropId] = useState('');
  const [shares, setShares] = useState('');
  const amt = tryParse(amount);
  const remaining = BigInt(plan.target) - BigInt(plan.deposited);
  const active = plan.state === 'Active';
  const matured = Date.now() / 1000 >= program.maturityTime;

  const allowance = useReadContract({
    address: token,
    abi: erc20Abi,
    functionName: 'allowance',
    args: address ? [address, contracts.vault] : undefined,
    query: { enabled: !!address },
  });
  const exitPreview = useReadContract({
    address: contracts.vault,
    abi: savingsVaultAbi,
    functionName: 'previewExitRefund',
    args: [BigInt(plan.id)],
    query: { enabled: active },
  });
  const payoutPreview = useReadContract({
    address: contracts.vault,
    abi: savingsVaultAbi,
    functionName: 'previewMaturityPayout',
    args: [BigInt(plan.id)],
    query: { enabled: active && matured && program.finalized },
  });

  const needsApproval = amt !== null && ((allowance.data as bigint | undefined) ?? 0n) < amt;
  const prop = properties.find((p) => p.id === propId);
  const shareCount = shares && /^\d+$/.test(shares) ? BigInt(shares) : null;
  const cost = prop?.offering && shareCount !== null ? shareCount * BigInt(prop.offering.pricePerShare) : null;
  const exit = exitPreview.data as readonly [bigint, bigint] | undefined;
  const payout = payoutPreview.data as readonly [bigint, bigint] | undefined;

  return (
    <div className="card">
      <h3>
        Plan #{plan.id} · <Link to={`/programs/${plan.programId}`}>{program.name}</Link>{' '}
        <Badge tone={statusTone(plan.status)}>{plan.status}</Badge>
        {plan.groupId !== '0' && <> <Badge>group #{plan.groupId}</Badge></>}
      </h3>
      <Progress value={BigInt(plan.deposited)} max={BigInt(plan.target)} marker={BigInt(plan.expectedNow)} />
      <p>
        <Money v={plan.deposited} /> of <Money v={plan.target} /> · should be at <Money v={plan.expectedNow} /> today · matures{' '}
        {date(program.maturityTime)}
      </p>

      {active && !matured && remaining > 0n && (
        <div className="row">
          <input value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="Amount (USDC)" />
          {needsApproval ? (
            <TxButton
              label="1. Approve USDC"
              request={{ address: token, abi: erc20Abi, functionName: 'approve', args: [contracts.vault, amt!] }}
              onSuccess={() => allowance.refetch()}
            />
          ) : null}
          <TxButton
            label={needsApproval ? '2. Deposit' : 'Deposit'}
            disabled={amt === null || needsApproval || amt > remaining}
            request={amt === null ? null : { address: contracts.vault, abi: savingsVaultAbi, functionName: 'deposit', args: [BigInt(plan.id), amt] }}
            onSuccess={() => setAmount('')}
          />
          <button className="secondary" onClick={() => setAmount(formatUnits6(remaining).replace(/,/g, ''))}>
            Max
          </button>
        </div>
      )}

      {active && !matured && BigInt(plan.deposited) > 0n && (
        <div className="row">
          <TxButton
            secondary
            label="Exit early"
            request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'exitEarly', args: [BigInt(plan.id)] }}
          />
          {exit && (
            <span className="muted">
              You would get back <Money v={exit[0]} /> (fee <Money v={exit[1]} />).
            </span>
          )}
        </div>
      )}

      {active && matured && (
        <div className="row">
          {!program.finalized && (
            <TxButton
              label="1. Finalize program"
              request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'finalizeProgram', args: [BigInt(program.id)] }}
            />
          )}
          <TxButton
            label={program.finalized ? 'Withdraw' : '2. Withdraw'}
            disabled={!program.finalized}
            request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'withdraw', args: [BigInt(plan.id)] }}
          />
          {payout && (
            <span className="muted">
              Payout: <Money v={payout[0]} /> + bonus <Money v={payout[1]} />
            </span>
          )}
        </div>
      )}

      {active && BigInt(plan.deposited) > 0n && properties.some((p) => p.offering?.state === 0) && (
        <details>
          <summary>Use savings to buy property shares</summary>
          <p className="muted">
            Spends from this plan and the shares go to your wallet. You must be KYC-approved. The vault only pays an approved
            sale, and never more than the max you set.
          </p>
          <div className="row">
            <select value={propId} onChange={(e) => setPropId(e.target.value)}>
              <option value="">Choose property…</option>
              {properties
                .filter((p) => p.offering?.state === 0)
                .map((p) => (
                  <option key={p.id} value={p.id}>
                    #{p.id} {p.shares?.name} ({formatUnits6(p.offering!.pricePerShare)}/share)
                  </option>
                ))}
            </select>
            <input value={shares} onChange={(e) => setShares(e.target.value)} placeholder="Shares" style={{ width: 100 }} />
            {cost !== null && <span className="muted">≈ <Money v={cost} /></span>}
            <TxButton
              label="Buy shares"
              disabled={!prop || cost === null || cost === 0n || cost > BigInt(plan.deposited)}
              request={
                prop && cost
                  ? {
                      address: contracts.vault,
                      abi: savingsVaultAbi,
                      functionName: 'buyShares',
                      args: [BigInt(plan.id), contracts.sale, BigInt(prop.id), shareCount!, cost],
                    }
                  : null
              }
            />
          </div>
        </details>
      )}
    </div>
  );
}

export function MyPlansPage() {
  const { address } = useAccount();
  const plans = useApi<Plan[]>(address ? `/users/${address}/plans` : null);
  const props = useApi<Property[]>('/properties');
  const sorted = useMemo(() => plans.data ?? [], [plans.data]);

  if (!address) return <><h1>My plans</h1><p>Connect your wallet to see your plans.</p></>;
  return (
    <>
      <h1>My plans</h1>
      <Faucet />
      <Loading q={plans} />
      {sorted.length === 0 && !plans.isLoading && (
        <p className="muted">
          You have no plans yet. <Link to="/">Pick a program</Link> to start.
        </p>
      )}
      {sorted.filter((p) => p.program).map((p) => (
        <PlanCard key={p.id} plan={p} properties={props.data ?? []} />
      ))}
    </>
  );
}
