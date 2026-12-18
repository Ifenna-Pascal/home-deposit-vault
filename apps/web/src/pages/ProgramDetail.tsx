import { useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { useAccount } from 'wagmi';
import { Icon } from '../components/Icon';
import { OpenPlanModal } from '../components/OpenPlanModal';
import { Badge, Loading, Money, statusLabel, statusTone } from '../components/ui';
import { WalletModal } from '../components/WalletModal';
import { type Program, useApi } from '../lib/api';
import { bpsPct, dateTime, days } from '../lib/format';
import { Timeline } from './Programs';

export function ProgramDetailPage() {
  const { id } = useParams();
  const { isConnected } = useAccount();
  const q = useApi<Program>(`/programs/${id}`);
  const [open, setOpen] = useState(false);
  const [wallet, setWallet] = useState(false);
  const p = q.data;

  return (
    <>
      <Link to="/app/programs" className="back"><Icon name="arrow" size={14} /> All programs</Link>
      <Loading q={q} />
      {p && (
        <>
          <div className="page-head">
            <div><h1>{p.name}</h1><p>{p.installmentCount} instalments, one every {days(p.installmentInterval)}, with {days(p.graceSeconds)} of grace.</p></div>
            <Badge tone={statusTone(p.phase)}>{statusLabel(p.phase)}</Badge>
          </div>
          <div className="cols">
            <section className="panel">
              <Timeline p={p} />
              <dl className="kv spaced">
                <dt>Enrollment closes</dt><dd>{dateTime(p.enrollmentEnd)}</dd>
                <dt>Saving starts</dt><dd>{dateTime(p.startTime)}</dd>
                <dt>Matures</dt><dd>{dateTime(p.maturityTime)}</dd>
                <dt>Goal range</dt><dd><Money v={p.minTarget} plain /> to <Money v={p.maxTarget} /></dd>
                <dt>Early exit fee</dt><dd>{bpsPct(p.earlyExitFeeBps)}</dd>
                <dt>Bonus pool</dt><dd><Money v={p.bonusPool} /></dd>
                <dt>Savers</dt><dd>{p.planCount}</dd>
              </dl>
            </section>
            <aside className="panel sticky">
              <h2>Start saving</h2>
              <p className="muted">Opening a plan records your goal. Nothing is charged until you deposit, and deposits can only come back to you.</p>
              {p.phase !== 'enrolling' ? (
                <p className="notice warn"><Icon name="clock" size={16} /> Enrollment has closed.</p>
              ) : isConnected ? (
                <button onClick={() => setOpen(true)}><Icon name="plus" size={16} /> Open a plan</button>
              ) : (
                <button onClick={() => setWallet(true)}><Icon name="wallet" size={16} /> Connect to start</button>
              )}
            </aside>
          </div>
          {open && <OpenPlanModal program={p} onClose={() => setOpen(false)} />}
          <WalletModal open={wallet} onClose={() => setWallet(false)} />
        </>
      )}
    </>
  );
}
