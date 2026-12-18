import { useEffect, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { HouseBuilder } from '../components/HouseBuilder';
import { Icon, Logo } from '../components/Icon';
import { HomeArt } from '../components/ui';
import { useApi, type Program } from '../lib/api';
import { reducedMotion, useCountUp, useInView } from '../lib/hooks';

const steps = [
  { title: 'Pick a program and set your goal', body: 'Each program is a fixed saving schedule. Choose how much you want to save, within its range. Opening a plan moves no money.' },
  { title: 'Deposit as you go', body: 'Save in instalments. A line on your progress bar shows where you should be today, and a short grace period covers a late day or two.' },
  { title: 'Finish and collect your bonus', body: 'When the program matures you withdraw everything you saved. People who leave early pay a small fee, and that fee is shared among those who finish.' },
  { title: 'Or turn savings into property shares', body: 'Spend part of a plan on shares of a listed home. Only the sale you approve can be paid, never more than the maximum you set.' },
];

const rules = [
  'Move your savings anywhere but back to you',
  'Block a withdrawal or an early exit',
  'Change the program’s fee after you have joined',
  'Spend your savings on property you did not choose',
];

const faqs = [
  ['Is this real money?', 'No. This version runs on a test network with play money. Nothing in it has real value, so you can try every feature freely.'],
  ['Who holds my savings?', 'A smart contract holds them. The admin can pause new deposits, but cannot move, freeze or redirect what you have saved.'],
  ['What if I miss a payment?', 'Your plan is marked behind, and you can catch up with a bigger deposit. A short grace period applies to each instalment.'],
  ['What does an early exit cost?', 'The program sets a fee, for example 5%. You get the rest back right away. The fee goes into a bonus pool for savers who finish.'],
  ['Why buy property shares?', 'A share is a slice of a listed home. Holders receive their part of the rent, and you can pay from your savings without cashing out first.'],
];

function Stat({ value, label, run }: { value: number; label: string; run: boolean }) {
  const n = useCountUp(value, run);
  return <div><strong>{Math.round(n).toLocaleString()}</strong><span>{label}</span></div>;
}

export function LandingPage() {
  const programs = useApi<Program[]>('/programs');
  const [statsRef, statsSeen] = useInView<HTMLDivElement>(0.4);
  const [active, setActive] = useState(0);
  const [lineFill, setLineFill] = useState(0);
  const stepsRef = useRef<HTMLOListElement>(null);
  const [faq, setFaq] = useState<number | null>(0);
  const [exit, setExit] = useState<'finish' | 'early'>('finish');
  const [saved, setSaved] = useState(2400);
  const [navSolid, setNavSolid] = useState(false);
  const [tilt, setTilt] = useState({ x: 0, y: 0 });
  const [rulesRef, rulesSeen] = useInView<HTMLUListElement>(0.5);

  const totalSavers = (programs.data ?? []).reduce((s, p) => s + p.planCount, 0);
  const totalSaved = (programs.data ?? []).reduce((s, p) => s + Math.floor(Number(p.totalDeposited ?? 0) / 1_000_000), 0);

  useEffect(() => {
    const onScroll = () => {
      setNavSolid(window.scrollY > 20);
      const el = stepsRef.current;
      if (!el) return;
      const r = el.getBoundingClientRect();
      const mid = window.innerHeight * 0.55;
      const p = Math.min(Math.max((mid - r.top) / r.height, 0), 1);
      setLineFill(p);
      setActive(Math.min(steps.length - 1, Math.floor(p * steps.length)));
    };
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  }, []);

  const fee = 0.05;
  const early = saved * (1 - fee);

  return (
    <div className="landing">
      <header className={`l-nav ${navSolid ? 'solid' : ''}`}>
        <Link to="/" className="brand"><Logo /> <span>Home Deposit Vault</span></Link>
        <nav>
          <a href="#how">How it works</a>
          <a href="#safety">Safety</a>
          <a href="#properties">Properties</a>
          <a href="#faq">Questions</a>
        </nav>
        <Link className="btn" to="/app">Open the app</Link>
      </header>

      <section className="l-hero">
        <div className="l-hero-copy">
          <span className="pill"><i /> Live on a test network</span>
          <h1>Save for your home deposit and watch it get built</h1>
          <p>Commit to a schedule, deposit a little at a time, and keep every coin yours. Finish and collect a bonus, or take your savings back whenever you need them.</p>
          <div className="row gap">
            <Link className="btn big" to="/app/programs">Start saving <Icon name="arrow" size={18} /></Link>
            <a className="btn big ghost" href="#how">See how it works</a>
          </div>
          <p className="fine">Play money only. Connect a wallet and use free test USDC.</p>
        </div>
        <HouseBuilder />
      </section>

      <section className="l-stats" ref={statsRef}>
        <Stat value={(programs.data ?? []).length} label="saving programs" run={statsSeen} />
        <Stat value={totalSavers} label="plans opened" run={statsSeen} />
        <Stat value={totalSaved} label="USDC saved so far" run={statsSeen} />
      </section>

      <section className="l-how" id="how">
        <div className="l-how-head">
          <h2>From first deposit to front door</h2>
          <p>Four steps, the same for everyone. Scroll to follow along.</p>
        </div>
        <ol className="l-steps" ref={stepsRef}>
          <div className="l-line"><div style={{ height: `${lineFill * 100}%` }} /></div>
          {steps.map((s, i) => (
            <li key={s.title} className={i <= active ? 'on' : ''} onMouseEnter={() => setActive(i)}>
              <span className="l-num">{i + 1}</span>
              <div><h3>{s.title}</h3><p>{s.body}</p></div>
            </li>
          ))}
        </ol>
      </section>

      <section className="l-exit">
        <div>
          <h2>Finishing pays. Leaving costs a little.</h2>
          <p>Try it. Slide your savings, then compare what happens at the end of a program with a 5% early exit fee.</p>
          <div className="seg" role="tablist">
            <button className={exit === 'finish' ? 'on' : ''} onClick={() => setExit('finish')}>Finish the program</button>
            <button className={exit === 'early' ? 'on' : ''} onClick={() => setExit('early')}>Leave early</button>
          </div>
          <label className="b-row"><span>You have saved · {saved.toLocaleString()} USDC</span>
            <input type="range" className="range" min={200} max={10000} step={100} value={saved} onChange={(e) => setSaved(Number(e.target.value))} aria-label="Amount saved" /></label>
        </div>
        <div className={`exit-card ${exit}`}>
          <span>{exit === 'finish' ? 'You receive' : 'You get back now'}</span>
          <strong>{Math.round(exit === 'finish' ? saved : early).toLocaleString()} <small>USDC</small></strong>
          <p>{exit === 'finish' ? 'Your full savings, plus your share of the bonus pool.' : `${Math.round(saved * fee).toLocaleString()} USDC goes to the bonus pool for savers who finish.`}</p>
          <div className="exit-bar"><div style={{ width: exit === 'finish' ? '100%' : '95%' }} /></div>
        </div>
      </section>

      <section className="l-safety" id="safety">
        <div>
          <h2>Your money has two exits, and both are yours</h2>
          <p>Savings can go back to you, or into shares of a property you picked. There is no third door, not even for the admin.</p>
          <div className="exits">
            <div><Icon name="wallet" size={22} /><strong>Back to your wallet</strong><span>Withdraw at maturity or leave early.</span></div>
            <div><Icon name="building" size={22} /><strong>Into property shares</strong><span>Only an approved sale, up to your limit.</span></div>
          </div>
        </div>
        <ul className={`nobody ${rulesSeen ? 'in' : ''}`} ref={rulesRef}>
          <li className="nobody-title">Nobody can</li>
          {rules.map((r, i) => <li key={r} style={{ transitionDelay: `${i * 220}ms` }}><Icon name="lock" size={16} /> <span>{r}</span></li>)}
        </ul>
      </section>

      <section className="l-props" id="properties" onMouseMove={(e) => { if (reducedMotion()) return; const r = e.currentTarget.getBoundingClientRect(); setTilt({ x: (e.clientX - r.left) / r.width - 0.5, y: (e.clientY - r.top) / r.height - 0.5 }); }}>
        <div className="l-props-head">
          <h2>Own a share of a home</h2>
          <p>Listed properties are split into shares. Holders get their part of the rent. These are examples of how a listing looks.</p>
        </div>
        <div className="l-cards">
          {[['Lekki Terrace', 1, '250 USDC', 62], ['Yaba Courtyard', 2, '120 USDC', 35], ['Abuja Garden Flat', 4, '90 USDC', 81]].map(([n, seed, price, sold], i) => (
            <article key={n as string} style={{ transform: `translate(${tilt.x * (i - 1) * -16}px, ${tilt.y * 10}px) rotate(${(i - 1) * 1.5 + tilt.x * 1.2}deg)` }}>
              <HomeArt seed={String(seed)} />
              <div><strong>{n}</strong><span>{price} per share · {sold}% sold</span><div className="progress"><div className="bar" style={{ width: `${sold}%` }} /></div></div>
              <em>Example</em>
            </article>
          ))}
        </div>
      </section>

      <section className="l-faq" id="faq">
        <h2>Questions people ask</h2>
        <div>
          {faqs.map(([q, a], i) => (
            <div key={q} className={`faq ${faq === i ? 'open' : ''}`}>
              <button onClick={() => setFaq(faq === i ? null : i)} aria-expanded={faq === i}>{q}<Icon name="chevron" /></button>
              <div className="faq-body"><p>{a}</p></div>
            </div>
          ))}
        </div>
      </section>

      <section className="l-cta">
        <h2>Lay your first brick today</h2>
        <p>It takes a wallet and a minute. The money is play money, so there is nothing to lose.</p>
        <Link className="btn big accent" to="/app">Open the app <Icon name="arrow" size={18} /></Link>
      </section>

      <footer className="l-foot">
        <span><Logo size={20} /> Home Deposit Vault</span>
        <span className="muted small">Testnet demo. Not financial advice.</span>
      </footer>
    </div>
  );
}
