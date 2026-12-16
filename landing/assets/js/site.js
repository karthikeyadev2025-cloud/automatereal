(function () {
  const cfg = window.RA_CONFIG || {};
  const $ = (s, el = document) => el.querySelector(s);
  const $$ = (s, el = document) => [...el.querySelectorAll(s)];

  document.getElementById('yr').textContent = new Date().getFullYear();

  // mobile menu
  const burger = $('.burger');
  const menu = $('.menu');
  burger.addEventListener('click', () => {
    const open = menu.classList.toggle('open');
    burger.setAttribute('aria-expanded', open);
  });
  $$('.menu a').forEach((a) => a.addEventListener('click', () => menu.classList.remove('open')));

  // store links
  $$('.store').forEach((a) => {
    const url = a.dataset.store === 'ios' ? cfg.APP_STORE_URL : cfg.PLAY_STORE_URL;
    if (url) { a.href = url; a.target = '_blank'; a.rel = 'noopener'; }
  });

  // products: live from the catalogue, static list as fallback
  const fallback = [
    { name: "Touch 2 Switch (1 × 2-Way) · 2 Module", description: "2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/01-touch-2-switch-1-x-2-way.jpg', mrp: 8798 },
    { name: "Touch 2 Switch (1 × 16A) · 2 Module", description: "2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/02-touch-2-switch-1-x-16a.jpg', mrp: 10998 },
    { name: "Touch 2 Switch (2 × 16A) · 2 Module", description: "2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/03-touch-2-switch-2-x-16a.jpg', mrp: 11998 },
    { name: "Touch Curtain Switch · 2 Module", description: "2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/36-touch-curtain-switch.jpg', mrp: 8998 },
    { name: "Touch 2 Switch + 1 Socket · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/04-touch-2-switch-1-socket.jpg', mrp: 11798 },
    { name: "Touch 2 Switch (1 × 16A) + 1 Socket · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/05-touch-2-switch-1-x-16a-1-socket.jpg', mrp: 11898 },
    { name: "Touch 2 Switch (1 × 16A) + 16A Socket · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/06-touch-2-switch-1-x-16a-16a-socket.jpg', mrp: 12100 },
    { name: "Touch 4 Switch · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/07-touch-4-switch.jpg', mrp: 14598 },
    { name: "Touch 4 Switch + 1 Fan Regulator · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/08-touch-4-switch-1-fan-regulator.jpg', mrp: 14299 },
    { name: "Touch 2 Switch + 2 Socket · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/09-touch-2-switch-2-socket.jpg', mrp: 10349 },
    { name: "Touch 2 Switch (1 × 16A) + 2 Socket (1 × 16A) · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/10-touch-2-switch-1-x-16a-2-socket-1-x-16a.jpg', mrp: 10549 },
    { name: "Touch 4 Switch + 1 Socket · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/11-touch-4-switch-1-socket.jpg', mrp: 16799 },
    { name: "Touch 6 Switch · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/12-touch-6-switch.jpg', mrp: 18099 },
    { name: "Touch 8 Switch · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/13-touch-8-switch.jpg', mrp: 19099 },
    { name: "Touch 6 Switch + 1 Socket · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/14-touch-6-switch-1-socket.jpg', mrp: 18350 },
    { name: "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/15-touch-4-switch-1-fan-1-socket.jpg', mrp: 18799 },
    { name: "Touch 6 Switch + 1 Fan · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/16-touch-6-switch-1-fan.jpg', mrp: 22998 },
    { name: "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/17-touch-6-switch-1-fan-1-socket.jpg', mrp: 23778 },
    { name: "Touch 8 Switch + 1 Socket · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/18-touch-8-switch-1-socket.jpg', mrp: 23998 },
    { name: "Touch 4 Switch + 2 Socket · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/19-touch-4-switch-2-socket.jpg', mrp: 16898 },
    { name: "Touch 6 Switch + 2 Socket · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/20-touch-6-switch-2-socket.jpg', mrp: 21998 },
    { name: "Touch 4 Switch + 1 Fan + 1 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/21-touch-4-switch-1-fan-1-socket.jpg', mrp: 21098 },
    { name: "Touch 4 Switch + 1 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/22-touch-4-switch-1-fan-2-socket.jpg', mrp: 25698 },
    { name: "Touch 6 Switch + 1 Fan + 1 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/23-touch-6-switch-1-fan-1-socket.jpg', mrp: 25398 },
    { name: "Touch 6 Switch + 1 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/24-touch-6-switch-1-fan-2-socket.jpg', mrp: 25998 },
    { name: "Touch 8 Switch + 1 Fan + 1 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/25-touch-8-switch-1-fan-1-socket.jpg', mrp: 33398 },
    { name: "Touch 8 Switch + 1 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/26-touch-8-switch-1-fan-2-socket.jpg', mrp: 33998 },
    { name: "Touch 10 Switch + 1 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/27-touch-10-switch-1-fan-2-socket.jpg', mrp: 38998 },
    { name: "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/28-touch-8-switch-2-fan-2-socket.jpg', mrp: 35198 },
    { name: "Touch 12 Switch + 2 Fan · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/29-touch-12-switch-2-fan.jpg', mrp: 44458 },
    { name: "Touch 6 Switch + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/30-touch-6-switch-2-socket.jpg', mrp: 21798 },
    { name: "Touch 12 Switch · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/31-touch-12-switch.jpg', mrp: 32398 },
    { name: "Touch 12 Switch + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/32-touch-12-switch-2-socket.jpg', mrp: 33398 },
    { name: "Touch 8 Switch + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/33-touch-8-switch-2-socket.jpg', mrp: 22898 },
    { name: "Touch 10 Switch + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/34-touch-10-switch-2-socket.jpg', mrp: 28898 },
    { name: "Touch 16 Switch · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/35-touch-16-switch.jpg', mrp: 36398 },
    { name: "6A Socket", description: "6A Socket in matching black glass 2 module plate.", image_url: '/img/products/37-6a-socket.jpg', mrp: 1598 },
    { name: "16A Socket", description: "16A Socket in matching black glass 2 module plate.", image_url: '/img/products/38-16a-socket.jpg', mrp: 1798 },
    { name: "IR Nano Remote (9 Switch + 2 Fan)", description: "Pocket IR remote for touch panels: 9 switches and 2 fan regulators..", image_url: '/img/products/39-ir-nano-remote-9-switch-2-fan.jpg', mrp: 500 },
    { name: "IR Remote (20 Switch + 2 Fan + 2 Dimmer)", description: "IR remote for 20 switches, 2 fan regulators and 2 dimmers, with master on/off, child lock and backlight off..", image_url: '/img/products/40-ir-remote-20-switch-2-fan-2-dimmer.jpg', mrp: 700 },
    { name: "ESP DC-DC Wi-Fi Module", description: "ESP Wi-Fi module with on-board DC-DC supply, for retrofitting and custom smart switch builds..", image_url: '/img/products/41-esp-dc-dc-wi-fi-module.jpg', mrp: 400 },
    { name: "IoT Development Board (4 Switch + 1 Fan, with API)", description: "IoT development board with 4 switch channels and 1 fan regulator, with API access, for developers and OEM projects.", image_url: '/img/products/42-iot-development-board-4-switch-1-fan-with-api.jpg', mrp: 25000 },
    { name: "Alexa Voice Speaker", description: "Smart speaker for voice control of lights, fans and curtains in a room.", image_url: '/img/products/43-alexa-voice-speaker.jpg', mrp: 4499 }
  ];
  const inr = (n) => '₹' + Number(n).toLocaleString('en-IN');
  const img = (u) => {
    if (!u) return 'assets/img/range/royal-edge.webp';
    if (/^https?:/.test(u)) return u;
    const m = /^\/img\/products\/(\d{2}-[a-z0-9-]+)\.jpg$/.exec(u);
    return m ? `assets/img/products/sm/${m[1]}.webp` : 'assets' + u;
  };
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const group = (p) => {
    const m = /· (\d+) Module/.exec(p.name);
    if (m) return m[1];
    return /board|module/i.test(p.name) ? 'iot' : 'acc';
  };
  const label = { 2: '2 Module', 4: '4 Module', 6: '6 Module', 8: '8 Module', 12: '12 Module', acc: 'Accessory', iot: 'IoT module' };

  const blurb = (p) => {
    const parts = String(p.description || '').split(/(?<=\.) /);
    if (!/glass touch panel/i.test(parts[0])) return parts[0];
    const extra = parts.slice(1).find((x) => !/^230 V/.test(x));
    return extra || 'Black glass touch panel. App control, and touch that works without internet.';
  };
  let all = [], filter = 'all', expanded = false;
  const grid = $('#productGrid'), more = $('#moreBtn');
  function renderProducts() {
    const list = all.filter((p) => filter === 'all' || group(p) === filter);
    const shown = filter === 'all' && !expanded ? list.slice(0, 8) : list;
    grid.innerHTML = shown.map((p) => `
      <div class="product reveal">
        <img src="${esc(img(p.image_url))}" alt="${esc(p.name)}" loading="lazy" decoding="async" width="600" height="450" onerror="this.onerror=null;this.src='assets/img/range/royal-edge.webp'">
        <div>
          <span class="mod">${label[group(p)]}</span>
          <h3>${esc(p.name.replace(/ · \d+ Module$/, ''))}</h3>
          <p>${esc(blurb(p))}</p>
          <span class="price">${inr(p.mrp)}<small>incl. GST</small></span>
          <span class="rbp">or ${Number(p.mrp).toLocaleString('en-IN')} RB Points</span>
        </div>
      </div>`).join('');
    more.hidden = !(filter === 'all' && !expanded && list.length > 8);
    more.textContent = `Show all ${list.length} products`;
    observe();
  }
  more.addEventListener('click', () => { expanded = true; renderProducts(); });
  $$('.pfilter button').forEach((b) => b.addEventListener('click', () => {
    $$('.pfilter button').forEach((x) => x.setAttribute('aria-selected', x === b));
    filter = b.dataset.f;
    renderProducts();
  }));

  async function loadProducts() {
    all = fallback;
    if (cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) {
      try {
        const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/products_catalog?select=name,description,image_url,mrp&is_active=eq.true&order=sort`, {
          headers: { apikey: cfg.SUPABASE_ANON_KEY, Authorization: `Bearer ${cfg.SUPABASE_ANON_KEY}` },
        });
        const data = await r.json();
        // ignore the old starter catalogue (images that no longer exist) until the price list is loaded
        const live = Array.isArray(data) ? data.filter((p) => !/^\/img\/products\/[a-z]/.test(p.image_url || '')) : [];
        if (live.length) all = live;
      } catch (_) { /* keep fallback */ }
    }
    renderProducts();
  }

  // dealership enquiry
  const form = $('#leadForm');
  const msg = $('.form-msg', form);
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = Object.fromEntries(new FormData(form));
    msg.className = 'form-msg';
    if (!fd.full_name.trim() || !/^[0-9+ ]{10,14}$/.test(fd.phone.trim())) {
      msg.textContent = 'Please enter your name and a valid mobile number.';
      msg.classList.add('err');
      return;
    }
    const btn = $('button', form);
    btn.disabled = true;
    btn.textContent = 'Sending...';
    try {
      if (cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) {
        const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/leads`, {
          method: 'POST',
          headers: { apikey: cfg.SUPABASE_ANON_KEY, Authorization: `Bearer ${cfg.SUPABASE_ANON_KEY}`, 'Content-Type': 'application/json', Prefer: 'return=minimal' },
          body: JSON.stringify({ ...fd, source: 'website' }),
        });
        if (!r.ok) throw new Error('save failed');
      } else {
        const text = encodeURIComponent(`Quote request\nName: ${fd.full_name}\nMobile: ${fd.phone}\nEmail: ${fd.email}\nCity: ${fd.address}\n${fd.message}`);
        window.open(`https://wa.me/917993775414?text=${text}`, '_blank');
      }
      form.reset();
      msg.textContent = 'Thank you! Our team will call you shortly.';
      msg.classList.add('ok');
    } catch (_) {
      msg.textContent = 'Could not send right now. Please call +91 799 377 5414.';
      msg.classList.add('err');
    } finally {
      btn.disabled = false;
      btn.textContent = 'Submit';
    }
  });

  // reveal on scroll + counters
  let io;
  function observe() {
    if (!('IntersectionObserver' in window)) { $$('.reveal').forEach((el) => el.classList.add('in')); return; }
    io = io || new IntersectionObserver((entries) => entries.forEach((en) => {
      if (!en.isIntersecting) return;
      en.target.classList.add('in');
      io.unobserve(en.target);
    }), { threshold: 0.12 });
    $$('.reveal:not(.in)').forEach((el) => io.observe(el));
  }
  $$('.feat8 > div, .ctl-card, .range figure, .steps div, .coll-body, .locks').forEach((el) => el.classList.add('reveal'));
  observe();

  loadProducts();
})();

// ---------- how it works ----------
(function () {
  const flow = document.querySelector('.flow');
  if (!flow) return;
  const modes = [...document.querySelectorAll('.mode')];
  const devs = [...flow.querySelectorAll('.dev')];
  const cloudWires = [...flow.querySelectorAll('.p-cloud .wire')];
  const localWire = flow.querySelector('.p-local');
  const outs = [...flow.querySelectorAll('.outs .wire')];
  const copy = {
    app: ['Mobile app', 'Your phone', 'Tap in the Real Automation app. The command travels through a secure cloud to your home Wi-Fi and reaches the smart module, which switches the appliance. Works from the next room or another country.', 'App → Cloud → Wi-Fi → Module', [0, 1, 2, 3, 4]],
    voice: ['Voice', 'Voice assistant', 'Say "turn on the living room lights" to your phone assistant or smart speaker. The voice command reaches your home through the cloud in about a second.', 'Voice → Cloud → Wi-Fi → Module', [0, 2]],
    schedule: ['Schedules', 'Schedule', 'Schedules are saved inside the smart module, so the geyser, porch light and pumps switch on time every day, even when the internet is down.', 'Module → Appliance (runs locally)', [1, 2, 4]],
    sensor: ['IR remote', 'IR remote', 'Point the remote at any panel. Switches, fan speed, dimmers, curtains and scenes respond instantly, and the child lock stops little hands from playing.', 'Remote → Panel (infrared, no internet)', [0, 1, 3]],
    offline: ['Touch & offline', 'Touch board', 'The glass touch board and remote control the module directly. No internet, no app, no delay. Your home works like a normal home, only smarter.', 'Touch board → Module (no internet needed)', [0, 1, 2, 3]],
  };
  let timers = [];
  const clear = () => { timers.forEach(clearTimeout); timers = []; };
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function play(mode) {
    clear();
    const [title, src, desc, path, on] = copy[mode];
    const isLocal = ['schedule', 'sensor', 'offline'].includes(mode);
    flow.dataset.mode = mode;
    flow.dataset.path = isLocal ? 'local' : 'cloud';
    document.getElementById('srcLabel').textContent = src;
    document.getElementById('flowTitleText').textContent = title;
    document.getElementById('flowDesc').textContent = desc;
    document.getElementById('flowPath').textContent = 'Path: ' + path;
    flow.classList.add('run');
    [...cloudWires, localWire, ...outs].forEach((w) => w.classList.remove('live'));
    devs.forEach((d) => d.classList.remove('on'));
    const route = isLocal ? [localWire] : cloudWires;
    const step = reduce ? 0 : 350;
    route.forEach((w, i) => timers.push(setTimeout(() => w.classList.add('live'), i * step)));
    const t0 = route.length * step;
    on.forEach((i, k) => timers.push(setTimeout(() => { outs[i].classList.add('live'); devs[i].classList.add('on'); }, t0 + k * (reduce ? 0 : 220))));
  }

  modes.forEach((b, i) => {
    b.addEventListener('click', () => {
      modes.forEach((x) => x.setAttribute('aria-selected', x === b));
      play(b.dataset.mode);
    });
    b.addEventListener('keydown', (e) => {
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp' && e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
      e.preventDefault();
      const n = modes[(i + (e.key === 'ArrowDown' || e.key === 'ArrowRight' ? 1 : modes.length - 1)) % modes.length];
      n.focus(); n.click();
    });
  });
  document.getElementById('replay').addEventListener('click', () => play(flow.dataset.mode || 'app'));

  const io = 'IntersectionObserver' in window ? new IntersectionObserver((en) => {
    if (en[0].isIntersecting) { play('app'); io.disconnect(); }
  }, { threshold: 0.35 }) : null;
  io ? io.observe(flow) : play('app');
})();

// ---------- collections ----------
(function () {
  const tabs = [...document.querySelectorAll('.coll-tabs button')];
  if (!tabs.length) return;
  const C = [
    { t: 'Royal Edge', tag: 'Glass + metal frame', img: 'royal-edge.jpg',
      d: 'Toughened glass with RGB backlit icons, set in a polished metal frame in silver, gold or rose gold. Pick the icon colour to suit the room and the mood.',
      l: ['RGB icon lighting you can change any time', 'Metal frame in silver, gold and rose gold', 'Black, white, grey and blue glass', '2 to 12 module sizes with sockets and fan control'] },
    { t: 'Color', tag: 'Coloured glass', img: 'color.jpg',
      d: 'Our most colourful series. Choose the glass, then tune the colour, saturation and brightness of every icon until it matches your walls.',
      l: ['Adjustable colour, saturation and brightness', 'Custom icons for every switch', 'Black, white, grey and royal blue glass', 'Rose gold and silver side trims'] },
    { t: 'Edge', tag: 'Glass + acrylic', img: 'edge.jpg',
      d: 'Clean round icons on glass and acrylic, with a coloured border that frames each panel. Simple, durable and at home in any room.',
      l: ['Glass and acrylic construction', 'Rose gold, champagne and silver borders', 'Six finishes from white to black', 'Built for daily use for years'] },
    { t: 'Vintage', tag: 'Leather · wood · metal', img: 'vintage.jpg',
      d: 'Classic toggle switches and a rotary dimmer on leather, wood grain and brushed metal plates. Old-world feel, smart inside.',
      l: ['Tan leather, walnut and oak wood finishes', 'Gold, rose, steel and navy metal plates', 'Toggle switches with rotary fan dimmer', 'Same app, remote and voice control'] },
    { t: 'Smart Retro', tag: 'Keep your switch board', img: 'smart-retro.jpg',
      d: 'A Wi-Fi and Zigbee module that fits behind your existing modular switch board. Keep the switches you have and add app, schedules and voice.',
      l: ['2, 4, 6 and 8 switch versions', '4 and 6 switch with fan regulator', 'Curtain version available', 'Works with Tuya and Smart Life apps'] },
    { t: 'Hotel DND', tag: 'Hospitality', img: 'hotel-dnd.jpg',
      d: 'Outdoor and indoor units for hotel rooms: room number, Do Not Disturb, Make My Room and doorbell outside, key card power inside.',
      l: ['Illuminated room number', 'DND, MMR and bell on glass', 'Key card power saver', 'Custom icons and bulk pricing'] },
  ];
  const im = document.getElementById('collImg');
  function show(i) {
    const c = C[i];
    tabs.forEach((b, j) => b.setAttribute('aria-selected', j === i));
    im.classList.add('fade');
    setTimeout(() => { im.src = 'assets/img/range/' + c.img.replace('.jpg', '.webp'); im.alt = c.t + ' collection'; im.onload = () => im.classList.remove('fade'); }, 180);
    document.getElementById('collTitle').textContent = c.t;
    document.getElementById('collTag').textContent = c.tag;
    document.getElementById('collDesc').textContent = c.d;
    const ul = document.getElementById('collList');
    ul.textContent = '';
    c.l.forEach((x) => { const li = document.createElement('li'); li.textContent = x; ul.appendChild(li); });
  }
  tabs.forEach((b, i) => b.addEventListener('click', () => show(i)));
  document.querySelectorAll('.chips a').forEach((a) => a.addEventListener('click', () => show(+a.dataset.go)));
  show(0);
  im.classList.remove('fade');
})();

// ---------- whole-home packages ----------
(function () {
  const grid = document.getElementById('pkGrid');
  if (!grid) return;
  const cfg = window.RA_CONFIG || {};
  const fallback = [{"key": "2bhk", "name": "2BHK", "subtitle": "Apartment · 5 rooms", "mrp_total": 148628.0, "rooms": [{"room": "Living & Dining Room", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Pooja Room", "items": [{"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Kitchen", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Master Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Children Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}]}, {"key": "3bhk", "name": "3BHK", "subtitle": "Apartment · 7 rooms", "mrp_total": 195704.0, "rooms": [{"room": "Living & Dining Room", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Pooja Room", "items": [{"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Kitchen", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Drawing Room", "items": [{"name": "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", "qty": 1}]}, {"room": "Master Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Guest Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Children Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}]}, {"key": "4bhk", "name": "4BHK Villa", "subtitle": "Villa · 10 rooms", "mrp_total": 322974.0, "rooms": [{"room": "Living Room", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Dining Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Pooja Room", "items": [{"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Kitchen", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Drawing Room", "items": [{"name": "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "1st Floor Living", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}]}, {"room": "Master Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Children Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Guest Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Home Theater", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}]}, {"key": "5bhk", "name": "5BHK Villa", "subtitle": "Villa · 12 rooms", "mrp_total": 399128.0, "rooms": [{"room": "Living Room", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Dining Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Pooja Room", "items": [{"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Kitchen", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}]}, {"room": "Drawing Room", "items": [{"name": "Touch 4 Switch + 1 Fan + 1 Socket · 6 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "1st Floor Living", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}]}, {"room": "Master Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Children Room", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}, {"room": "Guest Bedroom", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Bedroom 4", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Bedroom 5", "items": [{"name": "Touch 6 Switch + 1 Fan + 1 Socket · 8 Module", "qty": 1}, {"name": "Touch 4 Switch + 1 Fan Regulator · 4 Module", "qty": 1}]}, {"room": "Home Theater", "items": [{"name": "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", "qty": 1}, {"name": "Alexa Voice Speaker", "qty": 1}]}]}];
  const inr = (n) => '₹' + Number(n).toLocaleString('en-IN');
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const short = (n) => esc(String(n).replace(/ · \d+ Module$/, '').replace('Touch ', ''));
  function render(list) {
    grid.innerHTML = list.map((p, i) => `
      <article class="pk${i === 0 ? ' pk-hot' : ''}">
        <div class="pk-top">
          <h3>${esc(p.name)}</h3>
          <span>${esc(p.subtitle || '')}</span>
          <b>${inr(p.mrp_total)}</b>
          <small>${p.rooms.reduce((a, r) => a + r.items.reduce((b, it) => b + it.qty, 0), 0)} products · GST included</small>
        </div>
        <details>
          <summary>See rooms</summary>
          <ul>${p.rooms.map((r) => `<li><b>${esc(r.room)}</b>${r.items.map((it) => `${it.qty} × ${short(it.name)}`).join(', ')}</li>`).join('')}</ul>
        </details>
        <a href="#contact" class="btn btn-sm" data-pk="${esc(p.name)}">Get this quote</a>
      </article>`).join('');
    grid.querySelectorAll('[data-pk]').forEach((a) => a.addEventListener('click', () => {
      const m = document.querySelector('#leadForm textarea[name="message"]');
      if (m) m.value = `${a.dataset.pk} package quote, please.`;
    }));
  }
  render(fallback);
  if (cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) {
    fetch(`${cfg.SUPABASE_URL}/rest/v1/rpc/list_packages`, {
      method: 'POST',
      headers: { apikey: cfg.SUPABASE_ANON_KEY, Authorization: `Bearer ${cfg.SUPABASE_ANON_KEY}`, 'Content-Type': 'application/json' },
      body: '{}',
    }).then((r) => (r.ok ? r.json() : null)).then((d) => { if (Array.isArray(d) && d.length) render(d); }).catch(() => {});
  }
})();
