import { Link } from 'react-router-dom';
import { Faucet } from '../components/Faucet';
import { Badge, Loading, Money, statusTone } from '../components/ui';
import { type Program, useApi } from '../lib/api';
import { bpsPct, date, days } from '../lib/format';

export function ProgramsPage() {
  const q = useApi<Program[]>('/programs');
  return (
    <>
      <h1>Savings programs</h1>
      <p className="muted">Pick a program, choose a target, then save in instalments toward your home deposit.</p>
      <Faucet />
      <Loading q={q} />
      {q.data?.length === 0 && <p className="muted">No programs yet. An admin needs to create one (Admin tab).</p>}
      <div className="grid">
        {q.data?.map((p) => (
          <Link key={p.id} to={`/programs/${p.id}`} className="card" style={{ color: 'inherit' }}>
            <h3>
              {p.name} <Badge tone={statusTone(p.phase)}>{p.phase}</Badge>
            </h3>
            <dl className="kv">
              <dt>Saving</dt>
              <dd>
                {p.installmentCount} × every {days(p.installmentInterval)}
              </dd>
              <dt>Target</dt>
              <dd>
                <Money v={p.minTarget} /> – <Money v={p.maxTarget} />
              </dd>
              <dt>Matures</dt>
              <dd>{date(p.maturityTime)}</dd>
              <dt>Early-exit fee</dt>
              <dd>{bpsPct(p.earlyExitFeeBps)}</dd>
              <dt>Savers</dt>
              <dd>{p.planCount}</dd>
            </dl>
          </Link>
        ))}
      </div>
    </>
  );
}
