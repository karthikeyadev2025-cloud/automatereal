import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { num } from '../lib/format';
import { Badge, Card, Loadable, Page, useLoad } from '../components/ui';

export default function Genealogy() {
  const { id } = useParams();
  const nav = useNavigate();
  const [from, setFrom] = useState(1);
  const [find, setFind] = useState('');
  const { data, loading, error } = useLoad(() => rpc('team_levels', { p_root: id ?? null, p_from_level: from, p_levels: 6 }), [id, from]);

  async function jump() {
    const s = find.trim().toUpperCase();
    if (!s) return;
    const { data } = await supabase.from('consultants').select('id').or(`code.eq.${s},phone.eq.${s}`).maybeSingle();
    if (data) { setFrom(1); nav(`/genealogy/${data.id}`); } else alert('No consultant with that ID or mobile');
  }

  const root = data?.root;

  return (
    <Page
      title="Genealogy"
      sub="Binary tree, six levels at a time. Click a consultant to make them the top."
      actions={<div className="row gap">
        <input className="search sm" placeholder="Consultant ID or mobile" value={find} onChange={(e) => setFind(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && jump()} />
        <button className="btn ghost" onClick={jump}>Go</button>
        <button className="btn ghost" onClick={() => { setFrom(1); nav('/genealogy'); }}>Company root</button>
      </div>}
    >
      <Loadable loading={loading} error={error}>
        {root && (
          <>
            <Card>
              <div className="tree-root">
                <div>
                  <h2>{root.name}</h2>
                  <p className="muted">{root.code} · sponsor {root.sponsor ?? '—'}</p>
                  <Badge value={root.status} />
                </div>
                <div className="tree-counts">
                  <div><span>Team A</span><b>{num(root.a)}</b></div>
                  <div><span>Team B</span><b>{num(root.b)}</b></div>
                  <div><span>Total below</span><b>{num(root.below)}</b></div>
                </div>
                <Link className="btn ghost sm" to={`/consultants/${root.id}`}>Open profile</Link>
              </div>
            </Card>

            {data.levels.map((lv: any) => (
              <div key={lv.level} className="level">
                <h4>Level {lv.level} · {num(lv.occupied)} of {num(lv.capacity)} positions occupied</h4>
                <div className="level-grid">
                  {lv.members.map((m: any) => (
                    <button key={m.id} className={`node leg-${m.leg}`} onClick={() => { setFrom(1); nav(`/genealogy/${m.id}`); }}>
                      <b>{m.name}</b>
                      <span className="muted small">{m.code}</span>
                      <span className="small">Position {m.position} · Team {m.leg}</span>
                      <Badge value={m.status} />
                    </button>
                  ))}
                  {lv.occupied > lv.members.length && <div className="muted small">+{num(lv.occupied - lv.members.length)} more</div>}
                  {!lv.members.length && <div className="muted small">Empty</div>}
                </div>
              </div>
            ))}

            <div className="row gap center">
              {from > 1 && <button className="btn ghost" onClick={() => setFrom(Math.max(1, from - 6))}>Previous 6 levels</button>}
              {data.has_more && <button className="btn" onClick={() => setFrom(from + 6)}>Load next 6 levels</button>}
            </div>
          </>
        )}
      </Loadable>
    </Page>
  );
}
