import { complianceRegistryAbi, propertyFactoryAbi, propertySharesAbi, savingsVaultAbi, shareSaleAbi } from '@hdv/abis';
import { parseUnits6 } from '@hdv/shared';
import { useState, type ReactNode } from 'react';
import { isAddress, keccak256, toBytes, zeroHash } from 'viem';
import { useAccount, useReadContract } from 'wagmi';
import { Modal } from '../components/Modal';
import { TxButton } from '../components/TxButton';
import { PageHead } from '../components/ui';
import { contracts } from '../lib/config';

const num = (v: string) => (/^\d+$/.test(v) ? BigInt(v) : null);
const usdc = (v: string) => { try { return v ? parseUnits6(v) : null; } catch { return null; } };
const hash = (s: string) => (s ? keccak256(toBytes(s)) : zeroHash);
const ts = (v: string) => (v ? BigInt(Math.floor(new Date(v).getTime() / 1000)) : null);

function Field(props: { label: string; value: string; set: (v: string) => void; type?: string; placeholder?: string }) {
  return <label className="field">{props.label}<input type={props.type} value={props.value} onChange={(e) => props.set(e.target.value)} placeholder={props.placeholder} /></label>;
}
const Card = ({ title, hint, children, action }: { title: string; hint?: string; children?: ReactNode; action?: ReactNode }) => (
  <div className="panel"><div className="row between"><div><h3>{title}</h3>{hint && <p className="muted small">{hint}</p>}</div>{action}</div>{children}</div>
);

type Tab = 'programs' | 'kyc' | 'properties';

export function AdminPage() {
  const { address } = useAccount();
  const [tab, setTab] = useState<Tab>('programs');
  const owner = useReadContract({ address: contracts.vault, abi: savingsVaultAbi, functionName: 'owner' });
  const isOwner = !!address && (owner.data as string | undefined)?.toLowerCase() === address.toLowerCase();

  return (
    <>
      <PageHead title="Admin" sub={isOwner ? 'You are the owner of the vault.' : 'Actions are limited by role on-chain. A wrong wallet just gets an error.'} />
      <div className="tabs" role="tablist">
        {([['programs', 'Programs'], ['kyc', 'Approvals'], ['properties', 'Properties']] as [Tab, string][]).map(([k, l]) => (
          <button key={k} role="tab" aria-selected={tab === k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>{l}</button>
        ))}
      </div>
      {tab === 'programs' && <ProgramsTab />}
      {tab === 'kyc' && <KycTab />}
      {tab === 'properties' && <PropertiesTab />}
    </>
  );
}

function ProgramsTab() {
  const [open, setOpen] = useState(false);
  const [tokenAddr, setTokenAddr] = useState<string>(contracts.usdc);
  const [p, setP] = useState({ name: 'Home Deposit 2026', enroll: '', start: '', count: '12', interval: '30', grace: '3', fee: '500', min: '100', max: '10000' });
  const set = (k: keyof typeof p) => (v: string) => setP({ ...p, [k]: v });
  const enroll = ts(p.enroll), start = ts(p.start), min = usdc(p.min), max = usdc(p.max);
  const ok = !!enroll && !!start && min !== null && max !== null && !!num(p.count) && !!num(p.interval) && !!num(p.grace) && !!num(p.fee);
  return (
    <div className="grid">
      <Card title="Create a program" hint="A saving schedule people can join." action={<button onClick={() => setOpen(true)}>New program</button>} />
      <Card title="Allowed payment token" hint="Programs can only use tokens on this list.">
        <div className="row gap wrap"><input className="grow" value={tokenAddr} onChange={(e) => setTokenAddr(e.target.value)} />
          <TxButton label="Allow" disabled={!isAddress(tokenAddr)} request={isAddress(tokenAddr) ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'setTokenAllowed', args: [tokenAddr, true] } : null} /></div>
      </Card>
      <Card title="Deposits" hint="Pausing stops new deposits only. Exits and withdrawals always work.">
        <div className="row gap"><TxButton secondary label="Pause" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'pauseDeposits' }} />
          <TxButton secondary label="Resume" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'unpauseDeposits' }} /></div>
      </Card>
      <Modal open={open} onClose={() => setOpen(false)} title="Create a program" subtitle="Dates use your local time." size="lg"
        footer={<><button className="secondary" onClick={() => setOpen(false)}>Cancel</button>
          <TxButton label="Create program" disabled={!ok} onSuccess={() => setOpen(false)}
            request={ok ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'createProgram', args: [{ token: tokenAddr, name: p.name, enrollmentEnd: enroll!, startTime: start!, installmentCount: Number(p.count), installmentInterval: Number(p.interval) * 86400, graceSeconds: Number(p.grace) * 86400, earlyExitFeeBps: Number(p.fee), minTarget: min!, maxTarget: max! }] } : null} /></>}>
        <div className="form-grid">
          <Field label="Name" value={p.name} set={set('name')} />
          <Field label="Enrollment ends" type="datetime-local" value={p.enroll} set={set('enroll')} />
          <Field label="Saving starts" type="datetime-local" value={p.start} set={set('start')} />
          <Field label="Instalments" value={p.count} set={set('count')} />
          <Field label="Days between instalments" value={p.interval} set={set('interval')} />
          <Field label="Grace days" value={p.grace} set={set('grace')} />
          <Field label="Early exit fee (500 = 5%)" value={p.fee} set={set('fee')} />
          <Field label="Smallest goal (USDC)" value={p.min} set={set('min')} />
          <Field label="Largest goal (USDC)" value={p.max} set={set('max')} />
        </div>
      </Modal>
    </div>
  );
}

function KycTab() {
  const [wallet, setWallet] = useState('');
  const [until, setUntil] = useState('');
  const [issuer, setIssuer] = useState('');
  return (
    <div className="grid">
      <Card title="Approve a wallet (verifier)" hint="Approved wallets can buy property shares until the date you choose.">
        <div className="stack">
          <input value={wallet} onChange={(e) => setWallet(e.target.value)} placeholder="Wallet 0x…" />
          <input type="date" value={until} onChange={(e) => setUntil(e.target.value)} />
          <div className="row gap">
            <TxButton label="Approve" disabled={!isAddress(wallet) || !until} request={isAddress(wallet) && until ? { address: contracts.registry, abi: complianceRegistryAbi, functionName: 'setApproved', args: [wallet, ts(until)!] } : null} />
            <TxButton secondary label="Freeze" disabled={!isAddress(wallet)} request={isAddress(wallet) ? { address: contracts.registry, abi: complianceRegistryAbi, functionName: 'setFrozen', args: [wallet, true] } : null} />
          </div>
        </div>
      </Card>
      <Card title="Allow a property issuer" hint="Only allowed issuers can list properties.">
        <div className="row gap wrap"><input className="grow" value={issuer} onChange={(e) => setIssuer(e.target.value)} placeholder="Issuer wallet 0x…" />
          <TxButton label="Allow" disabled={!isAddress(issuer)} request={isAddress(issuer) ? { address: contracts.factory, abi: propertyFactoryAbi, functionName: 'setIssuer', args: [issuer, true] } : null} /></div>
      </Card>
    </div>
  );
}

function PropertiesTab() {
  const { address } = useAccount();
  const [open, setOpen] = useState(false);
  const [pr, setPr] = useState({ uri: 'ipfs://example', doc: 'title-deed-v1', val: '250000', name: 'Lagos Terrace 1', symbol: 'LGT1', total: '1000', price: '250', treasury: '', manager: '', start: '', end: '', min: '1', cap: '0' });
  const set = (k: keyof typeof pr) => (v: string) => setPr({ ...pr, [k]: v });
  const [propId, setPropId] = useState('');
  const [rent, setRent] = useState({ gross: '', expenses: '0', shares: '' });
  const ok = !!address && !!ts(pr.start) && !!ts(pr.end) && usdc(pr.val) !== null && usdc(pr.price) !== null && !!num(pr.total);
  return (
    <div className="grid">
      <Card title="List a property" hint="Creates the property record, its shares and the sale in one go." action={<button onClick={() => setOpen(true)}>New property</button>} />
      <Card title="Close a sale" hint="The issuer can close an offering once it ends.">
        <div className="row gap"><input value={propId} onChange={(e) => setPropId(e.target.value)} placeholder="Property id" />
          <TxButton secondary label="Close sale" disabled={!num(propId)} request={num(propId) ? { address: contracts.sale, abi: shareSaleAbi, functionName: 'closeOffering', args: [num(propId)!] } : null} /></div>
      </Card>
      <Card title="Deposit rent" hint="Manager only. First allow the share token to spend the gross amount on the USDC contract.">
        <div className="stack">
          <input value={rent.shares} onChange={(e) => setRent({ ...rent, shares: e.target.value })} placeholder="Share token address 0x…" />
          <div className="row gap"><input value={rent.gross} onChange={(e) => setRent({ ...rent, gross: e.target.value })} placeholder="Gross rent (USDC)" /><input value={rent.expenses} onChange={(e) => setRent({ ...rent, expenses: e.target.value })} placeholder="Expenses" /></div>
          <TxButton label="Deposit rent" disabled={!isAddress(rent.shares) || usdc(rent.gross) === null || usdc(rent.expenses) === null}
            request={isAddress(rent.shares) && usdc(rent.gross) !== null && usdc(rent.expenses) !== null ? { address: rent.shares, abi: propertySharesAbi, functionName: 'depositRent', args: [usdc(rent.gross)!, usdc(rent.expenses)!, zeroHash] } : null} />
        </div>
      </Card>
      <Modal open={open} onClose={() => setOpen(false)} title="List a property" subtitle="Leave treasury and manager empty to use your own wallet." size="lg"
        footer={<><button className="secondary" onClick={() => setOpen(false)}>Cancel</button>
          <TxButton label="Create property" disabled={!ok} onSuccess={() => setOpen(false)}
            request={ok ? { address: contracts.factory, abi: propertyFactoryAbi, functionName: 'createProperty', args: [{ metadataURI: pr.uri, documentHash: hash(pr.doc), valuationAmount: usdc(pr.val)!, valuationReportHash: zeroHash, shareName: pr.name, shareSymbol: pr.symbol, totalShares: num(pr.total)!, pricePerShare: usdc(pr.price)!, paymentToken: contracts.usdc, treasury: isAddress(pr.treasury) ? pr.treasury : address, manager: isAddress(pr.manager) ? pr.manager : address, saleStart: ts(pr.start)!, saleEnd: ts(pr.end)!, minPurchase: num(pr.min) ?? 1n, maxPerWallet: num(pr.cap) ?? 0n }] } : null} /></>}>
        <div className="form-grid">
          <Field label="Metadata link" value={pr.uri} set={set('uri')} />
          <Field label="Document label (hashed)" value={pr.doc} set={set('doc')} />
          <Field label="Valuation (USDC)" value={pr.val} set={set('val')} />
          <Field label="Share name" value={pr.name} set={set('name')} />
          <Field label="Symbol" value={pr.symbol} set={set('symbol')} />
          <Field label="Total shares" value={pr.total} set={set('total')} />
          <Field label="Price per share (USDC)" value={pr.price} set={set('price')} />
          <Field label="Treasury" value={pr.treasury} set={set('treasury')} placeholder="Default: you" />
          <Field label="Rent manager" value={pr.manager} set={set('manager')} placeholder="Default: you" />
          <Field label="Sale starts" type="datetime-local" value={pr.start} set={set('start')} />
          <Field label="Sale ends" type="datetime-local" value={pr.end} set={set('end')} />
          <Field label="Smallest purchase (shares)" value={pr.min} set={set('min')} />
          <Field label="Max per wallet (0 = no cap)" value={pr.cap} set={set('cap')} />
        </div>
      </Modal>
    </div>
  );
}
