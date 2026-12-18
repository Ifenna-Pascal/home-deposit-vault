import { NavLink, Outlet } from 'react-router-dom';
import { useAccount, useConnect, useDisconnect, useSwitchChain } from 'wagmi';
import { chain, isDeployed } from '../lib/config';
import { short } from '../lib/format';

export function Layout() {
  const { address, chainId, isConnected } = useAccount();
  const { connect, connectors, isPending } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChain } = useSwitchChain();

  return (
    <>
      <div className="testnet">TESTNET ONLY · {chain.name} · mock tokens, no real money</div>
      <header>
        <strong>Home Deposit Vault</strong>
        <nav>
          <NavLink to="/">Programs</NavLink>
          <NavLink to="/plans">My plans</NavLink>
          <NavLink to="/groups">Groups</NavLink>
          <NavLink to="/properties">Properties</NavLink>
          <NavLink to="/admin">Admin</NavLink>
        </nav>
        <div className="wallet">
          {isConnected ? (
            <>
              {chainId !== chain.id ? (
                <button onClick={() => switchChain({ chainId: chain.id })}>Switch to {chain.name}</button>
              ) : (
                <span className="muted">{short(address!)}</span>
              )}
              <button className="secondary" onClick={() => disconnect()}>
                Disconnect
              </button>
            </>
          ) : (
            connectors.map((c) => (
              <button key={c.uid} disabled={isPending} onClick={() => connect({ connector: c })}>
                Connect {c.name}
              </button>
            ))
          )}
        </div>
      </header>
      {!isDeployed && (
        <div className="banner">
          The contracts are not deployed yet (<code>deployments/*.json</code> has <code>deployed: false</code>). Follow DEPLOY.md,
          then rebuild this app.
        </div>
      )}
      <main>
        <Outlet />
      </main>
    </>
  );
}
