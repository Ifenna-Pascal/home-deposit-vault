import { complianceRegistryAbi, propertyFactoryAbi, savingsVaultAbi, shareSaleAbi, propertySharesAbi } from '@hdv/abis';
import { parseUnits6 } from '@hdv/shared';
import { useState, type ReactNode } from 'react';
import { isAddress, zeroHash, keccak256, toBytes } from 'viem';
import { useAccount, useReadContract } from 'wagmi';
import { TxButton } from '../components/TxButton';
import { contracts } from '../lib/config';

const num = (v: string) => (/^\d+$/.test(v) ? BigInt(v) : null);
const usdc = (v: string) => {
  try {
    return v ? parseUnits6(v) : null;
  } catch {
    return null;
  }
};
const hash = (s: string) => (s ? keccak256(toBytes(s)) : zeroHash);
const ts = (v: string) => (v ? BigInt(Math.floor(new Date(v).getTime() / 1000)) : null);

function Field(props: { label: string; value: string; set: (v: string) => void; type?: string; placeholder?: string }) {
  return (
    <label>
      {props.label}
      <input type={props.type} value={props.value} onChange={(e) => props.set(e.target.value)} placeholder={props.placeholder} />
    </label>
  );
}
const Section = ({ title, hint, children }: { title: string; hint?: string; children: ReactNode }) => (
  <div className="card">
    <h3>{title}</h3>
    {hint && <p className="muted">{hint}</p>}
    {children}
  </div>
);

export function AdminPage() {
  const { address } = useAccount();
  const vaultOwner = useReadContract({ address: contracts.vault, abi: savingsVaultAbi, functionName: 'owner' });
  const isOwner = !!address && (vaultOwner.data as string | undefined)?.toLowerCase() === address.toLowerCase();

  const [tokenAddr, setTokenAddr] = useState<string>(contracts.usdc);
  const [prog, setProg] = useState({ name: 'Home Deposit 2026', enroll: '', start: '', count: '12', interval: '30', grace: '3', fee: '500', min: '100', max: '10000' });
  const [issuer, setIssuer] = useState('');
  const [wallet, setWallet] = useState('');
  const [until, setUntil] = useState('');
  const [prop, setProp] = useState({ uri: 'ipfs://example', doc: 'title-deed-v1', val: '250000', name: 'Lagos Terrace 1', symbol: 'LGT1', total: '1000', price: '250', treasury: '', manager: '', start: '', end: '', min: '1', cap: '0' });
  const [propId, setPropId] = useState('');
  const [rent, setRent] = useState({ gross: '', expenses: '0', shares: '' });
  const p = (k: keyof typeof prog) => (v: string) => setProg({ ...prog, [k]: v });
  const q = (k: keyof typeof prop) => (v: string) => setProp({ ...prop, [k]: v });

  const enroll = ts(prog.enroll);
  const start = ts(prog.start);
  const min = usdc(prog.min);
  const max = usdc(prog.max);

  return (
    <>
      <h1>Admin</h1>
      <p className="muted">
        These actions are restricted on-chain by role, so a wrong wallet just fails with an error. Vault owner:{' '}
        <code>{(vaultOwner.data as string) ?? '…'}</code> {isOwner ? '(you)' : ''}
      </p>

      <Section title="Allow payment token" hint="Programs can only use tokens on this list.">
        <div className="row">
          <input style={{ width: 380 }} value={tokenAddr} onChange={(e) => setTokenAddr(e.target.value)} />
          <TxButton label="Allow" disabled={!isAddress(tokenAddr)} request={isAddress(tokenAddr) ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'setTokenAllowed', args: [tokenAddr, true] } : null} />
        </div>
      </Section>

      <Section title="Create program (owner)" hint="Dates use your local time. Installment interval and grace are in days.">
        <form className="stack" onSubmit={(e) => e.preventDefault()}>
          <Field label="Name" value={prog.name} set={p('name')} />
          <Field label="Enrollment ends" type="datetime-local" value={prog.enroll} set={p('enroll')} />
          <Field label="Saving starts" type="datetime-local" value={prog.start} set={p('start')} />
          <Field label="Instalments" value={prog.count} set={p('count')} />
          <Field label="Interval (days)" value={prog.interval} set={p('interval')} />
          <Field label="Grace (days)" value={prog.grace} set={p('grace')} />
          <Field label="Early-exit fee (bps, 500 = 5%)" value={prog.fee} set={p('fee')} />
          <Field label="Min target (USDC)" value={prog.min} set={p('min')} />
          <Field label="Max target (USDC)" value={prog.max} set={p('max')} />
          <TxButton
            label="Create program"
            disabled={!enroll || !start || min === null || max === null || !num(prog.count) || !num(prog.interval) || !num(prog.grace) || !num(prog.fee)}
            request={
              enroll && start && min !== null && max !== null
                ? {
                    address: contracts.vault,
                    abi: savingsVaultAbi,
                    functionName: 'createProgram',
                    args: [{ token: tokenAddr, name: prog.name, enrollmentEnd: enroll, startTime: start, installmentCount: Number(prog.count), installmentInterval: Number(prog.interval) * 86400, graceSeconds: Number(prog.grace) * 86400, earlyExitFeeBps: Number(prog.fee), minTarget: min, maxTarget: max }],
                  }
                : null
            }
          />
        </form>
      </Section>

      <Section title="Pause / unpause deposits (owner)" hint="Pausing never blocks withdrawals or exits.">
        <div className="row">
          <TxButton secondary label="Pause" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'pauseDeposits' }} />
          <TxButton secondary label="Unpause" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'unpauseDeposits' }} />
        </div>
      </Section>

      <Section title="KYC approval (verifier)" hint="Testnet: approve a wallet until a date so it can buy property shares.">
        <div className="row">
          <input style={{ width: 380 }} placeholder="Wallet 0x…" value={wallet} onChange={(e) => setWallet(e.target.value)} />
          <input type="date" value={until} onChange={(e) => setUntil(e.target.value)} />
          <TxButton label="Approve" disabled={!isAddress(wallet) || !until} request={isAddress(wallet) && until ? { address: contracts.registry, abi: complianceRegistryAbi, functionName: 'setApproved', args: [wallet, ts(until)!] } : null} />
          <TxButton secondary label="Freeze" disabled={!isAddress(wallet)} request={isAddress(wallet) ? { address: contracts.registry, abi: complianceRegistryAbi, functionName: 'setFrozen', args: [wallet, true] } : null} />
        </div>
      </Section>

      <Section title="Allow a property issuer (factory owner)">
        <div className="row">
          <input style={{ width: 380 }} placeholder="Issuer wallet 0x…" value={issuer} onChange={(e) => setIssuer(e.target.value)} />
          <TxButton label="Allow issuer" disabled={!isAddress(issuer)} request={isAddress(issuer) ? { address: contracts.factory, abi: propertyFactoryAbi, functionName: 'setIssuer', args: [issuer, true] } : null} />
        </div>
      </Section>

      <Section title="Create property + share offering (issuer)" hint="Leave treasury/manager empty to use your own wallet. Price is USDC per share.">
        <form className="stack" onSubmit={(e) => e.preventDefault()}>
          <Field label="Metadata URI" value={prop.uri} set={q('uri')} />
          <Field label="Document label (hashed)" value={prop.doc} set={q('doc')} />
          <Field label="Valuation (USDC)" value={prop.val} set={q('val')} />
          <Field label="Share name" value={prop.name} set={q('name')} />
          <Field label="Symbol" value={prop.symbol} set={q('symbol')} />
          <Field label="Total shares" value={prop.total} set={q('total')} />
          <Field label="Price per share" value={prop.price} set={q('price')} />
          <Field label="Treasury" value={prop.treasury} set={q('treasury')} placeholder="0x… (default: you)" />
          <Field label="Rent manager" value={prop.manager} set={q('manager')} placeholder="0x… (default: you)" />
          <Field label="Sale starts" type="datetime-local" value={prop.start} set={q('start')} />
          <Field label="Sale ends" type="datetime-local" value={prop.end} set={q('end')} />
          <Field label="Min purchase (shares)" value={prop.min} set={q('min')} />
          <Field label="Max per wallet (0 = none)" value={prop.cap} set={q('cap')} />
          <TxButton
            label="Create property"
            disabled={!address || !ts(prop.start) || !ts(prop.end) || usdc(prop.val) === null || usdc(prop.price) === null || !num(prop.total)}
            request={
              address && ts(prop.start) && ts(prop.end) && usdc(prop.val) !== null && usdc(prop.price) !== null && num(prop.total)
                ? {
                    address: contracts.factory,
                    abi: propertyFactoryAbi,
                    functionName: 'createProperty',
                    args: [{ metadataURI: prop.uri, documentHash: hash(prop.doc), valuationAmount: usdc(prop.val)!, valuationReportHash: zeroHash, shareName: prop.name, shareSymbol: prop.symbol, totalShares: num(prop.total)!, pricePerShare: usdc(prop.price)!, paymentToken: contracts.usdc, treasury: isAddress(prop.treasury) ? prop.treasury : address, manager: isAddress(prop.manager) ? prop.manager : address, saleStart: ts(prop.start)!, saleEnd: ts(prop.end)!, minPurchase: num(prop.min) ?? 1n, maxPerWallet: num(prop.cap) ?? 0n }],
                  }
                : null
            }
          />
        </form>
      </Section>

      <Section title="Property tools" hint="Close an offering (issuer, after it ends), or deposit rent (manager). Enter the property id and its share token address.">
        <div className="row">
          <input placeholder="Property id" value={propId} onChange={(e) => setPropId(e.target.value)} style={{ width: 110 }} />
          <TxButton secondary label="Close offering" disabled={!num(propId)} request={num(propId) ? { address: contracts.sale, abi: shareSaleAbi, functionName: 'closeOffering', args: [num(propId)!] } : null} />
        </div>
        <div className="row">
          <input placeholder="Share token 0x…" value={rent.shares} onChange={(e) => setRent({ ...rent, shares: e.target.value })} style={{ width: 340 }} />
          <input placeholder="Gross rent (USDC)" value={rent.gross} onChange={(e) => setRent({ ...rent, gross: e.target.value })} />
          <input placeholder="Expenses" value={rent.expenses} onChange={(e) => setRent({ ...rent, expenses: e.target.value })} />
          <TxButton
            label="Deposit rent"
            disabled={!isAddress(rent.shares) || usdc(rent.gross) === null || usdc(rent.expenses) === null}
            request={isAddress(rent.shares) && usdc(rent.gross) !== null && usdc(rent.expenses) !== null ? { address: rent.shares, abi: propertySharesAbi, functionName: 'depositRent', args: [usdc(rent.gross)!, usdc(rent.expenses)!, zeroHash] } : null}
          />
        </div>
        <p className="muted">Before depositing rent, the manager must approve the share token address to spend the gross amount on the USDC contract.</p>
      </Section>
    </>
  );
}
