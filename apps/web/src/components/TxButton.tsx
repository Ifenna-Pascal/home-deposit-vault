import type { ReactNode } from 'react';
import { useTx, type TxRequest } from '../lib/useTx';

export function TxButton(props: {
  label: ReactNode;
  /** Short name used in the progress toast, e.g. "Deposit". Defaults to the label if it is plain text. */
  title?: string;
  request: TxRequest | null;
  disabled?: boolean;
  secondary?: boolean;
  danger?: boolean;
  small?: boolean;
  onSuccess?: () => void;
}) {
  const title = props.title ?? (typeof props.label === 'string' ? props.label.replace(/^\d\.\s*/, '') : 'Transaction');
  const { send, busy } = useTx(props.onSuccess, title);
  const cls = [props.secondary ? 'secondary' : '', props.danger ? 'danger' : '', props.small ? 'sm' : ''].filter(Boolean).join(' ');
  return (
    <button className={cls} disabled={busy || props.disabled || !props.request} onClick={() => props.request && send(props.request)}>
      {busy ? (
        <>
          <span className="spinner" /> Working…
        </>
      ) : (
        props.label
      )}
    </button>
  );
}
