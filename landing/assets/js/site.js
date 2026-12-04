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
    { name: 'Smart Touch Switch Board 4 Module', description: 'Glass touch board, 4 switches, works on Wi-Fi and without internet.', image_url: '/img/products/touch-switch.jpg', price: 7999, mrp: 9999 },
    { name: 'Retrofit Smart Module 4 Channel', description: 'Fits behind your existing switches. No rewiring.', image_url: '/img/products/retrofit.jpg', price: 4299, mrp: 5499 },
    { name: 'Smart Touch Screen Panel 7"', description: 'Control lights, fans, curtains, AC and scenes from one panel.', image_url: '/img/products/panel.jpg', price: 28999, mrp: 34999 },
    { name: 'Smart IR Remote', description: 'Control AC, TV and set-top box from your phone.', image_url: '/img/products/ir-remote.jpg', price: 2699, mrp: 3499 },
    { name: 'RGB Lighting Controller', description: 'Millions of colours, scenes and music sync.', image_url: '/img/products/rgb.jpg', price: 3199, mrp: 3999 },
    { name: 'Smart Curtain Motor with Track', description: 'Silent motor with app, remote and timer.', image_url: '/img/products/curtain.jpg', price: 19999, mrp: 24999 },
    { name: 'Smart Gate Controller', description: 'Open and close gates from anywhere.', image_url: '/img/products/gate.jpg', price: 15499, mrp: 18999 },
    { name: 'Digital Touch Sensor', description: 'Automatic lighting and energy saving.', image_url: '/img/products/sensor.jpg', price: 2299, mrp: 2999 },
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
          <span class="price">${inr(p.price)}${p.mrp > p.price ? `<s>${inr(p.mrp)}</s>` : ''}</span>
        </div>
      </div>`).join('');
    observe();
  }

  async function loadProducts() {
    if (!cfg.SUPABASE_URL || !cfg.SUPABASE_ANON_KEY) return renderProducts(fallback);
    try {
      const r = await fetch(`${cfg.SUPABASE_URL}/rest/v1/products?select=name,description,image_url,price,mrp&is_active=eq.true&order=sort`, {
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
