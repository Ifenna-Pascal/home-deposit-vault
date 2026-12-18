import { createContext, useCallback, useContext, useMemo, useRef, useState, type ReactNode } from 'react';
import { Icon } from './Icon';

export interface ToastData {
  kind: 'pending' | 'success' | 'error';
  title: string;
  body?: string;
  href?: string | null;
}
type Item = ToastData & { id: number };

interface Api {
  push: (t: ToastData) => number;
  update: (id: number, t: Partial<ToastData>, autoCloseMs?: number) => void;
  dismiss: (id: number) => void;
}
const Ctx = createContext<Api | null>(null);

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Item[]>([]);
  const next = useRef(1);

  const dismiss = useCallback((id: number) => setItems((x) => x.filter((i) => i.id !== id)), []);
  const update = useCallback(
    (id: number, t: Partial<ToastData>, autoCloseMs?: number) => {
      setItems((x) => x.map((i) => (i.id === id ? { ...i, ...t } : i)));
      if (autoCloseMs) setTimeout(() => dismiss(id), autoCloseMs);
    },
    [dismiss],
  );
  const push = useCallback((t: ToastData) => {
    const id = next.current++;
    setItems((x) => [...x, { ...t, id }]);
    return id;
  }, []);
  const api = useMemo(() => ({ push, update, dismiss }), [push, update, dismiss]);

  return (
    <Ctx.Provider value={api}>
      {children}
      <div className="toasts" role="status" aria-live="polite">
        {items.map((t) => (
          <div key={t.id} className={`toast ${t.kind}`}>
            <span className="toast-icon">{t.kind === 'pending' ? <span className="spinner" /> : <Icon name={t.kind === 'success' ? 'check' : 'x'} size={16} stroke={2.4} />}</span>
            <div>
              <strong>{t.title}</strong>
              {t.body && <p>{t.body}</p>}
              {t.href && (
                <a href={t.href} target="_blank" rel="noreferrer">
                  View on explorer
                </a>
              )}
            </div>
            <button className="icon-btn sm" onClick={() => dismiss(t.id)} aria-label="Dismiss">
              <Icon name="x" size={14} />
            </button>
          </div>
        ))}
      </div>
    </Ctx.Provider>
  );
}

export function useToast(): Api {
  const c = useContext(Ctx);
  if (!c) throw new Error('ToastProvider missing');
  return c;
}
