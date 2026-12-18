import { savingsVaultAbi } from '@hdv/abis';
import { formatUnits6, parseUnits6 } from '@hdv/shared';
import { useMemo, useState } from 'react';
import { useParams } from 'react-router-dom';
import { useAccount } from 'wagmi';
import { TxButton } from '../components/TxButton';
import { Badge, Loading, Money, statusTone } from '../components/ui';
import { type Group, type Program, useApi } from '../lib/api';
import { bpsPct, dateTime, days } from '../lib/format';
import { contracts } from '../lib/config';

export function ProgramDetailPage() {
  const { id } = useParams();
  const { address } = useAccount();
  const q = useApi<Program>(`/programs/${id}`);
  const groups = useApi<Group[]>(address ? `/users/${address}/groups` : null);
  const [target, setTarget] = useState('');
  const [groupId, setGroupId] = useState('0');
  const p = q.data;

  const parsed = useMemo(() => {
    try {
      return target ? parseUnits6(target) : null;
    } catch {
      return null;
    }
  }, [target]);

  const outOfRange = p && parsed !== null && (parsed < BigInt(p.minTarget) || parsed > BigInt(p.maxTarget));

  return (
    <>
      <Loading q={q} />
      {p && (
        <>
          <h1>
            {p.name} <Badge tone={statusTone(p.phase)}>{p.phase}</Badge>
          </h1>
          <div className="card">
            <dl className="kv">
              <dt>Enrollment closes</dt>
              <dd>{dateTime(p.enrollmentEnd)}</dd>
              <dt>Saving starts</dt>
              <dd>{dateTime(p.startTime)}</dd>
              <dt>Matures</dt>
              <dd>{dateTime(p.maturityTime)}</dd>
              <dt>Schedule</dt>
              <dd>
                {p.installmentCount} instalments, one every {days(p.installmentInterval)} (grace {days(p.graceSeconds)})
              </dd>
              <dt>Target range</dt>
              <dd>
                <Money v={p.minTarget} /> – <Money v={p.maxTarget} />
              </dd>
              <dt>Early-exit fee</dt>
              <dd>{bpsPct(p.earlyExitFeeBps)} (goes to the bonus pool for savers who finish)</dd>
              <dt>Bonus pool</dt>
              <dd>
                <Money v={p.bonusPool} />
              </dd>
              <dt>Savers</dt>
              <dd>{p.planCount}</dd>
            </dl>
          </div>

          <h2>Open a plan</h2>
          {p.phase !== 'enrolling' ? (
            <p className="muted">Enrollment has closed for this program.</p>
          ) : (
            <div className="card">
              <p className="muted">
                Opening a plan only records your target. No money moves until you make a deposit. Your deposits can only come
                back to you (or buy property shares you choose).
              </p>
              <form className="stack" onSubmit={(e) => e.preventDefault()}>
                <label>
                  Target (USDC)
                  <input value={target} onChange={(e) => setTarget(e.target.value)} placeholder={formatUnits6(p.minTarget)} />
                </label>
                <label>
                  Group (optional)
                  <select value={groupId} onChange={(e) => setGroupId(e.target.value)}>
                    <option value="0">No group</option>
                    {groups.data
                      ?.filter((g) => g.isMember)
                      .map((g) => (
                        <option key={g.id} value={g.id}>
                          #{g.id} {g.name}
                        </option>
                      ))}
                  </select>
                </label>
                <TxButton
                  label="Open plan"
                  disabled={parsed === null || !!outOfRange}
                  request={
                    parsed === null
                      ? null
                      : {
                          address: contracts.vault,
                          abi: savingsVaultAbi,
                          functionName: 'openPlan',
                          args: [BigInt(p.id), parsed, BigInt(groupId)],
                        }
                  }
                />
              </form>
              {outOfRange && <p className="err">Target must be between the program minimum and maximum.</p>}
            </div>
          )}
        </>
      )}
    </>
  );
}
