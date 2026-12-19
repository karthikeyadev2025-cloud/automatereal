// Consultant sign-up and sign-in on the website. Mobile number is the login ID (same as the app).
(function () {
  const cfg = window.RA_CONFIG || {};
  const $ = (s) => document.querySelector(s);
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const inr = (n) => '₹' + Number(n || 0).toLocaleString('en-IN', { maximumFractionDigits: 2 });
  const num = (n) => Number(n || 0).toLocaleString('en-IN', { maximumFractionDigits: 0 });
  const digits = (v) => String(v || '').replace(/\D/g, '').slice(-10);
  const headers = (token) => ({ apikey: cfg.SUPABASE_ANON_KEY, Authorization: `Bearer ${token || cfg.SUPABASE_ANON_KEY}`, 'Content-Type': 'application/json' });
  const KEY = 'ra_session';

  async function rpc(fn, body, token) {
    const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/rpc/${fn}`, { method: 'POST', headers: headers(token), body: JSON.stringify(body || {}) });
    const d = await r.json().catch(() => null);
    if (!r.ok) throw new Error((d && (d.message || d.error)) || 'Something went wrong');
    return d;
  }

  async function signIn(mobile, password) {
    const r = await fetch(`${cfg.SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST', headers: headers(), body: JSON.stringify({ email: `${digits(mobile)}@m.realautomation.in`, password }),
    });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(d.error_code === 'invalid_credentials' || d.error === 'invalid_grant' ? 'Wrong mobile number or password' : (d.msg || d.error_description || 'Could not sign in'));
    const s = { token: d.access_token, refresh: d.refresh_token, exp: Date.now() + (d.expires_in - 60) * 1000 };
    sessionStorage.setItem(KEY, JSON.stringify(s));
    return s;
  }

  async function session() {
    let s = null;
    try { s = JSON.parse(sessionStorage.getItem(KEY)); } catch (_) { s = null; }
    if (!s) return null;
    if (Date.now() < s.exp) return s;
    const r = await fetch(`${cfg.SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`, { method: 'POST', headers: headers(), body: JSON.stringify({ refresh_token: s.refresh }) });
    if (!r.ok) { sessionStorage.removeItem(KEY); return null; }
    const d = await r.json();
    s = { token: d.access_token, refresh: d.refresh_token, exp: Date.now() + (d.expires_in - 60) * 1000 };
    sessionStorage.setItem(KEY, JSON.stringify(s));
    return s;
  }

  function msg(el, text, ok) { el.textContent = text; el.className = 'form-msg ' + (ok ? 'ok' : 'err'); }

  async function appLinks() {
    try {
      const r = await rpc('app_info');
      document.querySelectorAll('[data-app]').forEach((a) => {
        const url = a.dataset.app === 'ios' ? r.ios_url : (r.apk_url || r.play_url);
        if (url) { a.href = url; a.hidden = false; } else if (a.dataset.app === 'ios') { a.hidden = true; }
      });
      const v = document.getElementById('appVersion');
      if (v && r.latest_version) v.textContent = 'Version ' + r.latest_version;
    } catch (_) { /* links stay as they are */ }
  }
  appLinks();
  document.querySelectorAll('[data-admin]').forEach((a) => { if (cfg.ADMIN_URL) a.href = cfg.ADMIN_URL; });

  // ---------------------------------------------------------------- register
  const reg = document.getElementById('regForm');
  if (reg) {
    const sponsor = reg.elements.sponsor_code;
    const hint = document.getElementById('sponsorHint');
    let sponsorOk = false, t;
    const ref = new URLSearchParams(location.search).get('ref');
    if (ref) sponsor.value = ref;
    const check = () => {
      clearTimeout(t);
      t = setTimeout(async () => {
        const v = sponsor.value.replace(/\s/g, '').toUpperCase();
        if (/^\d+$/.test(v)) { hint.textContent = 'Enter the sponsor ID (starts with RA), not a mobile number'; hint.className = 'hint err'; sponsorOk = false; return; }
        if (v.length < 6) { hint.textContent = ''; sponsorOk = false; return; }
        try {
          const r = await rpc('check_sponsor', { p_code: v });
          sponsorOk = !!r.ok;
          hint.textContent = r.ok ? `Sponsor: ${r.name} (${r.code})` : 'No active consultant with this sponsor ID';
          hint.className = 'hint ' + (r.ok ? 'ok' : 'err');
        } catch (_) { /* ignore */ }
      }, 400);
    };
    sponsor.addEventListener('input', check);
    if (ref) check();

    reg.addEventListener('submit', async (e) => {
      e.preventDefault();
      const out = document.getElementById('regMsg');
      const f = Object.fromEntries(new FormData(reg).entries());
      if (!sponsorOk) return msg(out, 'Enter a valid sponsor ID');
      if (!/^[6-9]\d{9}$/.test(digits(f.phone))) return msg(out, 'Enter a valid 10 digit mobile number');
      if (String(f.password).length < 8) return msg(out, 'Password must have at least 8 characters');
      if (f.password !== f.password2) return msg(out, 'Passwords do not match');
      if (!reg.elements.agree.checked) return msg(out, 'Please accept the terms to continue');
      const btn = reg.querySelector('button[type=submit]');
      btn.disabled = true; btn.textContent = 'Creating your profile…';
      try {
        const r = await fetch(`${cfg.SUPABASE_URL}/functions/v1/register`, {
          method: 'POST', headers: headers(),
          body: JSON.stringify({ sponsor_code: String(f.sponsor_code).replace(/\s/g, '').toUpperCase(), leg: f.leg || null, full_name: f.full_name, phone: digits(f.phone),
                                 email: f.email, city: f.city, state: f.state, password: f.password }),
        });
        const d = await r.json().catch(() => ({}));
        if (!r.ok || d.error) throw new Error(d.error || 'Could not create the profile. Please try again.');
        await signIn(f.phone, f.password);
        location.href = 'login.html?welcome=1';
      } catch (err) {
        msg(out, err.message);
        btn.disabled = false; btn.textContent = 'Create profile';
      }
    });
  }

  // ---------------------------------------------------------------- login + dashboard
  const login = document.getElementById('loginForm');
  if (login) {
    const view = document.getElementById('dash');
    const box = document.getElementById('loginBox');

    async function showDash(s) {
      box.hidden = true; view.hidden = false;
      view.innerHTML = '<p class="muted">Loading your account…</p>';
      try {
        const [d, pts] = await Promise.all([rpc('my_dashboard', {}, s.token), rpc('my_points', { p_limit: 5 }, s.token).catch(() => ({ balance: 0 }))]);
        const c = d.consultant || {}, w = d.wallet || {}, wk = d.week || {}, team = d.team || {};
        const link = `${location.origin}/register.html?ref=${encodeURIComponent(c.code)}`;
        const welcome = new URLSearchParams(location.search).get('welcome');
        view.innerHTML = `
          ${welcome ? '<div class="note ok">Your profile is created. Complete KYC in the app to activate your account.</div>' : ''}
          <div class="dash-head">
            <div><small>Welcome</small><h1>${esc(c.full_name)}</h1><span>Consultant ID <b>${esc(c.code)}</b> · ${esc(c.phone)}</span></div>
            <span class="pill ${c.status === 'active' ? 'ok' : 'warn'}">${esc(String(c.status || '').toUpperCase())}</span>
          </div>
          <div class="dash-grid">
            <div class="tile"><small>Current balance</small><b>${inr(w.current_balance)}</b><span>Paid till date ${inr(w.paid)}</span></div>
            <div class="tile"><small>RB Points</small><b${Number(pts.balance) < 0 ? ' style="color:#C2410C"' : ''}>${num(pts.balance)}</b><span>${Number(pts.balance) < 0 ? 'Amount due ₹' + num(-Number(pts.balance)) : '1 RB Point = ₹1'}</span></div>
            <div class="tile"><small>Team A / Team B</small><b>${num(team.a)} / ${num(team.b)}</b><span>${num(team.direct)} direct referrals</span></div>
            <div class="tile"><small>This week's BV</small><b>${num(wk.team_a)} / ${num(wk.team_b)}</b><span>Left / right · carry ${num((d.carry || {}).a)} / ${num((d.carry || {}).b)}</span></div>
            <div class="tile"><small>Rank</small><b>${esc((d.rank || {}).name || '—')}</b><span>Matching ${num((d.matching || {}).percent)}%</span></div>
            <div class="tile"><small>KYC</small><b>${esc(String(c.kyc_status || 'pending').replace('_', ' '))}</b><span>${c.qualified ? 'First purchase done' : 'First B2B purchase pending'}</span></div>
          </div>
          <div class="dash-card" id="priceCard">
            <div class="price-head"><h3>Price list</h3><input type="search" id="priceSearch" placeholder="Search products" aria-label="Search products"></div>
            <p class="muted">MRP includes GST. DP is your dealer price. Pay with RB Points in the app (1 RB Point = ₹1).</p>
            <div class="price-wrap"><table class="price-table"><thead><tr><th>Product</th><th>MRP</th><th>DP</th><th>BV</th></tr></thead><tbody id="priceRows"><tr><td colspan="4" class="muted">Loading prices…</td></tr></tbody></table></div>
          </div>
          <div class="dash-card">
            <h3>Invite to your team</h3>
            <div class="refrow"><input readonly value="${esc(link)}" id="refLink"><button class="btn btn-sm" id="copyRef" type="button">Copy</button>
            <a class="btn btn-sm btn-line" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent(`Join my Real Automation team: ${link}`)}">WhatsApp</a></div>
          </div>
          <div class="dash-card">
            <h3>Sales, quotes and payouts are in the app</h3>
            <p class="muted">Create quotes for clients, buy with RB Points, follow up leads, track dispatch and LR numbers, and submit KYC from the Real Automation app.</p>
            <div class="cta-row"><a class="btn" data-app="android" href="#">Download the Android app</a><a class="btn btn-line" data-app="ios" href="#" hidden>iPhone app</a></div>
            <small class="muted" id="appVersion"></small>
          </div>
          <p><button class="btn btn-line btn-sm" id="logout" type="button">Sign out</button></p>`;
        appLinks();
        loadPrices(s.token);
        document.getElementById('copyRef').onclick = () => { navigator.clipboard.writeText(link); document.getElementById('copyRef').textContent = 'Copied'; };
        document.getElementById('logout').onclick = () => { sessionStorage.removeItem(KEY); location.href = 'login.html'; };
      } catch (err) {
        sessionStorage.removeItem(KEY);
        view.hidden = true; box.hidden = false;
        msg(document.getElementById('loginMsg'), /consultant|not found|null/i.test(err.message) ? 'This login is not a consultant account. Staff use the admin panel.' : err.message);
      }
    }

    async function loadPrices(token) {
      const body = document.getElementById('priceRows');
      try {
        const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/products_catalog?select=sku,name,mrp,dp,bv_b2b&is_active=eq.true&order=sort`, { headers: headers(token) });
        const list = r.ok ? await r.json() : [];
        const draw = (q) => {
          const rows = list.filter((p) => !q || (p.name + ' ' + p.sku).toLowerCase().includes(q));
          body.innerHTML = rows.length ? rows.map((p) => `<tr><td>${esc(p.name)}<small>${esc(p.sku || '')}</small></td><td>${inr(Math.round(p.mrp))}</td><td>${inr(Math.round(p.dp))}</td><td>${num(p.bv_b2b)}</td></tr>`).join('')
            : '<tr><td colspan="4" class="muted">No products found</td></tr>';
        };
        draw('');
        document.getElementById('priceSearch').oninput = (e) => draw(e.target.value.trim().toLowerCase());
      } catch (_) {
        body.innerHTML = '<tr><td colspan="4" class="muted">Could not load prices. Please refresh.</td></tr>';
      }
    }

    session().then((s) => { if (s) showDash(s); });
    login.addEventListener('submit', async (e) => {
      e.preventDefault();
      const out = document.getElementById('loginMsg');
      const f = Object.fromEntries(new FormData(login).entries());
      if (digits(f.mobile).length !== 10) return msg(out, 'Enter your 10 digit mobile number');
      const btn = login.querySelector('button[type=submit]');
      btn.disabled = true; btn.textContent = 'Signing in…';
      try {
        showDash(await signIn(f.mobile, f.password));
      } catch (err) {
        msg(out, err.message);
      } finally {
        btn.disabled = false; btn.textContent = 'Sign in';
      }
    });
    const fp = document.getElementById('forgot');
    if (fp) fp.addEventListener('click', (e) => {
      e.preventDefault();
      const m = digits(login.elements.mobile.value);
      window.open(`https://wa.me/917993775414?text=${encodeURIComponent('Hi, please reset my Real Automation password.' + (m.length === 10 ? ' My registered mobile number is ' + m + '.' : ''))}`, '_blank');
    });
  }
})();
