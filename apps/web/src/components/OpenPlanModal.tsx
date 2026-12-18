import { savingsVaultAbi } from '@hdv/abis';
import { formatUnits6, parseUnits6 } from '@hdv/shared';
import { useState } from 'react';
import { useAccount } from 'wagmi';
import { type Group, type Program, useApi } from '../lib/api';
import { contracts } from '../lib/config';
import { Modal } from './Modal';
import { TxButton } from './TxButton';
import { Money } from './ui';

export function OpenPlanModal({ program, onClose }: { program: Program; onClose: () => void }) {
  const { address } = useAccount();
  const groups = useApi<Group[]>(address ? `/users/${address}/groups` : null);
  const min = BigInt(program.minTarget);
  const max = BigInt(program.maxTarget);
  const [target, setTarget] = useState(formatUnits6(min).replace(/,/g, ''));
  const [groupId, setGroupId] = useState('0');
  let parsed: bigint | null = null;
  try { parsed = target ? parseUnits6(target) : null; } catch { parsed = null; }
  const bad = parsed === null || parsed < min || parsed > max;
  const per = parsed && !bad ? parsed / BigInt(program.installmentCount) : null;
  const sliderVal = parsed !== null ? Number(parsed / 1_000_000n) : Number(min / 1_000_000n);

  return (
    <Modal open onClose={onClose} title="Open a plan" subtitle={program.name}
      footer={
        <>
          <button className="secondary" onClick={onClose}>Cancel</button>
          <TxButton label="Open plan" disabled={bad} request={parsed === null || bad ? null : { address: contracts.vault, abi: savingsVaultAbi, functionName: 'openPlan', args: [BigInt(program.id), parsed, BigInt(groupId)] }} onSuccess={onClose} />
        </>
      }>
      <label className="field">
        How much do you want to save in total?
        <div className="input-suffix"><input inputMode="decimal" value={target} onChange={(e) => setTarget(e.target.value)} /><span>USDC</span></div>
      </label>
      <input type="range" className="range" min={Number(min / 1_000_000n)} max={Number(max / 1_000_000n)} step={50} value={Math.min(Math.max(sliderVal, Number(min / 1_000_000n)), Number(max / 1_000_000n))} onChange={(e) => setTarget(e.target.value)} />
      {parsed !== null && bad && <p className="err">Choose between {formatUnits6(min)} and {formatUnits6(max)} USDC.</p>}
      <dl className="kv big">
        <dt>About per instalment</dt><dd>{per !== null ? <Money v={per} /> : '—'}</dd>
        <dt>Instalments</dt><dd>{program.installmentCount}</dd>
      </dl>
      <label className="field">
        Save with a group (optional)
        <select value={groupId} onChange={(e) => setGroupId(e.target.value)}>
          <option value="0">Just me</option>
          {groups.data?.filter((g) => g.isMember).map((g) => <option key={g.id} value={g.id}>#{g.id} {g.name}</option>)}
        </select>
      </label>
      <p className="muted small">Opening a plan only records your goal. No money moves until you deposit.</p>
    </Modal>
  );
}
