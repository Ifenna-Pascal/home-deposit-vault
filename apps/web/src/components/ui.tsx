import type { ReactNode } from 'react';
import { formatUnits6 } from '@hdv/shared';
import { explorer } from '../lib/config';
import { short } from '../lib/format';
import { useCountUp } from '../lib/hooks';
import { Icon } from './Icon';

export const Money = ({ v, plain }: { v: string | bigint; plain?: boolean }) => (
  <span className="money">
    {formatUnits6(v)}
    {!plain && <small> USDC</small>}
  </span>
);

/** Whole-USDC count-up for headline numbers. */
export function CountMoney({ v, run = true }: { v: bigint; run?: boolean }) {
  const n = useCountUp(Number(v / 1_000_000n), run);
  return (
    <span className="money">
      {Math.round(n).toLocaleString()}
      <small> USDC</small>
    </span>
  );
}

export const Addr = ({ a, link = true }: { a: string; link?: boolean }) => {
  const href = explorer('address', a);
  return link && href ? (
    <a href={href} target="_blank" rel="noreferrer" title={a} className="addr">
      {short(a)}
    </a>
  ) : (
    <span title={a} className="addr">{short(a)}</span>
  );
};

export function Avatar({ a, size = 28 }: { a: string; size?: number }) {
  const n = parseInt(a.slice(2, 8), 16);
  const h = n % 360;
  return (
    <span className="avatar" style={{ width: size, height: size, background: `linear-gradient(135deg, hsl(${h} 55% 45%), hsl(${(h + 50) % 360} 60% 62%))` }} title={a} />
  );
}

export const Badge = ({ children, tone = 'neutral' }: { children: ReactNode; tone?: 'ok' | 'warn' | 'bad' | 'neutral' | 'info' }) => (
  <span className={`badge ${tone}`}>{children}</span>
);

export const statusTone = (s: string): 'ok' | 'warn' | 'bad' | 'neutral' | 'info' =>
  s === 'OnTrack' || s === 'Funded' || s === 'matured' ? 'ok' : s === 'Late' ? 'warn' : s === 'Exited' ? 'bad' : s === 'enrolling' ? 'info' : 'neutral';

export const statusLabel = (s: string) =>
  ({ OnTrack: 'On track', NotStarted: 'Not started', Late: 'Behind', Funded: 'Fully funded', Exited: 'Exited', Closed: 'Paid out', enrolling: 'Enrolling', saving: 'Saving', matured: 'Matured' })[s] ?? s;

export const Progress = ({ value, max, marker }: { value: bigint; max: bigint; marker?: bigint }) => {
  const pct = max === 0n ? 0 : Number((value * 10000n) / max) / 100;
  const m = marker !== undefined && max > 0n ? Number((marker * 10000n) / max) / 100 : null;
  return (
    <div className="progress" title={`${pct.toFixed(1)}% saved`}>
      <div className="bar" style={{ width: `${Math.min(pct, 100)}%` }} />
      {m !== null && m > 0 && <div className="marker" style={{ left: `${Math.min(m, 100)}%` }} title="Where you should be today" />}
    </div>
  );
};

export function Ring({ value, max, size = 64, label }: { value: bigint; max: bigint; size?: number; label?: string }) {
  const pct = max === 0n ? 0 : Math.min(Number((value * 1000n) / max) / 10, 100);
  const r = size / 2 - 6;
  const c = 2 * Math.PI * r;
  return (
    <div className="ring" style={{ width: size, height: size }}>
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`}>
        <circle cx={size / 2} cy={size / 2} r={r} className="ring-bg" />
        <circle cx={size / 2} cy={size / 2} r={r} className="ring-fg" strokeDasharray={c} strokeDashoffset={c - (c * pct) / 100} transform={`rotate(-90 ${size / 2} ${size / 2})`} />
      </svg>
      <span>{label ?? `${Math.round(pct)}%`}</span>
    </div>
  );
}

export function Loading({ q, rows = 2 }: { q: { isLoading: boolean; error: unknown }; rows?: number }) {
  if (q.isLoading)
    return (
      <div className="skeletons">
        {Array.from({ length: rows }).map((_, i) => (
          <div key={i} className="skeleton" />
        ))}
      </div>
    );
  if (q.error)
    return (
      <div className="notice bad">
        <Icon name="x" size={16} />
        <div>
          <strong>Could not load data</strong>
          <p>{(q.error as Error).message}. Check that the indexer is running and the API address is right.</p>
        </div>
      </div>
    );
  return null;
}

export function Empty({ title, body, action }: { title: string; body: string; action?: ReactNode }) {
  return (
    <div className="empty">
      <svg width="72" height="56" viewBox="0 0 72 56" fill="none" aria-hidden="true">
        <path d="M6 50h60" stroke="var(--line-strong)" strokeWidth="2" strokeLinecap="round" />
        <path d="M14 50V26l22-16 22 16v24" stroke="var(--line-strong)" strokeWidth="2" strokeDasharray="4 4" strokeLinejoin="round" />
        <rect x="31" y="34" width="10" height="16" stroke="var(--marigold)" strokeWidth="2" />
      </svg>
      <h3>{title}</h3>
      <p>{body}</p>
      {action}
    </div>
  );
}

export function PageHead({ title, sub, actions }: { title: string; sub?: string; actions?: ReactNode }) {
  return (
    <div className="page-head">
      <div>
        <h1>{title}</h1>
        {sub && <p>{sub}</p>}
      </div>
      {actions && <div className="page-actions">{actions}</div>}
    </div>
  );
}

/** Small generated facade so every property card has its own look. */
export function HomeArt({ seed }: { seed: string }) {
  const n = Number(seed) || 1;
  const hues = [168, 202, 28, 262, 340, 96];
  const h = hues[n % hues.length];
  const floors = 2 + (n % 3);
  return (
    <svg viewBox="0 0 240 130" className="home-art" role="img" aria-label="Property illustration">
      <rect width="240" height="130" fill={`hsl(${h} 35% 92%)`} />
      <circle cx={190 - (n % 4) * 14} cy="30" r="13" fill="var(--marigold)" opacity=".9" />
      <rect x="0" y="104" width="240" height="26" fill={`hsl(${h} 30% 80%)`} />
      <rect x="62" y={104 - floors * 24} width="116" height={floors * 24} fill={`hsl(${h} 45% 32%)`} />
      <path d={`M54 ${104 - floors * 24} L120 ${74 - floors * 24} L186 ${104 - floors * 24}z`} fill={`hsl(${h} 45% 22%)`} />
      {Array.from({ length: floors }).map((_, r) =>
        [0, 1, 2].map((c) => <rect key={`${r}${c}`} x={76 + c * 34} y={104 - floors * 24 + 8 + r * 24} width="16" height="12" rx="2" fill={(r + c + n) % 3 === 0 ? 'var(--marigold)' : `hsl(${h} 40% 85%)`} />),
      )}
      <rect x="112" y="86" width="16" height="18" fill={`hsl(${h} 50% 14%)`} />
    </svg>
  );
}
