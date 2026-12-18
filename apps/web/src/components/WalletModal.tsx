import { useAccount, useBalance, useConnect, useDisconnect, useSwitchChain } from 'wagmi';
import { chain } from '../lib/config';
import { Icon } from './Icon';
import { Modal } from './Modal';
import { Avatar } from './ui';
import { short } from '../lib/format';
import { useToast } from './Toast';

export function WalletModal({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { address, chainId, isConnected } = useAccount();
  const { connect, connectors, isPending, error } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChain } = useSwitchChain();
  const { data: bal } = useBalance({ address });
  const toast = useToast();
  const wrong = isConnected && chainId !== chain.id;

  return (
    <Modal open={open} onClose={onClose} title={isConnected ? 'Your wallet' : 'Connect a wallet'} subtitle={isConnected ? undefined : `You will use ${chain.name} with test money only.`} size="sm">
      {!isConnected ? (
        <div className="stack">
          {connectors.map((c) => (
            <button key={c.uid} className="wallet-option" disabled={isPending} onClick={() => connect({ connector: c }, { onSuccess: onClose })}>
              <Icon name="wallet" /> <span>{c.name}</span>
              <Icon name="arrow" size={16} />
            </button>
          ))}
          {error && <p className="err">{error.message}</p>}
          <p className="muted small">No wallet? Install MetaMask, then reload this page.</p>
        </div>
      ) : (
        <div className="stack">
          <div className="wallet-card">
            <Avatar a={address!} size={44} />
            <div>
              <strong>{short(address!)}</strong>
              <p className="muted small">{bal ? `${Number(bal.formatted).toFixed(4)} ${bal.symbol}` : '…'} for network fees</p>
            </div>
            <button className="icon-btn" aria-label="Copy address" onClick={() => { navigator.clipboard.writeText(address!); toast.push({ kind: 'success', title: 'Address copied' }); }}>
              <Icon name="copy" />
            </button>
          </div>
          {wrong && (
            <div className="notice warn">
              <Icon name="clock" size={16} />
              <div>
                <strong>Wrong network</strong>
                <p>Switch to {chain.name} to use the app.</p>
                <button className="sm" onClick={() => switchChain({ chainId: chain.id })}>Switch to {chain.name}</button>
              </div>
            </div>
          )}
          <button className="secondary" onClick={() => { disconnect(); onClose(); }}>Disconnect</button>
        </div>
      )}
    </Modal>
  );
}
