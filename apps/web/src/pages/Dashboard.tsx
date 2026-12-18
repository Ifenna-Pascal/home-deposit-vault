import { formatUnits6 } from '@hdv/shared';
import { Link } from 'react-router-dom';
import { useAccount } from 'wagmi';
import { Faucet } from '../components/Faucet';
import { Icon } from '../components/Icon';
import { PlanCard } from '../components/PlanCard';
import { CountMoney, Empty, Loading, PageHead, statusLabel, statusTone, Badge } from '../components/ui';
import { type ActivityEvent, type Holding, type Plan, type Program, type Property, useApi } from '../lib/api';
import { dateTime } from '../lib/format';
import { useState } from 'react';
import { WalletModal } from '../components/WalletModal';

const greeting = () => {
  const h = new Date().getHours();
  return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
};

function describe(e: ActivityEvent): string | null {
  const a = e.args;
  const m = (v?: string) => (v ? `${formatUnits6(v)} USDC` : '');
  switch (e.event) {
    case 'PlanOpened': return `Opened plan #${a.planId} with a ${m(a.target)} goal`;
    case 'Deposited': return `Deposited ${m(a.amount)} into plan #${a.planId}`;
    case 'ExitedEarly': return `Exited plan #${a.planId} and got back ${m(a.refund)}`;
    case 'Withdrawn': return `Withdrew ${m(a.principal)} from plan #${a.planId}`;
    case 'SharesBought': return `Bought ${a.shares} shares of property #${a.propertyId} from plan #${a.planId}`;
    case 'Purchased': return `Bought ${a.shares} shares of property #${a.propertyId}`;
    case 'RentClaimed': return `Claimed ${m(a.amount)} rent`;
    case 'GroupCreated': return `Created group “${a.name}”`;
    case 'MemberJoined': return `Joined group #${a.groupId}`;
    case 'MemberInvited': return `Invited to group #${a.groupId}`;
    default: return null;
  }
}

export function DashboardPage() {
  const { address } = useAccount();
  const [wallet, setWallet] = useState(false);
  const plans = useApi<Plan[]>(address ? `/users/${address}/plans` : null);
  const holdings = useApi<Holding[]>(address ? `/users/${address}/holdings` : null);
  const activity = useApi<ActivityEvent[]>(address ? `/users/${address}/activity?limit=8` : null);
  const programs = useApi<Program[]>('/programs');
  const props = useApi<Property[]>('/properties');

  if (!address)
    return (
      <>
        <PageHead title="Welcome" sub="Connect your wallet to see your savings." />
        <div className="hero-card">
          <div>
            <h2>Your savings, one place</h2>
            <p>Track every plan, deposit on schedule and see how close you are to your deposit.</p>
            <button onClick={() => setWallet(true)}><Icon name="wallet" size={16} /> Connect wallet</button>
          </div>
        </div>
        <WalletModal open={wallet} onClose={() => setWallet(false)} />
      </>
    );

  const mine = (plans.data ?? []).filter((p) => p.program);
  const activePlans = mine.filter((p) => p.state === 'Active');
  const saved = mine.reduce((s, p) => s + BigInt(p.deposited), 0n);
  const target = activePlans.reduce((s, p) => s + BigInt(p.target), 0n);
  const shareCount = (holdings.data ?? []).reduce((s, h) => s + BigInt(h.balance), 0n);
  const behind = activePlans.filter((p) => p.status === 'Late').length;
  const enrolling = (programs.data ?? []).filter((p) => p.phase === 'enrolling');
  const events = (activity.data ?? []).map((e) => ({ e, text: describe(e) })).filter((x) => x.text);

  return (
    <>
      <PageHead title={`${greeting()}`} sub={behind > 0 ? `${behind} plan${behind > 1 ? 's are' : ' is'} behind schedule. A small deposit catches you up.` : 'Here is where your deposit stands.'} />
      <Faucet />
      <section className="tiles">
        <div className="tile"><span>Saved so far</span><strong><CountMoney v={saved} /></strong></div>
        <div className="tile"><span>Active goals</span><strong><CountMoney v={target} /></strong></div>
        <div className="tile"><span>Active plans</span><strong>{activePlans.length}</strong></div>
        <div className="tile"><span>Property shares</span><strong>{shareCount.toString()}</strong></div>
      </section>

      <div className="cols">
        <section>
          <div className="section-head"><h2>Your plans</h2><Link to="/app/plans">See all</Link></div>
          <Loading q={plans} />
          {mine.length === 0 && !plans.isLoading && !plans.error && (
            <Empty title="No plan yet" body="Pick a program and set a goal. It takes one transaction, and nothing is charged until you deposit." action={<Link className="btn" to="/app/programs">Browse programs</Link>} />
          )}
          <div className="stack">{mine.slice(0, 3).map((p) => <PlanCard key={p.id} plan={p} properties={props.data ?? []} />)}</div>
        </section>
        <aside>
          <div className="section-head"><h2>Open for enrollment</h2></div>
          {enrolling.length === 0 && <p className="muted small">No program is enrolling right now.</p>}
          {enrolling.map((p) => (
            <Link key={p.id} to={`/app/programs/${p.id}`} className="mini-row">
              <div><strong>{p.name}</strong><p className="muted small">{p.installmentCount} instalments</p></div>
              <Badge tone={statusTone(p.phase)}>{statusLabel(p.phase)}</Badge>
            </Link>
          ))}
          <div className="section-head"><h2>Recent activity</h2></div>
          {events.length === 0 && <p className="muted small">Your actions will show up here.</p>}
          <ul className="feed">
            {events.slice(0, 6).map(({ e, text }) => (
              <li key={e.id}><i /><div><p>{text}</p><span className="muted small">{dateTime(e.blockTimestamp)}</span></div></li>
            ))}
          </ul>
        </aside>
      </div>
    </>
  );
}
