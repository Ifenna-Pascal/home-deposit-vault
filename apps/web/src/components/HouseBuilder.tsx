import { useEffect, useMemo, useState } from 'react';
import { reducedMotion } from '../lib/hooks';
import { Icon } from './Icon';

const COLS = 9;
const ROWS = 8;
const TOTAL = COLS * ROWS;
const BW = 22;
const BH = 16;
const X0 = 110;
const GROUND = 322;

const fmt = (n: number) => Math.round(n).toLocaleString();

/**
 * The hero. Drag the sliders to see what a savings plan looks like, then scrub or play the months:
 * every brick is a slice of the goal, and the house is finished when the plan is fully funded.
 */
export function HouseBuilder() {
  const [target, setTarget] = useState(3000);
  const [months, setMonths] = useState(12);
  const [month, setMonth] = useState(4);
  const [playing, setPlaying] = useState(false);

  const per = target / months;
  const progress = month / months;
  const laid = Math.round(progress * TOTAL);
  const done = month >= months;

  useEffect(() => {
    if (!playing) return;
    const t = setInterval(() => {
      setMonth((m) => {
        if (m >= months) { setPlaying(false); return m; }
        return m + 1;
      });
    }, reducedMotion() ? 120 : 520);
    return () => clearInterval(t);
  }, [playing, months]);

  const bricks = useMemo(
    () => Array.from({ length: TOTAL }, (_, i) => {
      const r = Math.floor(i / COLS);
      const c = i % COLS;
      return { i, r, c, x: X0 + c * BW, y: GROUND - (r + 1) * BH, tone: (i * 7 + r * 3) % 3 };
    }),
    [],
  );

  const sunY = 150 - progress * 82;
  const wallTop = GROUND - ROWS * BH;

  return (
    <div className="builder">
      <svg viewBox="0 0 420 360" role="img" aria-label={`A house with ${laid} of ${TOTAL} bricks laid`}>
        <defs>
          <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stopColor="#dcebe5" />
            <stop offset="1" stopColor="#f3f6f1" />
          </linearGradient>
        </defs>
        <rect width="420" height="360" rx="18" fill="url(#sky)" />
        <circle className="sun" cx="340" cy={sunY} r="22" fill="var(--marigold)" />
        <g className="cloud c1"><ellipse cx="80" cy="60" rx="30" ry="10" fill="#fff" opacity=".85" /><ellipse cx="102" cy="54" rx="20" ry="9" fill="#fff" opacity=".85" /></g>
        <g className="cloud c2"><ellipse cx="270" cy="98" rx="24" ry="8" fill="#fff" opacity=".7" /></g>
        <rect x="0" y={GROUND} width="420" height="38" fill="#cfe0d6" />
        <line x1="0" y1={GROUND} x2="420" y2={GROUND} stroke="var(--teal)" strokeWidth="2" />

        {/* blueprint grid of the finished wall */}
        {bricks.map((b) => (
          <rect key={b.i} x={b.x} y={b.y} width={BW} height={BH} className={`brick t${b.tone} ${b.i < laid ? 'on' : ''}`} style={{ transitionDelay: `${(b.c % COLS) * 18}ms` }} />
        ))}

        {/* roof pops in when the plan is fully funded */}
        <g className={`roof ${done ? 'on' : ''}`}>
          <path d={`M${X0 - 12} ${wallTop} L${X0 + (COLS * BW) / 2} ${wallTop - 62} L${X0 + COLS * BW + 12} ${wallTop} Z`} fill="var(--marigold)" stroke="var(--teal-d)" strokeWidth="2" strokeLinejoin="round" />
          <rect x={X0 + 150} y={wallTop - 62} width="16" height="40" fill="var(--teal-d)" />
          <circle className="smoke s1" cx={X0 + 158} cy={wallTop - 70} r="5" />
          <circle className="smoke s2" cx={X0 + 158} cy={wallTop - 70} r="4" />
        </g>

        {/* windows light up at milestones, door at three quarters */}
        <rect x={X0 + 22} y={wallTop + 26} width="30" height="30" rx="3" className={`win ${progress >= 0.5 ? 'lit' : ''}`} />
        <rect x={X0 + 146} y={wallTop + 26} width="30" height="30" rx="3" className={`win ${progress >= 0.75 ? 'lit' : ''}`} />
        <rect x={X0 + 84} y={GROUND - 54} width="30" height="54" rx="3" className={`door ${progress >= 0.9 ? 'on' : ''}`} />
      </svg>

      <div className="builder-panel">
        <div className="b-readout">
          <div><span>Each month</span><strong>{fmt(per)} <small>USDC</small></strong></div>
          <div><span>Saved after {month} mo</span><strong>{fmt(per * month)} <small>USDC</small></strong></div>
          <div><span>Bricks</span><strong>{laid}<small>/{TOTAL}</small></strong></div>
        </div>

        <label className="b-row">
          <span>Month {month} of {months}</span>
          <input type="range" className="range" min={0} max={months} value={month} onChange={(e) => { setPlaying(false); setMonth(Number(e.target.value)); }} aria-label="Months saved" />
        </label>

        <div className="b-split">
          <label className="b-row">
            <span>Goal · {fmt(target)} USDC</span>
            <input type="range" className="range" min={500} max={10000} step={100} value={target} onChange={(e) => setTarget(Number(e.target.value))} aria-label="Savings goal" />
          </label>
          <label className="b-row">
            <span>Length · {months} months</span>
            <input type="range" className="range" min={6} max={24} value={months} onChange={(e) => { const m = Number(e.target.value); setMonths(m); setMonth((x) => Math.min(x, m)); }} aria-label="Plan length" />
          </label>
        </div>

        <button className="play" onClick={() => { if (done) setMonth(0); setPlaying((p) => !p); }}>
          <Icon name={playing ? 'pause' : 'play'} size={16} /> {playing ? 'Pause' : done ? 'Build it again' : 'Watch it get built'}
        </button>
      </div>
    </div>
  );
}
