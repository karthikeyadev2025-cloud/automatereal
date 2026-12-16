import { X } from 'lucide-react';
import { ReactNode, useEffect, useState, createContext, useContext, useCallback } from 'react';
import { label } from '../lib/format';

export function Page({ title, sub, actions, children }: { title: string; sub?: string; actions?: ReactNode; children: ReactNode }) {
  return (
    <div className="page">
      <div className="page-head">
        <div>
          <h1>{title}</h1>
          {sub && <p className="muted">{sub}</p>}
        </div>
        <div className="row gap">{actions}</div>
      </div>
      {children}
    </div>
  );
}

export function Card({ title, actions, children, className = '' }: { title?: string; actions?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={`card ${className}`}>
      {(title || actions) && (
        <div className="card-head">
          {title && <h3>{title}</h3>}
          <div className="row gap">{actions}</div>
        </div>
      )}
      {children}
    </section>
  );
}

export function Stat({ label: l, value, hint, tone }: { label: string; value: ReactNode; hint?: string; tone?: 'teal' | 'amber' | 'red' | 'navy' }) {
  return (
    <div className={`stat ${tone ?? ''}`}>
      <span>{l}</span>
      <strong>{value}</strong>
      {hint && <small>{hint}</small>}
    </div>
  );
}

const tones: Record<string, string> = {
  active: 'green', confirmed: 'green', verified: 'green', paid: 'green', approved: 'green', delivered: 'green', closed: 'green', converted: 'green',
  pending: 'amber', submitted: 'amber', draft: 'amber', qualified: 'amber', new: 'amber', reserved: 'amber', contacted: 'blue',
  suspended: 'red', terminated: 'red', rejected: 'red', cancelled: 'red', returned: 'red', failed: 'red', reversed: 'red',
  not_submitted: 'grey', A: 'blue', B: 'teal', B2B: 'navy', B2C: 'teal',
};

export function Badge({ value }: { value?: string | null }) {
  if (!value) return <span className="badge grey">—</span>;
  return <span className={`badge ${tones[value] ?? 'grey'}`}>{label(value)}</span>;
}

export function Modal({ open, title, onClose, children, wide }: { open: boolean; title: string; onClose: () => void; children: ReactNode; wide?: boolean }) {
  useEffect(() => {
    const k = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', k);
    return () => window.removeEventListener('keydown', k);
  }, [onClose]);
  if (!open) return null;
  return (
    <div className="modal-bg" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className={`modal ${wide ? 'wide' : ''}`} role="dialog" aria-modal="true" aria-label={title}>
        <div className="modal-head">
          <h3>{title}</h3>
          <button className="icon-btn" onClick={onClose} aria-label="Close"><X size={18} /></button>
        </div>
        {children}
      </div>
    </div>
  );
}

export function Field({ label: l, children, hint }: { label: string; children: ReactNode; hint?: string }) {
  return (
    <label className="field">
      <span>{l}</span>
      {children}
      {hint && <small className="muted">{hint}</small>}
    </label>
  );
}

export function Empty({ text = 'Nothing here yet.' }: { text?: string }) {
  return <div className="empty">{text}</div>;
}

export function Spinner() {
  return <div className="spinner" aria-label="Loading" />;
}

export function Pager({ page, setPage, hasMore }: { page: number; setPage: (n: number) => void; hasMore: boolean }) {
  return (
    <div className="pager">
      <button className="btn ghost sm" disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</button>
      <span>Page {page + 1}</span>
      <button className="btn ghost sm" disabled={!hasMore} onClick={() => setPage(page + 1)}>Next</button>
    </div>
  );
}

// toasts
type Toast = { id: number; text: string; kind: 'ok' | 'err' };
const ToastCtx = createContext<(text: string, kind?: 'ok' | 'err') => void>(() => {});
export const useToast = () => useContext(ToastCtx);

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Toast[]>([]);
  const push = useCallback((text: string, kind: 'ok' | 'err' = 'ok') => {
    const id = Date.now() + Math.random();
    setItems((x) => [...x, { id, text, kind }]);
    setTimeout(() => setItems((x) => x.filter((t) => t.id !== id)), 4000);
  }, []);
  return (
    <ToastCtx.Provider value={push}>
      {children}
      <div className="toasts">
        {items.map((t) => <div key={t.id} className={`toast ${t.kind}`}>{t.text}</div>)}
      </div>
    </ToastCtx.Provider>
  );
}

// run an async action with a toast on failure / success
export function useAction() {
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  const run = useCallback(async (fn: () => Promise<unknown>, ok?: string) => {
    setBusy(true);
    try {
      await fn();
      if (ok) toast(ok);
      return true;
    } catch (e: any) {
      toast(e?.message ?? 'Something went wrong', 'err');
      return false;
    } finally {
      setBusy(false);
    }
  }, [toast]);
  return { run, busy };
}

export function useLoad<T>(fn: () => Promise<T>, deps: unknown[] = []) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    let alive = true;
    setLoading(true);
    fn().then((d) => alive && (setData(d), setError(null))).catch((e) => alive && setError(e.message)).finally(() => alive && setLoading(false));
    return () => { alive = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, tick]);
  return { data, error, loading, reload: () => setTick((t) => t + 1) };
}

export function Loadable({ loading, error, children }: { loading: boolean; error: string | null; children: ReactNode }) {
  if (loading) return <Spinner />;
  if (error) return <div className="alert err">{error}</div>;
  return <>{children}</>;
}
