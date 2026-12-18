import type { ReactNode } from 'react';
import { TxStatus, useTx, type TxRequest } from '../lib/useTx';

export function TxButton(props: {
  label: ReactNode;
  request: TxRequest | null;
  disabled?: boolean;
  secondary?: boolean;
  onSuccess?: () => void;
}) {
  const { send, state, busy } = useTx(props.onSuccess);
  return (
    <span className="tx">
      <button
        className={props.secondary ? 'secondary' : ''}
        disabled={busy || props.disabled || !props.request}
        onClick={() => props.request && send(props.request)}
      >
        {busy ? 'Working…' : props.label}
      </button>
      <TxStatus state={state} />
    </span>
  );
}
