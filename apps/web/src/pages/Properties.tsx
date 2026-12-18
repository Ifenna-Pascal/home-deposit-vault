import { complianceRegistryAbi, propertySharesAbi, shareSaleAbi } from '@hdv/abis';
import { formatUnits6 } from '@hdv/shared';
import { useState } from 'react';
import { erc20Abi } from 'viem';
import { Link, useParams } from 'react-router-dom';
import { useAccount, useReadContract } from 'wagmi';
import { TxButton } from '../components/TxButton';
import { Addr, Badge, Loading, Money } from '../components/ui';
import { type Property, useApi } from '../lib/api';
import { contracts } from '../lib/config';
import { date, dateTime } from '../lib/format';

const latest = (p: Property) => p.valuations.at(-1)?.amount ?? '0';

export function PropertiesPage() {
  const q = useApi<Property[]>('/properties');
  return (
    <>
      <h1>Properties</h1>
      <p className="muted">Fractional shares in tokenised homes. Buying needs KYC approval; rent is paid out to holders.</p>
      <Loading q={q} />
      {q.data?.length === 0 && <p className="muted">No properties listed yet.</p>}
      <div className="grid">
        {q.data?.map((p) => (
          <Link key={p.id} to={`/properties/${p.id}`} className="card" style={{ color: 'inherit' }}>
            <h3>
              #{p.id} {p.shares?.name ?? 'Property'}{' '}
              {p.offering && <Badge tone={p.offering.state === 0 ? 'ok' : 'neutral'}>{p.offering.state === 0 ? 'open' : 'closed'}</Badge>}
            </h3>
            <dl className="kv">
              <dt>Valuation</dt>
              <dd><Money v={latest(p)} /></dd>
              {p.offering && (<><dt>Price/share</dt><dd><Money v={p.offering.pricePerShare} /></dd><dt>Left</dt><dd>{p.offering.sharesRemaining} shares</dd></>)}
            </dl>
          </Link>
        ))}
      </div>
    </>
  );
}

export function PropertyDetailPage() {
  const { id } = useParams();
  const { address } = useAccount();
  const q = useApi<Property>(`/properties/${id}`);
  const [shares, setShares] = useState('');
  const p = q.data;
  const token = p?.shares?.paymentToken as `0x${string}` | undefined;

  const approved = useReadContract({
    address: contracts.registry,
    abi: complianceRegistryAbi,
    functionName: 'isApproved',
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });
  const allowance = useReadContract({
    address: token,
    abi: erc20Abi,
    functionName: 'allowance',
    args: address ? [address, contracts.sale] : undefined,
    query: { enabled: !!address && !!token },
  });
  const pending = useReadContract({
    address: (p?.sharesAddress ?? undefined) as `0x${string}` | undefined,
    abi: propertySharesAbi,
    functionName: 'pendingRentOf',
    args: address ? [address] : undefined,
    query: { enabled: !!address && !!p?.sharesAddress },
  });
  const myShares = p?.holders?.find((h) => h.holder === address?.toLowerCase())?.balance ?? '0';

  const n = shares && /^\d+$/.test(shares) ? BigInt(shares) : null;
  const cost = p?.offering && n !== null ? n * BigInt(p.offering.pricePerShare) : null;
  const needsApproval = cost !== null && ((allowance.data as bigint | undefined) ?? 0n) < cost;
  const now = Date.now() / 1000;
  const saleLive = p?.offering && p.offering.state === 0 && now >= p.offering.startTime && now <= p.offering.endTime;

  return (
    <>
      <Loading q={q} />
      {p && (
        <>
          <h1>#{p.id} {p.shares?.name}</h1>
          <div className="card">
            <dl className="kv">
              <dt>Issuer</dt><dd><Addr a={p.issuer} /></dd>
              <dt>Valuation</dt><dd><Money v={latest(p)} /> ({p.valuations.length} on record)</dd>
              <dt>Metadata</dt><dd>{p.metadataURI}</dd>
              {p.shares && (<><dt>Total shares</dt><dd>{p.shares.totalSupply}</dd><dt>Your shares</dt><dd>{myShares}</dd></>)}
              {p.offering && (<>
                <dt>Price/share</dt><dd><Money v={p.offering.pricePerShare} /></dd>
                <dt>Remaining</dt><dd>{p.offering.sharesRemaining}</dd>
                <dt>Sale window</dt><dd>{dateTime(p.offering.startTime)} → {dateTime(p.offering.endTime)}</dd>
                <dt>Min / wallet cap</dt><dd>{p.offering.minPurchase} / {p.offering.maxPerWallet === '0' ? 'none' : p.offering.maxPerWallet}</dd>
              </>)}
            </dl>
          </div>

          {address && approved.data === false && (
            <p className="err">Your wallet is not KYC-approved, so you cannot buy yet. Ask the verifier to approve it (Admin tab shows how on testnet).</p>
          )}

          {saleLive && p.offering && token && (
            <div className="card">
              <h3>Buy shares with your wallet</h3>
              <div className="row">
                <input value={shares} onChange={(e) => setShares(e.target.value)} placeholder="Shares" style={{ width: 120 }} />
                {cost !== null && <span className="muted">Cost: <Money v={cost} /></span>}
                {needsApproval && (
                  <TxButton
                    label="1. Approve"
                    request={{ address: token, abi: erc20Abi, functionName: 'approve', args: [contracts.sale, cost!] }}
                    onSuccess={() => allowance.refetch()}
                  />
                )}
                <TxButton
                  label={needsApproval ? '2. Buy' : 'Buy'}
                  disabled={!cost || needsApproval || approved.data === false}
                  request={cost && n ? { address: contracts.sale, abi: shareSaleAbi, functionName: 'buy', args: [BigInt(p.id), n, cost] } : null}
                  onSuccess={() => setShares('')}
                />
              </div>
              <p className="muted">You can also pay from a savings plan: open My plans → “Use savings to buy property shares”.</p>
            </div>
          )}

          {p.sharesAddress && BigInt(myShares) > 0n && (
            <div className="card">
              <h3>Rent</h3>
              <div className="row">
                <span>Claimable: <strong>{formatUnits6((pending.data as bigint | undefined) ?? 0n)}</strong> USDC</span>
                <TxButton
                  label="Claim rent"
                  disabled={!pending.data}
                  request={{ address: p.sharesAddress as `0x${string}`, abi: propertySharesAbi, functionName: 'claimRent' }}
                />
              </div>
            </div>
          )}

          <h2>Valuations</h2>
          <table><tbody>{p.valuations.map((v, i) => (<tr key={i}><td>{date(v.date)}</td><td><Money v={v.amount} /></td></tr>))}</tbody></table>
          <h2>Holders</h2>
          <table><tbody>{p.holders?.map((h) => (<tr key={h.holder}><td><Addr a={h.holder} /></td><td>{h.balance} shares</td></tr>))}</tbody></table>
          <h2>Rent deposits</h2>
          {p.rentHistory?.length === 0 && <p className="muted">None yet.</p>}
          <table><tbody>{p.rentHistory?.map((r) => (<tr key={r.id}><td>{dateTime(r.blockTimestamp)}</td><td>net <Money v={r.args.net} /></td></tr>))}</tbody></table>
        </>
      )}
    </>
  );
}
