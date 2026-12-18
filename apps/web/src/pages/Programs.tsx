import { Link } from 'react-router-dom';
import { Empty, Loading, Money, PageHead, Badge, statusLabel, statusTone } from '../components/ui';
import { type Program, useApi } from '../lib/api';
import { bpsPct, date, days } from '../lib/format';

export function Timeline({ p }: { p: Program }) {
  const now = Date.now() / 1000;
  const start = p.enrollmentEnd - 7 * 86400 > 0 ? Math.min(p.enrollmentEnd, p.startTime) - 86400 : p.startTime;
  const total = p.maturityTime - start;
  const pos = (t: number) => Math.min(Math.max(((t - start) / total) * 100, 0), 100);
  return (
    <div className="timeline" aria-label="Program timeline">
      <div className="t-fill" style={{ width: `${pos(now)}%` }} />
      <i style={{ left: `${pos(p.enrollmentEnd)}%` }} title={`Enrollment ends ${date(p.enrollmentEnd)}`} />
      <i style={{ left: `${pos(p.startTime)}%` }} title={`Saving starts ${date(p.startTime)}`} />
      <i style={{ left: '100%' }} title={`Matures ${date(p.maturityTime)}`} />
    </div>
  );
}

export function ProgramsPage() {
  const q = useApi<Program[]>('/programs');
  return (
    <>
      <PageHead title="Programs" sub="Each program is a saving schedule. Pick one, set your goal, then deposit on time." />
      <Loading q={q} rows={3} />
      {q.data?.length === 0 && <Empty title="No programs yet" body="An admin creates programs from the Admin page." />}
      <div className="grid">
        {q.data?.map((p) => (
          <Link key={p.id} to={`/app/programs/${p.id}`} className="program-card">
            <div className="row between"><h3>{p.name}</h3><Badge tone={statusTone(p.phase)}>{statusLabel(p.phase)}</Badge></div>
            <p className="muted small">{p.installmentCount} instalments, one every {days(p.installmentInterval)}</p>
            <Timeline p={p} />
            <dl className="kv">
              <dt>Goal range</dt><dd><Money v={p.minTarget} plain /> to <Money v={p.maxTarget} /></dd>
              <dt>Matures</dt><dd>{date(p.maturityTime)}</dd>
              <dt>Early exit fee</dt><dd>{bpsPct(p.earlyExitFeeBps)}</dd>
              <dt>Savers</dt><dd>{p.planCount}</dd>
            </dl>
          </Link>
        ))}
      </div>
    </>
  );
}
