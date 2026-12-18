import { erc20Abi } from 'viem';
import { savingsVaultAbi } from '@hdv/abis';
import { formatUnits6, parseUnits6 } from '@hdv/shared';
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useAccount, useReadContract } from 'wagmi';
import { type Plan, type Property } from '../lib/api';
import { contracts } from '../lib/config';
import { date } from '../lib/format';
import { Icon } from './Icon';
import { Modal } from './Modal';
import { TxButton } from './TxButton';
import { Badge, Money, Progress, Ring, statusLabel, statusTone } from './ui';

function tryParse(v: string): bigint | null {
  try {
    return v ? parseUnits6(v) : null;
  } catch {
    return null;
  }
}
const plain = (v: bigint) => formatUnits6(v).replace(/,/g, '');

type ModalKind = 'deposit' | 'exit' | 'withdraw' | 'buy' | null;

export function PlanCard({ plan, properties }: { plan: Plan; properties: Property[] }) {
  const program = plan.program!;
  const [modal, setModal] = useState<ModalKind>(null);
  const close = () => setModal(null);
  const active = plan.state === 'Active';
  const matured = Date.now() / 1000 >= program.maturityTime;
  const remaining = BigInt(plan.target) - BigInt(plan.deposited);
  const saved = BigInt(plan.deposited);
  const instalment = BigInt(plan.target) / BigInt(program.installmentCount);
  const hasOpenSale = properties.some((p) => p.offering?.state === 0);

  return (
    <article className="plan-card">
      <div className="plan-top">
        <Ring value={saved} max={BigInt(plan.target)} />
        <div className="grow">
          <h3>
            <Link to={`/app/programs/${plan.programId}`}>{program.name}</Link>
          </h3>
          <p className="muted small">
            Plan #{plan.id}
            {plan.groupId !== '0' && <> · Group #{plan.groupId}</>} · matures {date(program.maturityTime)}
          </p>
        </div>
        <Badge tone={statusTone(plan.status)}>{statusLabel(plan.status)}</Badge>
      </div>
      <Progress value={saved} max={BigInt(plan.target)} marker={BigInt(plan.expectedNow)} />
      <div className="plan-nums">
        <div><span>Saved</span><strong><Money v={plan.deposited} /></strong></div>
        <div><span>Target</span><strong><Money v={plan.target} /></strong></div>
        <div><span>Due by today</span><strong><Money v={plan.expectedNow} /></strong></div>
      </div>
      <div className="plan-actions">
        {active && !matured && remaining > 0n && <button onClick={() => setModal('deposit')}><Icon name="plus" size={16} /> Deposit</button>}
        {active && matured && <button onClick={() => setModal('withdraw')}>Withdraw</button>}
        {active && !matured && saved > 0n && hasOpenSale && <button className="secondary" onClick={() => setModal('buy')}><Icon name="building" size={16} /> Buy shares</button>}
        {active && !matured && saved > 0n && <button className="secondary ghost-danger" onClick={() => setModal('exit')}>Exit early</button>}
      </div>

      {modal === 'deposit' && <DepositModal plan={plan} remaining={remaining} instalment={instalment} onClose={close} />}
      {modal === 'exit' && <ExitModal plan={plan} onClose={close} />}
      {modal === 'withdraw' && <WithdrawModal plan={plan} onClose={close} />}
      {modal === 'buy' && <BuyModal plan={plan} properties={properties} onClose={close} />}
    </article>
  );
}

function DepositModal({ plan, remaining, instalment, onClose }: { plan: Plan; remaining: bigint; instalment: bigint; onClose: () => void }) {
  const { address } = useAccount();
  const token = plan.program!.token as `0x${string}`;
  const [amount, setAmount] = useState(plain(instalment < remaining ? instalment : remaining));
  const amt = tryParse(amount);
  const allowance = useReadContract({ address: token, abi: erc20Abi, functionName: 'allowance', args: address ? [address, contracts.vault] : undefined, query: { enabled: !!address } });
  const balance = useReadContract({ address: token, abi: erc20Abi, functionName: 'balanceOf', args: address ? [address] : undefined, query: { enabled: !!address } });
  const bal = (balance.data as bigint | undefined) ?? 0n;
  const needsApproval = amt !== null && ((allowance.data as bigint | undefined) ?? 0n) < amt;
  const tooMuch = amt !== null && amt > remaining;
  const noFunds = amt !== null && amt > bal;

  return (
    <Modal open onClose={onClose} title="Make a deposit" subtitle={`${plan.program!.name} · Plan #${plan.id}`}
      footer={
        <>
          <button className="secondary" onClick={onClose}>Cancel</button>
          {needsApproval && !tooMuch && !noFunds && (
            <TxButton label="1. Allow USDC" title="Allow USDC" request={{ address: token, abi: erc20Abi, functionName: 'approve', args: [contracts.vault, amt!] }} onSuccess={() => allowance.refetch()} />
          )}
          <TxButton label={needsApproval ? '2. Deposit' : 'Deposit'} title="Deposit" disabled={amt === null || amt === 0n || needsApproval || tooMuch || noFunds}
            request={amt ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'deposit', args: [BigInt(plan.id), amt] } : null} onSuccess={onClose} />
        </>
      }>
      <label className="field">
        Amount
        <div className="input-suffix"><input inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} /><span>USDC</span></div>
      </label>
      <div className="chips">
        <button className="chip-btn" onClick={() => setAmount(plain(instalment < remaining ? instalment : remaining))}>One instalment · {formatUnits6(instalment)}</button>
        <button className="chip-btn" onClick={() => setAmount(plain(remaining))}>Everything left · {formatUnits6(remaining)}</button>
      </div>
      <dl className="kv">
        <dt>Your wallet</dt><dd>{formatUnits6(bal)} USDC</dd>
        <dt>Left to reach target</dt><dd>{formatUnits6(remaining)} USDC</dd>
      </dl>
      {tooMuch && <p className="err">That is more than you have left to save for this plan.</p>}
      {noFunds && <p className="err">Your wallet does not hold that much. Get test USDC on the Overview page.</p>}
      {needsApproval && !tooMuch && !noFunds && <p className="muted small">First, allow the vault to take this amount. Then deposit. Your money can only come back to you.</p>}
    </Modal>
  );
}

function ExitModal({ plan, onClose }: { plan: Plan; onClose: () => void }) {
  const preview = useReadContract({ address: contracts.vault, abi: savingsVaultAbi, functionName: 'previewExitRefund', args: [BigInt(plan.id)] });
  const p = preview.data as readonly [bigint, bigint] | undefined;
  return (
    <Modal open onClose={onClose} title="Exit this plan early?" subtitle={`${plan.program!.name} · Plan #${plan.id}`} size="sm"
      footer={
        <>
          <button className="secondary" onClick={onClose}>Keep saving</button>
          <TxButton danger label="Exit and take refund" title="Exit plan" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'exitEarly', args: [BigInt(plan.id)] }} onSuccess={onClose} />
        </>
      }>
      <div className="notice warn">
        <Icon name="clock" size={16} />
        <div><strong>This ends your plan.</strong><p>An early-exit fee is taken and shared with savers who finish. You cannot rejoin this plan.</p></div>
      </div>
      <dl className="kv big">
        <dt>You get back</dt><dd>{p ? <Money v={p[0]} /> : '…'}</dd>
        <dt>Fee</dt><dd>{p ? <Money v={p[1]} /> : '…'}</dd>
      </dl>
    </Modal>
  );
}

function WithdrawModal({ plan, onClose }: { plan: Plan; onClose: () => void }) {
  const program = plan.program!;
  const preview = useReadContract({ address: contracts.vault, abi: savingsVaultAbi, functionName: 'previewMaturityPayout', args: [BigInt(plan.id)], query: { enabled: program.finalized } });
  const p = preview.data as readonly [bigint, bigint] | undefined;
  return (
    <Modal open onClose={onClose} title="Withdraw your savings" subtitle={`${program.name} · Plan #${plan.id}`} size="sm"
      footer={
        <>
          <button className="secondary" onClick={onClose}>Close</button>
          {!program.finalized && <TxButton label="1. Close the program" title="Finalize program" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'finalizeProgram', args: [BigInt(program.id)] }} />}
          <TxButton label={program.finalized ? 'Withdraw' : '2. Withdraw'} title="Withdraw" disabled={!program.finalized}
            request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'withdraw', args: [BigInt(plan.id)] }} onSuccess={onClose} />
        </>
      }>
      {!program.finalized ? (
        <p className="muted">The program has matured. Close it once (anyone can) so bonuses are fixed, then withdraw.</p>
      ) : (
        <dl className="kv big">
          <dt>Your savings</dt><dd>{p ? <Money v={p[0]} /> : '…'}</dd>
          <dt>Bonus share</dt><dd>{p ? <Money v={p[1]} /> : '…'}</dd>
        </dl>
      )}
    </Modal>
  );
}

function BuyModal({ plan, properties, onClose }: { plan: Plan; properties: Property[]; onClose: () => void }) {
  const open = properties.filter((p) => p.offering?.state === 0);
  const [propId, setPropId] = useState(open[0]?.id ?? '');
  const [shares, setShares] = useState('1');
  const prop = open.find((p) => p.id === propId);
  const n = /^\d+$/.test(shares) ? BigInt(shares) : null;
  const cost = prop?.offering && n !== null ? n * BigInt(prop.offering.pricePerShare) : null;
  const tooMuch = cost !== null && cost > BigInt(plan.deposited);
  return (
    <Modal open onClose={onClose} title="Buy property shares" subtitle="Pay from this plan. Shares go to your wallet." size="sm"
      footer={
        <>
          <button className="secondary" onClick={onClose}>Cancel</button>
          <TxButton label="Buy shares" title="Buy shares" disabled={!prop || !cost || tooMuch}
            request={prop && cost && n ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'buyShares', args: [BigInt(plan.id), contracts.sale, BigInt(prop.id), n, cost] } : null} onSuccess={onClose} />
        </>
      }>
      <label className="field">
        Property
        <select value={propId} onChange={(e) => setPropId(e.target.value)}>
          {open.map((p) => <option key={p.id} value={p.id}>#{p.id} {p.shares?.name} · {formatUnits6(p.offering!.pricePerShare)} USDC per share</option>)}
        </select>
      </label>
      <label className="field">
        Shares
        <input inputMode="numeric" value={shares} onChange={(e) => setShares(e.target.value)} />
      </label>
      <dl className="kv big">
        <dt>You pay at most</dt><dd>{cost !== null ? <Money v={cost} /> : '—'}</dd>
        <dt>Available in plan</dt><dd><Money v={plan.deposited} /></dd>
      </dl>
      {tooMuch && <p className="err">This plan does not hold enough for that many shares.</p>}
      <p className="muted small">You must be approved (KYC) to buy. The vault only pays an approved sale and never more than the maximum shown.</p>
    </Modal>
  );
}
