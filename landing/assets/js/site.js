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

  // hero slider
  const slides = $$('.slide');
  const dots = $('.dots');
  let idx = 0;
  let timer;
  slides.forEach((_, i) => {
    const b = document.createElement('button');
    b.setAttribute('role', 'tab');
    b.setAttribute('aria-label', 'Slide ' + (i + 1));
    b.addEventListener('click', () => go(i, true));
    dots.appendChild(b);
  });
  function go(i, manual) {
    slides[idx].classList.remove('is-active');
    idx = (i + slides.length) % slides.length;
    slides[idx].classList.add('is-active');
    $$('button', dots).forEach((d, j) => d.setAttribute('aria-selected', j === idx));
    if (manual) { clearInterval(timer); timer = setInterval(() => go(idx + 1), 6000); }
  }
  go(0);
  timer = setInterval(() => go(idx + 1), 6000);

  // store links
  $$('.store').forEach((a) => {
    const url = a.dataset.store === 'ios' ? cfg.APP_STORE_URL : cfg.PLAY_STORE_URL;
    if (url) { a.href = url; a.target = '_blank'; a.rel = 'noopener'; }
  });

  // products: live from the catalogue, static list as fallback
  const fallback = [
    { name: "Touch 4 Switch · 4 Module", description: "4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/07-touch-4-switch.jpg', mrp: 17226 },
    { name: "Touch 8 Switch · 6 Module", description: "6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/13-touch-8-switch.jpg', mrp: 22537 },
    { name: "Touch 8 Switch + 2 Fan + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Two 4-step fan regulators with slider speed control.", image_url: '/img/products/28-touch-8-switch-2-fan-2-socket.jpg', mrp: 41534 },
    { name: "Touch 10 Switch + 2 Socket · 12 Module", description: "12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet.", image_url: '/img/products/34-touch-10-switch-2-socket.jpg', mrp: 34100 },
    { name: "Touch 6 Switch + 1 Fan · 8 Module", description: "8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control.", image_url: '/img/products/16-touch-6-switch-1-fan.jpg', mrp: 27138 },
    { name: "Touch Curtain Switch · 2 Module", description: "2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Open, close and stop for motorised curtains.", image_url: '/img/products/36-touch-curtain-switch.jpg', mrp: 10618 },
    { name: "IR Remote (20 Switch + 2 Fan + 2 Dimmer)", description: "IR remote for 20 switches, 2 fan regulators and 2 dimmers, with master on/off, child lock and backlight off.", image_url: '/img/products/40-ir-remote-20-switch-2-fan-2-dimmer.jpg', mrp: 826 },
    { name: "IoT Development Board (4 Switch + 1 Fan, with API)", description: "IoT development board with 4 switch channels and 1 fan regulator, with API access, for developers and", image_url: '/img/products/42-iot-development-board-4-switch-1-fan-with-api.jpg', mrp: 29500 }
  ];
  const inr = (n) => '₹' + Number(n).toLocaleString('en-IN');
  const img = (u) => !u ? 'assets/img/service-1.jpg' : /^https?:/.test(u) ? u : 'assets' + u;
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  function renderProducts(list) {
    $('#productGrid').innerHTML = list.slice(0, 8).map((p) => `
      <div class="product reveal">
        <img src="${esc(img(p.image_url))}" alt="${esc(p.name)}" loading="lazy">
        <div>
          <h3>${esc(p.name)}</h3>
          <p>${esc(p.description)}</p>
          <span class="price">${inr(p.mrp)}</span>
        </div>
      </div>`).join('');
    observe();
  }

  async function loadProducts() {
    if (!cfg.SUPABASE_URL || !cfg.SUPABASE_ANON_KEY) return renderProducts(fallback);
    try {
      const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/products_catalog?select=name,description,image_url,mrp&is_active=eq.true&order=sort`, {
        headers: { apikey: cfg.SUPABASE_ANON_KEY, Authorization: `Bearer ${cfg.SUPABASE_ANON_KEY}` },
      });
      const data = await r.json();
      renderProducts(Array.isArray(data) && data.length ? data : fallback);
    } catch (_) { renderProducts(fallback); }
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
        const text = encodeURIComponent(`Dealership enquiry\nName: ${fd.full_name}\nMobile: ${fd.phone}\nEmail: ${fd.email}\nAddress: ${fd.address}\n${fd.message}`);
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
  $$('.card-i, .services article, .why div, .about-media, .steps div').forEach((el) => el.classList.add('reveal'));
  observe();

  const counters = new IntersectionObserver((entries) => entries.forEach((en) => {
    if (!en.isIntersecting) return;
    const el = en.target;
    const end = +el.dataset.count;
    const start = performance.now();
    const step = (t) => {
      const p = Math.min((t - start) / 1400, 1);
      el.textContent = Math.round(end * (1 - Math.pow(1 - p, 3))).toLocaleString('en-IN') + (p === 1 && end > 100 ? '+' : '');
      if (p < 1) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
    counters.unobserve(el);
  }), { threshold: 0.5 });
  $$('[data-count]').forEach((el) => counters.observe(el));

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
    sensor: ['Sensors', 'Motion sensor', 'Motion and touch sensors talk to the module directly. Lights come on when you walk in and switch off in empty rooms to save power.', 'Sensor → Module → Appliance (local)', [0]],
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

// ---------- rooms ----------
(function () {
  const tabs = [...document.querySelectorAll('.room-tabs button')];
  if (!tabs.length) return;
  const rooms = [
    { t: 'Living room', img: 'assets/img/about-1.jpg', items: ['Lights, fans and dimmers on glass touch boards', 'TV, AC and set-top box from your phone with the smart IR remote', 'Motorised curtains that open with the morning', 'RGB mood lighting for movies and festivals'], scene: 'Scene "Movie time": curtains close, lights dim to 20%, AC to 24°C.' },
    { t: 'Bedroom', img: 'assets/img/service-5.jpg', items: ['Switch everything off from bed with one tap', 'Fan speed and AC temperature by voice', 'Night lamp on a motion sensor for safe walks', 'Wake-up schedule that opens curtains slowly'], scene: 'Scene "Good night": all lights off, night lamp on, AC sleep mode.' },
    { t: 'Kitchen & utility', img: 'assets/img/service-2.jpg', items: ['Geyser on a timer, ready before you wake up', 'Water pump that switches off on schedule', 'Exhaust fan and lights with sensors', 'See from the app if anything was left on'], scene: 'Schedule: geyser 6:00 to 6:30 am every weekday.' },
    { t: 'Outdoor & gate', img: 'assets/img/service-6.jpg', items: ['Open and close the gate from your phone', 'Porch and garden lights at sunset', 'Alerts when the gate opens', 'Control everything while you travel'], scene: 'Scene "Coming home": gate opens, porch and hall lights turn on.' },
  ];
  const img = document.getElementById('roomImg');
  function show(i) {
    const r = rooms[i];
    tabs.forEach((b, j) => b.setAttribute('aria-selected', j === i));
    img.src = r.img;
    img.alt = r.t;
    document.getElementById('roomTitle').textContent = r.t;
    const ul = document.getElementById('roomList');
    ul.textContent = '';
    r.items.forEach((x) => { const li = document.createElement('li'); li.textContent = x; ul.appendChild(li); });
    document.getElementById('roomScene').textContent = r.scene;
  }
  tabs.forEach((b, i) => b.addEventListener('click', () => show(i)));
  show(0);
})();
