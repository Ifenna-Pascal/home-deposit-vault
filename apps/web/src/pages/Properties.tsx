import { complianceRegistryAbi, propertySharesAbi, shareSaleAbi } from '@hdv/abis';
import { formatUnits6 } from '@hdv/shared';
import { useState } from 'react';
import { erc20Abi } from 'viem';
import { Link, useParams } from 'react-router-dom';
import { useAccount, useReadContract } from 'wagmi';
import { Icon } from '../components/Icon';
import { Modal } from '../components/Modal';
import { TxButton } from '../components/TxButton';
import { Addr, Badge, Empty, HomeArt, Loading, Money, PageHead, Progress } from '../components/ui';
import { type Property, useApi } from '../lib/api';
import { contracts } from '../lib/config';
import { date, dateTime } from '../lib/format';

const latest = (p: Property) => p.valuations.at(-1)?.amount ?? '0';
const soldPct = (p: Property) => (p.shares && p.offering ? BigInt(p.shares.totalSupply) : 0n);

export function PropertiesPage() {
  const q = useApi<Property[]>('/properties');
  return (
    <>
      <PageHead title="Properties" sub="Own a share of a home. Buying needs KYC approval, and rent is paid out to holders." />
      <Loading q={q} rows={3} />
      {q.data?.length === 0 && <Empty title="No properties yet" body="An approved issuer lists properties from the Admin page." />}
      <div className="grid">
        {q.data?.map((p) => (
          <Link key={p.id} to={`/app/properties/${p.id}`} className="property-card">
            <HomeArt seed={p.id} />
            <div className="pc-body">
              <div className="row between"><h3>{p.shares?.name ?? `Property #${p.id}`}</h3>{p.offering && <Badge tone={p.offering.state === 0 ? 'ok' : 'neutral'}>{p.offering.state === 0 ? 'Open' : 'Closed'}</Badge>}</div>
              <dl className="kv">
                <dt>Valuation</dt><dd><Money v={latest(p)} /></dd>
                {p.offering && <><dt>Per share</dt><dd><Money v={p.offering.pricePerShare} /></dd><dt>Shares left</dt><dd>{p.offering.sharesRemaining}</dd></>}
              </dl>
              {p.offering && soldPct(p) > 0n && <Progress value={soldPct(p) - BigInt(p.offering.sharesRemaining)} max={soldPct(p)} />}
            </div>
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
  const [buy, setBuy] = useState(false);
  const p = q.data;
  const pending = useReadContract({ address: (p?.sharesAddress ?? undefined) as `0x${string}` | undefined, abi: propertySharesAbi, functionName: 'pendingRentOf', args: address ? [address] : undefined, query: { enabled: !!address && !!p?.sharesAddress } });
  const myShares = p?.holders?.find((h) => h.holder === address?.toLowerCase())?.balance ?? '0';
  const now = Date.now() / 1000;
  const live = !!p?.offering && p.offering.state === 0 && now >= p.offering.startTime && now <= p.offering.endTime;

  return (
    <>
      <Link to="/app/properties" className="back"><Icon name="arrow" size={14} /> All properties</Link>
      <Loading q={q} />
      {p && (
        <>
          <PageHead title={p.shares?.name ?? `Property #${p.id}`} sub={`Issued by ${p.issuer.slice(0, 6)}…${p.issuer.slice(-4)}`} actions={live ? <button onClick={() => setBuy(true)}>Buy shares</button> : undefined} />
          <div className="cols">
            <section className="stack">
              <div className="panel flush"><HomeArt seed={p.id} /></div>
              <div className="panel">
                <h2>Details</h2>
                <dl className="kv spaced">
                  <dt>Latest valuation</dt><dd><Money v={latest(p)} /></dd>
                  {p.shares && <><dt>Total shares</dt><dd>{p.shares.totalSupply}</dd><dt>Your shares</dt><dd>{myShares}</dd></>}
                  {p.offering && <><dt>Price per share</dt><dd><Money v={p.offering.pricePerShare} /></dd><dt>Shares left</dt><dd>{p.offering.sharesRemaining}</dd>
                    <dt>Sale window</dt><dd>{dateTime(p.offering.startTime)} to {dateTime(p.offering.endTime)}</dd>
                    <dt>Minimum buy</dt><dd>{p.offering.minPurchase} shares</dd></>}
                </dl>
              </div>
              <div className="panel">
                <h2>Valuation history</h2>
                <ul className="plain-list">{p.valuations.map((v, i) => <li key={i}><span>{date(v.date)}</span><Money v={v.amount} /></li>)}</ul>
              </div>
            </section>
            <aside className="stack">
              {p.sharesAddress && BigInt(myShares) > 0n && (
                <div className="panel accent">
                  <h2>Your rent</h2>
                  <p className="big-num">{formatUnits6((pending.data as bigint | undefined) ?? 0n)} <small>USDC</small></p>
                  <TxButton label="Claim rent" disabled={!pending.data} request={{ address: p.sharesAddress as `0x${string}`, abi: propertySharesAbi, functionName: 'claimRent' }} />
                </div>
              )}
              <div className="panel">
                <h2>Holders</h2>
                {(p.holders?.length ?? 0) === 0 ? <p className="muted small">No holders yet.</p> : (
                  <ul className="plain-list">{p.holders?.map((h) => <li key={h.holder}><Addr a={h.holder} /><span>{h.balance} shares</span></li>)}</ul>
                )}
              </div>
              <div className="panel">
                <h2>Rent paid out</h2>
                {(p.rentHistory?.length ?? 0) === 0 ? <p className="muted small">No rent has been deposited yet.</p> : (
                  <ul className="plain-list">{p.rentHistory?.map((r) => <li key={r.id}><span>{date(r.blockTimestamp)}</span><Money v={r.args.net} /></li>)}</ul>
                )}
              </div>
            </aside>
          </div>
          {buy && <BuySharesModal p={p} onClose={() => setBuy(false)} />}
        </>
      )}
    </>
  );
}

function BuySharesModal({ p, onClose }: { p: Property; onClose: () => void }) {
  const { address } = useAccount();
  const [shares, setShares] = useState('1');
  const token = p.shares!.paymentToken as `0x${string}`;
  const approved = useReadContract({ address: contracts.registry, abi: complianceRegistryAbi, functionName: 'isApproved', args: address ? [address] : undefined, query: { enabled: !!address } });
  const allowance = useReadContract({ address: token, abi: erc20Abi, functionName: 'allowance', args: address ? [address, contracts.sale] : undefined, query: { enabled: !!address } });
  const n = /^\d+$/.test(shares) ? BigInt(shares) : null;
  const cost = n !== null ? n * BigInt(p.offering!.pricePerShare) : null;
  const needsApproval = cost !== null && ((allowance.data as bigint | undefined) ?? 0n) < cost;
  const kycOk = approved.data !== false;
  return (
    <Modal open onClose={onClose} title="Buy shares" subtitle={p.shares?.name} size="sm"
      footer={<>
        <button className="secondary" onClick={onClose}>Cancel</button>
        {needsApproval && <TxButton label="1. Allow USDC" title="Allow USDC" request={cost ? { address: token, abi: erc20Abi, functionName: 'approve', args: [contracts.sale, cost] } : null} onSuccess={() => allowance.refetch()} />}
        <TxButton label={needsApproval ? '2. Buy' : 'Buy shares'} title="Buy shares" disabled={!cost || needsApproval || !kycOk}
          request={cost && n ? { address: contracts.sale, abi: shareSaleAbi, functionName: 'buy', args: [BigInt(p.id), n, cost] } : null} onSuccess={onClose} />
      </>}>
      {!kycOk && <div className="notice bad"><Icon name="x" size={16} /><div><strong>Wallet not approved</strong><p>Buying needs KYC approval. On testnet, the verifier approves wallets from the Admin page.</p></div></div>}
      <label className="field">Shares<input inputMode="numeric" value={shares} onChange={(e) => setShares(e.target.value)} /></label>
      <dl className="kv big"><dt>Total cost</dt><dd>{cost !== null ? <Money v={cost} /> : '—'}</dd></dl>
      <p className="muted small">You can also pay from a savings plan: open My plans, then Buy shares.</p>
    </Modal>
  );
}
