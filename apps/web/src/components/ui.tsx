import type { ReactNode } from 'react';
import { formatUnits6 } from '@hdv/shared';
import { explorer } from '../lib/config';
import { short } from '../lib/format';

export const Money = ({ v }: { v: string | bigint }) => <>{formatUnits6(v)} USDC</>;

export const Addr = ({ a }: { a: string }) => {
  const link = explorer('address', a);
  return link ? (
    <a href={link} target="_blank" rel="noreferrer" title={a}>
      {short(a)}
    </a>
  ) : (
    <span title={a}>{short(a)}</span>
  );
};

export const Badge = ({ children, tone = 'neutral' }: { children: ReactNode; tone?: 'ok' | 'warn' | 'bad' | 'neutral' }) => (
  <span className={`badge ${tone}`}>{children}</span>
);

export const statusTone = (s: string) =>
  s === 'OnTrack' || s === 'Funded' || s === 'matured' ? 'ok' : s === 'Late' ? 'warn' : s === 'Exited' ? 'bad' : 'neutral';

export const Progress = ({ value, max, marker }: { value: bigint; max: bigint; marker?: bigint }) => {
  const pct = max === 0n ? 0 : Number((value * 10000n) / max) / 100;
  const m = marker !== undefined && max > 0n ? Number((marker * 10000n) / max) / 100 : null;
  return (
    <div className="progress" title={`${pct.toFixed(1)}%`}>
      <div className="bar" style={{ width: `${Math.min(pct, 100)}%` }} />
      {m !== null && <div className="marker" style={{ left: `${Math.min(m, 100)}%` }} title="Where you should be today" />}
    </div>
  );
};

export function Loading({ q }: { q: { isLoading: boolean; error: unknown } }) {
  if (q.isLoading) return <p className="muted">Loading…</p>;
  if (q.error) return <p className="err">Could not load data: {(q.error as Error).message}. Is the indexer running?</p>;
  return null;
}
