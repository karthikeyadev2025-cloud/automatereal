import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { dateTime, download, label, num, toCsv } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';

const MODES = ['Cash', 'PhonePe', 'Google Pay', 'UPI', 'Bank transfer'];

type Person = { id: string; code: string; full_name: string; phone: string };

export default function Points() {
  const { admin } = useAuth();
  const canEdit = admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const [q, setQ] = useState('');
  const [open, setOpen] = useState<null | 'credit' | 'debit'>(null);
  const [who, setWho] = useState<Person | null>(null);
  const [found, setFound] = useState<Person[]>([]);
  const [find, setFind] = useState('');
  const [amount, setAmount] = useState('');
  const [via, setVia] = useState('Cash');
  const [note, setNote] = useState('');

  const balances = useLoad(async () => {
    const { data, error } = await supabase.from('points_balances').select('*').order('balance', { ascending: false }).limit(500);
    if (error) throw error;
    return data ?? [];
  }, []);
  const ledger = useLoad(async () => {
    const { data, error } = await supabase.from('points_ledger')
      .select('id,amount,kind,collected_via,note,created_at,consultant:consultants(code,full_name),order:orders(order_no)')
      .order('id', { ascending: false }).limit(200);
    if (error) throw error;
    return data ?? [];
  }, []);

  const rows = (balances.data ?? []).filter((r: any) =>
    !q || `${r.code} ${r.full_name} ${r.phone}`.toLowerCase().includes(q.toLowerCase()));
  const total = (balances.data ?? []).reduce((s: number, r: any) => s + Number(r.balance), 0);
  const added = (balances.data ?? []).reduce((s: number, r: any) => s + Number(r.total_added), 0);
  const spent = (balances.data ?? []).reduce((s: number, r: any) => s + Number(r.total_spent), 0);

  async function search(text: string) {
    setFind(text);
    const t = text.trim();
    if (t.length < 2) { setFound([]); return; }
    const { data } = await supabase.from('consultants').select('id,code,full_name,phone')
      .or(`code.ilike.%${t}%,full_name.ilike.%${t}%,phone.ilike.%${t}%`).limit(8);
    setFound((data as Person[]) ?? []);
  }

  function start(kind: 'credit' | 'debit', p?: Person) {
    setOpen(kind); setWho(p ?? null); setFind(''); setFound([]); setAmount(''); setNote(''); setVia('Cash');
  }

  async function save() {
    const n = Number(amount);
    if (!who || !(n > 0)) return;
    const ok = await run(async () => {
      const { error } = await supabase.rpc('admin_points_entry', {
        p_consultant: who.id, p_amount: open === 'debit' ? -n : n,
        p_via: open === 'credit' ? via : null, p_note: note || null,
      });
      if (error) throw error;
    }, open === 'credit' ? `${num(n)} RB Points added to ${who.full_name}` : `${num(n)} RB Points deducted from ${who.full_name}`);
    if (ok) { setOpen(null); balances.reload(); ledger.reload(); }
  }

  return (
    <Page title="RB Points" sub="Internal wallet. 1 RB Point = ₹1. Every consultant gets the preload once on activation (Settings). Collect cash or PhonePe, then add points here. Consultants spend points on orders in the app."
      actions={canEdit && <>
        <button className="btn ghost" onClick={() => start('debit')}>Deduct points</button>
        <button className="btn" onClick={() => start('credit')}>Add points</button>
      </>}>
      <div className="stats-grid">
        <Stat label="Points in wallets" value={num(total)} tone="teal" hint="Owed to consultants as product value" />
        <Stat label="Points added" value={num(added)} hint="Preload plus cash and PhonePe top-ups" />
        <Stat label="Points spent on orders" value={num(spent)} tone="navy" />
        <Stat label="Wallets" value={num(balances.data?.length ?? 0)} />
      </div>

      <Card title="Balances" actions={<>
        <input placeholder="Search code, name, phone" value={q} onChange={(e) => setQ(e.target.value)} />
        <button className="btn ghost sm" onClick={() => download('rb-points-balances.csv', toCsv(rows))}>CSV</button>
      </>}>
        <Loadable loading={balances.loading} error={balances.error}>
          {!rows.length ? <Empty text="No points issued yet." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Consultant</th><th className="r">Balance</th><th className="r">Added</th><th className="r">Spent</th><th>Last activity</th>{canEdit && <th />}</tr></thead>
                <tbody>
                  {rows.map((r: any) => (
                    <tr key={r.consultant_id}>
                      <td><b>{r.full_name}</b><div className="muted small">{r.code} · {r.phone}</div></td>
                      <td className="r"><b className={Number(r.balance) < 0 ? 'neg' : ''}>{num(r.balance, 2)}</b>{Number(r.balance) < 0 && <div className="neg small">Due ₹{num(-Number(r.balance), 2)}</div>}</td>
                      <td className="r">{num(r.total_added, 2)}</td>
                      <td className="r">{num(r.total_spent, 2)}</td>
                      <td>{dateTime(r.last_activity)}</td>
                      {canEdit && <td className="r nowrap">
                        <button className="btn sm" onClick={() => start('credit', { id: r.consultant_id, code: r.code, full_name: r.full_name, phone: r.phone })}>Add</button>{' '}
                        <button className="btn ghost sm" onClick={() => start('debit', { id: r.consultant_id, code: r.code, full_name: r.full_name, phone: r.phone })}>Deduct</button>
                      </td>}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>

      <Card title="Points history">
        <Loadable loading={ledger.loading} error={ledger.error}>
          {!ledger.data?.length ? <Empty text="No entries yet." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>When</th><th>Consultant</th><th>Type</th><th className="r">Points</th><th>Details</th></tr></thead>
                <tbody>
                  {ledger.data.map((l: any) => (
                    <tr key={l.id}>
                      <td>{dateTime(l.created_at)}</td>
                      <td>{l.consultant?.full_name}<div className="muted small">{l.consultant?.code}</div></td>
                      <td>{label(l.kind)}</td>
                      <td className="r" style={{ color: Number(l.amount) < 0 ? '#C2410C' : '#0F9D6B', fontWeight: 600 }}>{Number(l.amount) > 0 ? '+' : ''}{num(l.amount, 2)}</td>
                      <td className="wrap-text">{[l.collected_via, l.order?.order_no, l.note].filter(Boolean).join(' · ')}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>

      <Modal open={!!open} title={open === 'debit' ? 'Deduct RB Points' : 'Add RB Points'} onClose={() => setOpen(null)}>
        {!who ? (
          <Field label="Consultant" hint="Search by consultant ID, name or mobile">
            <input autoFocus value={find} onChange={(e) => search(e.target.value)} placeholder="e.g. RA7K2… or 98xxxxxx" />
            {found.map((p) => (
              <button key={p.id} type="button" className="points-pick" onClick={() => setWho(p)}>
                <b>{p.full_name}</b> <span className="muted small">{p.code} · {p.phone}</span>
              </button>
            ))}
          </Field>
        ) : (
          <>
            <Field label="Consultant">
              <div className="picked"><b>{who.full_name}</b> <span className="muted small">{who.code} · {who.phone}</span>{' '}
                <button type="button" className="btn ghost sm" onClick={() => setWho(null)}>Change</button></div>
            </Field>
            <Field label="RB Points" hint="1 RB Point = ₹1">
              <input autoFocus type="number" min="1" step="1" value={amount} onChange={(e) => setAmount(e.target.value)} />
            </Field>
            {open === 'credit' && (
              <Field label="Money received by">
                <select value={via} onChange={(e) => setVia(e.target.value)}>{MODES.map((m) => <option key={m}>{m}</option>)}</select>
              </Field>
            )}
            <Field label={open === 'credit' ? 'Reference / note' : 'Reason'} hint={open === 'credit' ? 'PhonePe transaction ID, receipt no. or who collected the cash' : 'Shown to the consultant. You can deduct more than the balance: the wallet then shows a minus amount as due.'}>
              <input value={note} onChange={(e) => setNote(e.target.value)} />
            </Field>
            <button className="btn" disabled={busy || !(Number(amount) > 0) || (open === 'debit' && !note.trim())} onClick={save}>
              {open === 'debit' ? `Deduct ${amount ? num(Number(amount)) : ''} points` : `Add ${amount ? num(Number(amount)) : ''} points`}
            </button>
          </>
        )}
      </Modal>
    </Page>
  );
}
