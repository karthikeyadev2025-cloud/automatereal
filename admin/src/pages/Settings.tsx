import { X } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { inr, num } from '../lib/format';
import { Card, Loadable, Page, useAction, useLoad } from '../components/ui';

type Kind = 'percent' | 'money' | 'bv' | 'number' | 'bool' | 'select' | 'tiers' | 'slabs' | 'fields' | 'rank' | 'text' | 'lines' | 'settlement';
type Def = { key: string; label: string; help?: string; kind: Kind; options?: [string, string][]; fields?: [string, string][] };

const sections: { title: string; note?: string; superOnly?: boolean; items: Def[] }[] = [
  {
    title: 'General rules',
    items: [
      { key: 'first_sale_must_be_b2b', label: 'First purchase must be B2B', kind: 'bool', help: 'B2C sales unlock after the first B2B purchase is confirmed.' },
      { key: 'qualification_required', label: 'Qualification wallet', kind: 'bool', help: 'Hold earnings as reserved until the consultant makes the first B2B purchase.' },
      { key: 'auto_confirm_orders', label: 'Auto confirm orders', kind: 'bool', help: 'Off = admin confirms payment before BV and earnings are posted.' },
      { key: 'activate_on_kyc', label: 'Activate on KYC approval', kind: 'bool' },
      { key: 'sponsor_must_be_active', label: 'Only active consultants can sponsor', kind: 'bool', help: 'A sponsor ID works only after that consultant is KYC approved and active. Stops people from creating dummy accounts to sponsor themselves.' },
      { key: 'unverified_purge_days', label: 'Remove sign-ups without KYC after (days)', kind: 'number', help: 'New members get their place in the team only after KYC approval. Sign-ups that never submit KYC are removed after this many days. 0 = never remove.' },
      { key: 'unique_pan_and_bank', label: 'One PAN and one bank account per consultant', kind: 'bool', help: 'KYC is refused when the PAN or bank account is already on another consultant account.' },
      { key: 'rb_points_preload', label: 'RB Points preload', kind: 'number', help: 'Points every consultant gets once when the account becomes active. 1 RB Point = ₹1. Set 0 to stop.' },
    ],
  },
  {
    title: 'B2B · Binary plan',
    note: 'Consultant buys at DP. BV goes up the binary tree to Team A / Team B and is matched every week.',
    items: [
      { key: 'dp_basis', label: 'How DP is worked out', kind: 'select', options: [['dve_markup', 'DVE price + markup %'], ['mrp_discount', 'MRP minus discount %']], help: 'Applies to every product without its own fixed DP. Products without a DVE price use the DVE settlement % of MRP.' },
      { key: 'dp_markup_percent', label: 'Markup on DVE price (DP = DVE price + %)', kind: 'percent', help: 'Used when DP is worked out from the DVE price. DP never goes above MRP.' },
      { key: 'b2b_dp_discount_percent', label: 'Discount (DP = MRP − %)', kind: 'percent', help: 'Used only when DP is worked out from MRP.' },
      { key: 'b2b_bv_percent', label: 'B2B BV, % of DP', kind: 'percent', help: 'Used when a product has no fixed B2B BV.' },
      { key: 'bv_includes_gst', label: 'Work out BV on prices including GST', kind: 'bool', help: 'Ticked: BV is a % of the price with GST. Unticked: GST is taken out first.' },
      { key: 'referral_percent', label: 'Referral commission, % of BV', kind: 'percent', help: 'Paid to the direct sponsor.' },
      { key: 'referral_on', label: 'Referral paid on', kind: 'select', options: [['every', 'Every B2B purchase'], ['first', 'First B2B purchase only']] },
      { key: 'matching_tiers', label: 'Matching bonus by direct sponsors', kind: 'tiers', help: 'Weekly: smaller team BV × %. Below the first tier there is no matching and BV stays in carry forward.' },
      { key: 'matching_direct_rule', label: 'Directs that count', kind: 'select', options: [['qualified', 'Only directs who made a B2B purchase'], ['any', 'All active directs']] },
      { key: 'matching_requires_each_leg', label: 'Need a direct on both Team A and Team B', kind: 'bool' },
      { key: 'binary_weekly_cap', label: 'Weekly matching cap (0 = no cap)', kind: 'money' },
      { key: 'carry_forward_max', label: 'Carry forward limit per team (0 = unlimited)', kind: 'bv' },
      { key: 'direct_sale_percent_b2b', label: 'Extra direct earning to buyer on B2B, % of sale', kind: 'percent', help: 'Not in the plan, keep 0 unless needed.' },
    ],
  },
  {
    title: 'B2C · Customer sales',
    note: 'Customer pays MRP. Seller earns retail margin, personal commission and demo expenses; uplines earn rank difference income.',
    items: [
      { key: 'b2c_bv_percent', label: 'B2C BV, % of MRP', kind: 'percent', help: 'Used when a product has no fixed B2C BV.' },
      { key: 'retail_margin_percent', label: 'Retail margin, % of sale after GST', kind: 'percent' },
      { key: 'personal_commission_percent', label: 'Personal commission, % of BV', kind: 'percent' },
      { key: 'demo_expense_percent', label: 'Demo expenses, % of BV', kind: 'percent' },
      { key: 'performance_slabs', label: 'Performance bonus slabs', kind: 'slabs', help: 'Extra % on the month\'s personal B2C BV, slab picked from cumulative BV of the window.' },
      { key: 'performance_window_months', label: 'Performance window (months)', kind: 'number' },
      { key: 'rank_bv_includes_b2b', label: 'Count B2B BV towards ranks', kind: 'bool' },
    ],
  },
  {
    title: 'Company pools (monthly)',
    items: [
      { key: 'royalty_pool_percent', label: 'Royalty pool, % of company BV', kind: 'percent' },
      { key: 'royalty_pool_basis', label: 'Royalty pool based on', kind: 'select', options: [['all', 'Total company BV (B2B + B2C)'], ['b2c', 'B2C BV only']] },
      { key: 'royalty_pool_min_rank', label: 'Shared equally by rank and above', kind: 'rank' },
      { key: 'experience_pool_percent', label: 'Experience centre pool, % of B2C BV', kind: 'percent', help: 'Shared equally by consultants marked as Experience Centre.' },
    ],
  },
  {
    title: 'EMI support & payouts',
    items: [
      { key: 'emi_max_claims', label: 'Maximum EMI claims (months)', kind: 'number' },
      { key: 'tds_percent', label: 'TDS on payouts', kind: 'percent' },
      { key: 'admin_charge_percent', label: 'Admin charge on payouts', kind: 'percent' },
      { key: 'min_payout', label: 'Minimum payout', kind: 'money' },
    ],
  },
  {
    title: 'Technology fee',
    note: 'The software partner\'s agreed fee. Worked out on every confirmed order and added to the statement under System → Technology fee. Only super admins see it.',
    superOnly: true,
    items: [
      { key: 'tech_fee_enabled', label: 'Charge the technology fee', kind: 'bool', help: 'Turn on once the agreement with the technology partner is signed.' },
      { key: 'tech_fee_partner', label: 'Technology partner', kind: 'text' },
      { key: 'tech_fee_basis', label: 'Fee worked out on', kind: 'select', options: [['margin', 'Company margin (order total − DVE price)'], ['order', 'Full order total']] },
      { key: 'tech_fee_percent', label: 'Fee %', kind: 'percent' },
      { key: 'tech_fee_monthly', label: 'Fixed monthly fee (₹)', kind: 'number', help: 'Charged on the 1st for the month before. 0 = none.' },
      { key: 'tech_fee_partner_consultant', label: 'Partner consultant ID for RB Points payments', kind: 'text', help: 'Only needed if the fee is paid as RB Points.' },
    ],
  },
  {
    title: 'Quotes, invoices & DVE Automation',
    note: 'Tax invoices are issued in DVE Automation\'s name. Every quote and invoice is emailed to the DVE email below.',
    items: [
      { key: 'dve_company', label: 'DVE Automation (seller on invoices)', kind: 'fields', fields: [['name', 'Legal name'], ['gstin', 'GSTIN'], ['address', 'Address'], ['state', 'State'], ['state_code', 'State code'], ['email', 'Email for quotes & invoices'], ['phone', 'Phone'], ['bank_name', 'Bank account name'], ['bank_account_no', 'Account number'], ['bank_ifsc', 'IFSC'], ['bank_branch', 'Branch']] },
      { key: 'dve_settlement', label: 'What Real Automation owes DVE per dispatched order', kind: 'settlement', help: 'Cost price uses the DVE price on each product; products without one fall back to the % of DP.' },
      { key: 'invoice_prefix', label: 'Invoice number prefix', kind: 'text', help: 'e.g. DVE → DVE/26-27/00001' },
      { key: 'quote_validity_days', label: 'Quote valid for (days)', kind: 'number' },
      { key: 'email_copy_to_client', label: 'Email a copy to the client', kind: 'bool', help: 'When the client email is given on the quote.' },
      { key: 'quote_terms', label: 'Terms on every quote', kind: 'lines', help: 'One term per line.' },
    ],
  },
  {
    title: 'Company & support',
    items: [
      { key: 'support_contact', label: 'Support contact in the app', kind: 'fields', fields: [['phone', 'Phone'], ['whatsapp', 'WhatsApp'], ['email', 'Email']] },
      { key: 'company', label: 'Company details', kind: 'fields', fields: [['name', 'Legal name'], ['address', 'Address'], ['gstin', 'GSTIN']] },
    ],
  },
];

const known = new Set(sections.flatMap((s) => s.items.map((i) => i.key)));

export default function Settings() {
  const { admin } = useAuth();
  const { run, busy } = useAction();
  const { data, loading, error, reload } = useLoad(async () => {
    const [s, r] = await Promise.all([
      supabase.from('settings').select('*').order('key'),
      supabase.from('ranks').select('code,name,percent').order('sort'),
    ]);
    if (s.error) throw s.error;
    return { settings: s.data ?? [], ranks: r.data ?? [] };
  });
  const [draft, setDraft] = useState<Record<string, any>>({});
  const original = useMemo(() => Object.fromEntries((data?.settings ?? []).map((s: any) => [s.key, s.value])), [data]);
  useEffect(() => { setDraft(structuredClone(original)); }, [original]);

  const canEdit = admin?.role === 'super_admin';
  const set = (k: string, v: any) => setDraft((d) => ({ ...d, [k]: v }));
  const changed = Object.keys(draft).filter((k) => JSON.stringify(draft[k]) !== JSON.stringify(original[k]));

  async function save() {
    const ok = await run(async () => {
      for (const k of changed) {
        const { error } = await supabase.from('settings').upsert({ key: k, value: draft[k], updated_at: new Date().toISOString() });
        if (error) throw error;
        await supabase.from('audit_log').insert({ actor_id: admin?.user_id, action: 'settings.update', entity: 'settings', entity_id: k, detail: { from: original[k], to: draft[k] } });
      }
    }, `${changed.length} setting(s) saved`);
    if (ok) reload();
  }

  const field = (d: Def) => {
    const v = draft[d.key];
    const dis = !canEdit;
    switch (d.kind) {
      case 'bool':
        return <label className="switch"><input type="checkbox" disabled={dis} checked={!!v} onChange={(e) => set(d.key, e.target.checked)} /><span>{v ? 'On' : 'Off'}</span></label>;
      case 'select':
        return <select disabled={dis} value={v ?? ''} onChange={(e) => set(d.key, e.target.value)}>{d.options!.map(([val, l]) => <option key={val} value={val}>{l}</option>)}</select>;
      case 'rank':
        return <select disabled={dis} value={v ?? ''} onChange={(e) => set(d.key, e.target.value)}>{(data?.ranks ?? []).map((r: any) => <option key={r.code} value={r.code}>{r.name} ({r.percent}%)</option>)}</select>;
      case 'tiers':
        return <RowsEditor disabled={dis} rows={v ?? []} onChange={(x) => set(d.key, x)} cols={[['min_directs', 'Direct sponsors (min)'], ['percent', 'Matching %']]}
          preview={(r) => `${r.min_directs}+ directs → ${r.percent}%`} />;
      case 'slabs':
        return <RowsEditor disabled={dis} rows={v ?? []} onChange={(x) => set(d.key, x)} cols={[['bv', 'Cumulative BV (min)'], ['percent', 'Bonus %']]}
          preview={(r) => `${num(r.bv)} BV → +${r.percent}%`} />;
      case 'text':
        return <input disabled={dis} value={v ?? ''} onChange={(e) => set(d.key, e.target.value)} />;
      case 'lines':
        return <textarea disabled={dis} rows={6} value={Array.isArray(v) ? v.join('\n') : ''} onChange={(e) => set(d.key, e.target.value.split('\n').map((x) => x.trim()).filter(Boolean))} />;
      case 'settlement':
        return (
          <div className="mini-grid">
            <label className="field"><span>Mode</span>
              <select disabled={dis} value={v?.mode ?? 'cost_price'} onChange={(e) => set(d.key, { ...(v ?? {}), mode: e.target.value })}>
                <option value="cost_price">DVE price per product</option>
                <option value="dp_percent">Percent of DP</option>
                <option value="full_dp">Full DP</option>
              </select>
            </label>
            <label className="field"><span>Percent of DP</span>
              <input type="number" step="any" disabled={dis} value={v?.percent ?? 65} onChange={(e) => set(d.key, { ...(v ?? {}), percent: Number(e.target.value) })} />
            </label>
            <label className="field"><span>DVE price list</span>
              <select disabled={dis} value={v?.gst_extra ? 'extra' : 'incl'} onChange={(e) => set(d.key, { ...(v ?? {}), gst_extra: e.target.value === 'extra' })}>
                <option value="incl">GST included</option><option value="extra">GST extra (added on top)</option>
              </select>
            </label>
          </div>
        );
      case 'fields':
        return (
          <div className="mini-grid">
            {d.fields!.map(([f, l]) => (
              <label key={f} className="field"><span>{l}</span><input disabled={dis} value={v?.[f] ?? ''} onChange={(e) => set(d.key, { ...(v ?? {}), [f]: e.target.value })} /></label>
            ))}
          </div>
        );
      default:
        return (
          <div className="unit-input">
            {d.kind === 'money' && <span>₹</span>}
            <input type="number" step="any" disabled={dis} value={v ?? ''} onChange={(e) => set(d.key, e.target.value === '' ? 0 : Number(e.target.value))} />
            {d.kind === 'percent' && <span>%</span>}
            {d.kind === 'bv' && <span>BV</span>}
          </div>
        );
    }
  };

  const others = (data?.settings ?? []).filter((s: any) => !known.has(s.key));

  return (
    <Page
      title="Compensation plan"
      sub="Every percentage, slab and rule of the Real Automation plan. Changes apply from the next order, weekly closing or monthly closing."
      actions={canEdit && <button className="btn" disabled={busy || !changed.length} onClick={save}>{changed.length ? `Save ${changed.length} change(s)` : 'Saved'}</button>}
    >
      {!canEdit && <div className="alert">Only a super admin can change the plan.</div>}
      <div className="alert">Ranks are edited in <Link to="/ranks">Ranks</Link>. Kit, car down payment and EMI slabs are in <Link to="/rewards">Rewards</Link>.</div>
      <Loadable loading={loading} error={error}>
        {sections.filter((s) => !s.superOnly || canEdit).map((s) => (
          <Card key={s.title} title={s.title}>
            {s.note && <p className="muted" style={{ marginTop: -6 }}>{s.note}</p>}
            <div className="settings">
              {s.items.map((d) => (
                <div key={d.key} className="setting">
                  <div><b>{d.label}</b>{d.help && <small className="muted">{d.help}</small>}</div>
                  <div>{field(d)}</div>
                </div>
              ))}
            </div>
          </Card>
        ))}
        {others.length > 0 && (
          <Card title="Other">
            <div className="settings">
              {others.map((s: any) => (
                <div key={s.key} className="setting">
                  <div><b>{s.label ?? s.key}</b><code>{s.key}</code></div>
                  <input disabled={!canEdit} defaultValue={JSON.stringify(s.value)} onBlur={(e) => { try { set(s.key, JSON.parse(e.target.value)); } catch { alert('Not valid'); } }} />
                </div>
              ))}
            </div>
          </Card>
        )}
        <Card title="Example with current values">
          <Example d={draft} />
        </Card>
      </Loadable>
    </Page>
  );
}

function RowsEditor({ rows, onChange, cols, preview, disabled }: {
  rows: any[]; onChange: (r: any[]) => void; cols: [string, string][]; preview: (r: any) => string; disabled?: boolean;
}) {
  const sorted = rows;
  const upd = (i: number, k: string, v: string) => onChange(sorted.map((r, j) => (j === i ? { ...r, [k]: Number(v) } : r)));
  return (
    <div className="rows-editor">
      <table className="table">
        <thead><tr>{cols.map(([, l]) => <th key={l}>{l}</th>)}<th></th></tr></thead>
        <tbody>
          {sorted.map((r, i) => (
            <tr key={i}>
              {cols.map(([k]) => <td key={k}><input type="number" step="any" disabled={disabled} value={r[k] ?? ''} onChange={(e) => upd(i, k, e.target.value)} /></td>)}
              <td className="r">{!disabled && <button className="icon-btn" aria-label="Remove" onClick={() => onChange(sorted.filter((_, j) => j !== i))}><X size={16} /></button>}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {!disabled && <button className="btn ghost sm" onClick={() => onChange([...sorted, Object.fromEntries(cols.map(([k]) => [k, 0]))])}>Add row</button>}
      <small className="muted">{sorted.map(preview).join(' · ')}</small>
    </div>
  );
}

function Example({ d }: { d: Record<string, any> }) {
  const mrp = 60000;
  const gst = 18;
  const dp = (d.dp_basis ?? 'mrp_discount') === 'dve_markup'
    ? Math.min(mrp, Math.round(mrp * (d.dve_settlement?.percent ?? 65) / 100 * (1 + (d.dp_markup_percent ?? 20) / 100)))
    : Math.round(mrp * (1 - (d.b2b_dp_discount_percent ?? 15) / 100));
  const g = (d.bv_includes_gst ?? true) ? 1 : 1 + gst / 100;
  const bvB2b = Math.round((dp / g) * (d.b2b_bv_percent ?? 40) / 100);
  const bvB2c = Math.round((mrp / g) * (d.b2c_bv_percent ?? 5) / 100);
  const tiers: any[] = d.matching_tiers ?? [];
  const top = tiers.length ? tiers[tiers.length - 1].percent : 0;
  return (
    <div className="grid-2">
      <div className="kv">
        <div><span>Product MRP (GST {gst}%)</span><b>{inr(mrp)}</b></div>
        <div><span>B2B price (DP)</span><b>{inr(dp)}</b></div>
        <div><span>B2B BV</span><b>{num(bvB2b)} BV</b></div>
        <div><span>Sponsor referral</span><b>{inr(bvB2b * (d.referral_percent ?? 10) / 100)}</b></div>
        <div><span>Matching on 1,00,000 BV at top tier</span><b>{inr(100000 * top / 100)}</b></div>
      </div>
      <div className="kv">
        <div><span>B2C sale at MRP</span><b>{inr(mrp)}</b></div>
        <div><span>B2C BV</span><b>{num(bvB2c)} BV</b></div>
        <div><span>Retail margin</span><b>{inr((mrp / (1 + gst / 100)) * (d.retail_margin_percent ?? 15) / 100)}</b></div>
        <div><span>Personal commission</span><b>{inr(bvB2c * (d.personal_commission_percent ?? 20) / 100)}</b></div>
        <div><span>Demo expenses</span><b>{inr(bvB2c * (d.demo_expense_percent ?? 3) / 100)}</b></div>
      </div>
    </div>
  );
}
