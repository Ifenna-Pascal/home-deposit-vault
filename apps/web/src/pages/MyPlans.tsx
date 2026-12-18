import { Link } from 'react-router-dom';
import { useAccount } from 'wagmi';
import { Empty, Loading, PageHead } from '../components/ui';
import { PlanCard } from '../components/PlanCard';
import { type Plan, type Property, useApi } from '../lib/api';

export function MyPlansPage() {
  const { address } = useAccount();
  const plans = useApi<Plan[]>(address ? `/users/${address}/plans` : null);
  const props = useApi<Property[]>('/properties');
  const mine = (plans.data ?? []).filter((p) => p.program);

  if (!address) return <><PageHead title="My plans" /><Empty title="Connect your wallet" body="Your plans are tied to your wallet address." /></>;
  return (
    <>
      <PageHead title="My plans" sub="Deposit, exit, withdraw, or put savings toward property shares." />
      <Loading q={plans} />
      {mine.length === 0 && !plans.isLoading && !plans.error && (
        <Empty title="No plans yet" body="Pick a program and set your savings goal." action={<Link className="btn" to="/app/programs">Browse programs</Link>} />
      )}
      <div className="grid">{mine.map((p) => <PlanCard key={p.id} plan={p} properties={props.data ?? []} />)}</div>
    </>
  );
}
