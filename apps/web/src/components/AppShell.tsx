import { useState } from 'react';
import { Link, NavLink, Outlet } from 'react-router-dom';
import { useAccount } from 'wagmi';
import { chain, isDeployed } from '../lib/config';
import { short } from '../lib/format';
import { Icon, Logo } from './Icon';
import { Avatar } from './ui';
import { WalletModal } from './WalletModal';

const nav = [
  { to: '/app', label: 'Overview', icon: 'grid', end: true },
  { to: '/app/programs', label: 'Programs', icon: 'layers' },
  { to: '/app/plans', label: 'My plans', icon: 'coins' },
  { to: '/app/groups', label: 'Groups', icon: 'users' },
  { to: '/app/properties', label: 'Properties', icon: 'building' },
  { to: '/app/admin', label: 'Admin', icon: 'settings' },
];

export function AppShell() {
  const { address, isConnected, chainId } = useAccount();
  const [open, setOpen] = useState(false);
  const wrong = isConnected && chainId !== chain.id;

  return (
    <div className="shell">
      <aside className="sidebar">
        <Link to="/" className="brand">
          <Logo /> <span>Home Deposit Vault</span>
        </Link>
        <nav>
          {nav.map((n) => (
            <NavLink key={n.to} to={n.to} end={n.end}>
              <Icon name={n.icon} /> <span>{n.label}</span>
            </NavLink>
          ))}
        </nav>
        <div className="side-foot">
          <span className="chip"><i /> {chain.name}</span>
          <p>Test money only. Nothing here has real value.</p>
        </div>
      </aside>
      <div className="content">
        <header className="topbar">
          <span className="muted small crumbs">Testnet preview</span>
          <button className={`wallet-pill ${wrong ? 'warn' : ''}`} onClick={() => setOpen(true)}>
            {isConnected ? (
              <>
                <Avatar a={address!} size={22} /> {wrong ? 'Wrong network' : short(address!)}
              </>
            ) : (
              <>
                <Icon name="wallet" size={16} /> Connect wallet
              </>
            )}
          </button>
        </header>
        {!isDeployed && (
          <div className="notice bad wide">
            <Icon name="x" size={16} />
            <div>
              <strong>Contracts are not deployed for this network</strong>
              <p>Deploy them (see DEPLOY.md) and rebuild the app.</p>
            </div>
          </div>
        )}
        <main className="page">
          <Outlet />
        </main>
      </div>
      <WalletModal open={open} onClose={() => setOpen(false)} />
    </div>
  );
}
