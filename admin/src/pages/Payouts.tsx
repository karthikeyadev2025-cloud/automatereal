import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { date, download, inr, toCsv } from '../lib/format';
import { Badge, Card, Empty, Loadable, Modal, Page, useAction, useLoad } from '../components/ui';

export default function Payouts() {
  const { run, busy } = useAction();
  const [open, setOpen] = useState<any>(null);
  const { data, loading, error, reload } = useLoad(async () => (await supabase.from('payout_batches').select('*').order('created_at', { ascending: false }).limit(50)).data ?? []);

  return (
    <Page title="Payouts" sub="A batch collects every confirmed, unpaid balance of KYC-verified consultants above the minimum payout. TDS and charges come from Settings."
      actions={<button className="btn" disabled={busy} onClick={() => {
        const title = prompt('Batch title', `Payout ${new Date().toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' })}`);
        if (title) run(async () => { const r = await rpc('admin_create_payout_batch', { p_title: title }); alert(`${r.payouts} payouts added to the batch`); }).then(reload);
      }}>Create payout batch</button>}>
      <Card>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No payout batches yet." /> : (
            <table className="table">
              <thead><tr><th>Batch</th><th>Status</th><th className="r">Gross</th><th className="r">TDS</th><th className="r">Charges</th><th className="r">Net to pay</th><th></th></tr></thead>
              <tbody>
                {data.map((b: any) => (
                  <tr key={b.id}>
                    <td><b>{b.title}</b><div className="muted small">#{b.id} · {date(b.created_at)}</div></td>
                    <td><Badge value={b.status} /></td>
                    <td className="r">{inr(b.gross_total)}</td>
                    <td className="r">{inr(b.tds_total)}</td>
                    <td className="r">{inr(b.charge_total)}</td>
                    <td className="r"><b>{inr(b.net_total)}</b></td>
                    <td className="r"><button className="btn ghost sm" onClick={() => setOpen(b)}>Open</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Loadable>
      </Card>
      {open && <Batch batch={open} onClose={() => { setOpen(null); reload(); }} />}
    </Page>
  );
}

function Batch({ batch, onClose }: { batch: any; onClose: () => void }) {
  const { run, busy } = useAction();
  const [status, setStatus] = useState(batch.status);
  const { data, loading, error, reload } = useLoad(async () =>
    (await supabase.from('payouts').select('*, c:consultant_id(full_name,code,phone, kyc:kyc_details(account_holder,bank_name,account_number,ifsc,upi_id,pan_number))').eq('batch_id', batch.id).order('net', { ascending: false })).data ?? []);

  const bankFile = () => download(`payout-batch-${batch.id}.csv`, toCsv((data ?? []).filter((p: any) => p.status !== 'cancelled').map((p: any) => {
    const k = Array.isArray(p.c.kyc) ? p.c.kyc[0] : p.c.kyc;
    return {
      payout_id: p.id, consultant_id: p.c.code, name: p.c.full_name, account_holder: k?.account_holder, bank: k?.bank_name,
      account_number: k?.account_number, ifsc: k?.ifsc, upi: k?.upi_id, pan: k?.pan_number,
      gross: p.gross, tds: p.tds, charges: p.admin_charge, net: p.net, status: p.status, utr: p.utr ?? '',
    };
  })));

  return (
    <Modal open wide title={`${batch.title}`} onClose={onClose}>
      <div className="row gap between">
        <Badge value={status} />
        <div className="row gap">
          <button className="btn ghost sm" onClick={bankFile}>Bank transfer file (CSV)</button>
          {status === 'draft' && <button className="btn sm" disabled={busy} onClick={() => run(() => rpc('admin_approve_payout_batch', { p_batch: batch.id }), 'Batch approved').then((ok) => { if (ok) { setStatus('approved'); reload(); } })}>Approve batch</button>}
          {['draft', 'approved'].includes(status) && <button className="btn danger ghost sm" disabled={busy} onClick={() => confirm('Cancel batch? Balances go back to consultants.') && run(() => rpc('admin_cancel_payout_batch', { p_batch: batch.id }), 'Batch cancelled').then((ok) => ok && onClose())}>Cancel batch</button>}
        </div>
      </div>
      <Loadable loading={loading} error={error}>
        <div className="table-wrap">
          <table className="table">
            <thead><tr><th>Consultant</th><th className="r">Gross</th><th className="r">TDS</th><th className="r">Net</th><th>Status</th><th>UTR</th><th></th></tr></thead>
            <tbody>
              {(data ?? []).map((p: any) => (
                <tr key={p.id}>
                  <td><Link to={`/consultants/${p.consultant_id}`}>{p.c.full_name}</Link><div className="muted small">{p.c.code}</div></td>
                  <td className="r">{inr(p.gross)}</td>
                  <td className="r">{inr(p.tds)}</td>
                  <td className="r"><b>{inr(p.net)}</b></td>
                  <td><Badge value={p.status} />{p.failure_note && <div className="small red">{p.failure_note}</div>}</td>
                  <td>{p.utr ?? '—'}</td>
                  <td className="r">
                    {['approved', 'failed'].includes(p.status) && <div className="row gap end">
                      <button className="btn sm" disabled={busy} onClick={() => { const utr = prompt('UTR / transaction reference'); if (utr) run(() => rpc('admin_mark_payout', { p_payout: p.id, p_paid: true, p_utr: utr }), 'Marked paid').then(reload); }}>Paid</button>
                      {p.status === 'approved' && <button className="btn danger ghost sm" disabled={busy} onClick={() => { const n = prompt('Failure reason'); if (n) run(() => rpc('admin_mark_payout', { p_payout: p.id, p_paid: false, p_note: n }), 'Marked failed').then(reload); }}>Failed</button>}
                    </div>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Loadable>
    </Modal>
  );
}
