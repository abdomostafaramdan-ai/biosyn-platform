// End-to-end tests for biosyneg.com: the real pages from docs/, served locally, with Supabase replaced by
// a fake backend (no real accounts, payments or emails). Desktop and phone.
//   node tests/e2e/run.mjs            (Playwright must be installed; run from the repo root)
// Exit code 0 = all passed.
import { chromium } from 'playwright';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const ROOT = path.resolve(process.cwd(), 'docs');
const PORT = 8790, BASE = `http://localhost:${PORT}`;
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.webp': 'image/webp', '.svg': 'image/svg+xml', '.json': 'application/json', '.jpg': 'image/jpeg', '.woff2': 'font/woff2' };
const server = http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, BASE).pathname);
  if (p.endsWith('/')) p += 'index.html';
  let f = path.join(ROOT, p);
  if (!f.startsWith(ROOT)) { res.writeHead(403); return res.end(); }
  if (!fs.existsSync(f) && fs.existsSync(f + '.html')) f += '.html';
  if (!fs.existsSync(f)) { res.writeHead(404); return res.end('not found'); }
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(f)] || 'application/octet-stream' });
  fs.createReadStream(f).pipe(res);
});
await new Promise((r) => server.listen(PORT, r));

// ---------- fake Supabase ----------
const USER = { id: '00000000-0000-4000-8000-0000000000e2', email: 'e2e@biosyneg.test' };
const PLANS = [
  { id: 'p1', code: 'monthly', name: 'الباقة الشهرية', duration_months: 1, price_egp: 349, old_price_egp: 349, intl_price: 20, active: true, listed: true },
  { id: 'p2', code: 'semiannual', name: 'الباقة نصف السنوية', duration_months: 6, price_egp: 1499, old_price_egp: 2094, intl_price: 100, active: true, listed: true },
  { id: 'p3', code: 'annual', name: 'الباقة السنوية', duration_months: 12, price_egp: 2499, old_price_egp: 4188, intl_price: 200, active: true, listed: true },
  { id: 'p4', code: 'newyear-2y', name: 'عرض رأس السنة: سنتان بسعر سنة', duration_months: 24, price_egp: 2499, old_price_egp: 4998, intl_price: 200, active: true, listed: false, sale_ends: '2027-01-01T21:59:59Z' },
];
const XSS = '<img src=x onerror="window.__xss=1">';
const COURSE = { id: 'c1', slug: 'computational-biology', title: 'Computational Biology ' + XSS, kind: 'recorded', status: 'published', summary: XSS, description: 'وصف ' + XSS, level: 'beginner', faculty: 'science',
  lectures: [{ id: 'l1', position: 1, title: 'Intro ' + XSS, duration_seconds: 600, is_preview: true }, { id: 'l2', position: 2, title: 'Part 2', duration_seconds: 900, is_preview: false }], course_faculties: [] };

function fakeSupabase(state) {
  return async (route) => {
    const req = route.request(), u = new URL(req.url()), p = u.pathname, q = u.searchParams;
    const ok = (body, status = 200) => route.fulfill({ status, contentType: 'application/json', body: typeof body === 'string' ? body : JSON.stringify(body) });
    if (p.startsWith('/storage/v1/object/payment-proofs')) {
      state.uploads.push(req.headers()['content-type']);
      return state.uploadFails ? route.abort('failed') : ok({ Key: 'x' });
    }
    if (p === '/auth/v1/user') return state.loggedIn ? ok(USER) : ok({ msg: 'no' }, 401);
    if (p.startsWith('/auth/v1/token')) return ok({ error_description: 'Invalid login credentials' }, 400);
    if (p === '/rest/v1/plans') {
      let rows = PLANS.filter((r) => (q.get('active') ? r.active : true));
      if (q.get('listed') === 'eq.true') rows = rows.filter((r) => r.listed);
      if (q.get('listed') === 'eq.false') rows = rows.filter((r) => !r.listed);
      const code = q.get('code');
      if (code && code.startsWith('eq.')) rows = rows.filter((r) => r.code === code.slice(3));
      if (code && code.startsWith('in.(')) { const set = code.slice(4, -1).split(','); rows = rows.filter((r) => set.includes(r.code)); }
      return ok(rows);
    }
    if (p === '/rest/v1/courses') {
      if (q.get('slug')) return ok([COURSE]);
      if (q.get('kind') === 'eq.recorded') return ok([{ id: 'c9', slug: 'r-language-in-bioinformatics', title: 'R Language', lectures: [{ count: 6 }] }, { id: 'c1', slug: 'computational-biology', title: COURSE.title, lectures: [{ count: 37 }] }, { id: 'c2', slug: 'structural-docking', title: 'Docking', lectures: [{ count: 63 }] }]);
      return ok([COURSE]);
    }
    if (p === '/rest/v1/lectures' && q.get('is_preview') === 'eq.true') return ok([{ course_id: 'c1' }]);
    if (p === '/rest/v1/featured_instructors') return ok([1, 2, 3, 4].map((i) => ({ id: 'i' + i, name: 'د. محاضر ' + i + (i === 1 ? XSS : ''), title: 'جامعة ' + i, photo_url: BASE + '/img/favicon-64.png', slug: 'x' + i, visible: true })));
    if (p.endsWith('/rpc/offer_remind')) { const b = JSON.parse(req.postData() || '{}'); state.remind = (state.remind || []).concat([b]); return /@/.test(b.p_email) ? ok('"ok"') : ok({ message: 'invalid email' }, 400); }
    if (p === '/rest/v1/profiles') return ok(state.loggedIn ? [{ id: USER.id, full_name: 'E2E', phone: '01000000000', whatsapp: '01000000000', role: 'student' }] : []);
    if (p.endsWith('/rpc/public_settings')) return ok({ gateways: ['fawaterk'], instapay: 'biosyn@instapay', vodafone_cash: '01000000000' });
    if (p.endsWith('/rpc/create_manual_payment_v3')) { state.manual.push(JSON.parse(req.postData() || '{}')); return ok({ status: 'pending' }); }
    if (p.endsWith('/rpc/my_plan_state')) return ok({});
    if (p.endsWith('/rpc/course_learners')) return ok(12);
    if (p === '/rest/v1/testimonials') return ok(state.noFeedback ? [] : [
      { id: 't1', image_url: BASE + '/img/favicon-64.png', quote: null, author: null, role: null },
      { id: 't2', image_url: BASE + '/img/biosyn-logo.webp', quote: null, author: null, role: null },
      { id: 't3', image_url: null, quote: '<img src=x onerror="window.__xss=1">رأي نصّي', author: '<b>طالب</b>', role: 'صيدلة' }]);
    if (p.startsWith('/rest/v1/site_content')) return ok([]);
    if (p.startsWith('/functions/v1/geo')) return ok({ country: 'EG', currency: 'EGP' });
    return ok(p.startsWith('/rest/v1/rpc/') ? null : []);
  };
}


// a noisy RGB PNG (~7 MB), like an uncompressed phone photo, built without any image library
function makePng(w, h) {
  const crcT = new Uint32Array(256).map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (b) => { let c = 0xffffffff; for (const x of b) c = crcT[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (type, data) => { const len = Buffer.alloc(4); len.writeUInt32BE(data.length); const td = Buffer.concat([Buffer.from(type), data]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([len, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  const raw = Buffer.alloc((w * 3 + 1) * h); for (let i = 0; i < raw.length; i++) raw[i] = (i % (w * 3 + 1)) === 0 ? 0 : (Math.random() * 256) | 0;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

const results = [];
const check = (name, cond, detail = '') => { results.push({ name, ok: !!cond, detail }); };

const browser = await chromium.launch();
async function page({ phone = false, loggedIn = false, state = {} } = {}) {
  const ctx = await browser.newContext(phone ? { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true } : { viewport: { width: 1280, height: 860 } });
  const st = Object.assign({ loggedIn, uploads: [], manual: [], uploadFails: false, errors: [] }, state);
  if (loggedIn) await ctx.addInitScript(([u]) => { const now = Math.floor(Date.now() / 1000); localStorage.setItem('biosyn.session', JSON.stringify({ access_token: 'e2e', refresh_token: 'e2e', expires_at: now + 3600, user: u })); localStorage.setItem('biosyn.hb', String(Date.now())); }, [USER]);
  const pg = await ctx.newPage();
  pg.on('pageerror', (e) => st.errors.push(e.message));
  await pg.route('**/*.supabase.co/**', fakeSupabase(st));
  await pg.route(/googletagmanager|google-analytics|facebook|fonts\.(googleapis|gstatic)|tiktok|sc-static|cloudflareinsights|mediadelivery/, (r) => r.abort());
  return { pg, st, ctx };
}

// 1) smoke: every key page loads without a JS error, has a heading, and never scrolls sideways on a phone
const PAGES = process.env.QUICK ? [] : ['index.html', 'courses.html', 'interactive.html', 'pricing.html', 'course-computational-biology.html', 'login.html', 'new-year.html', 'about.html', 'instructors.html', 'blog.html', 'teach.html', 'verify.html', 'privacy.html', 'refund.html'];
for (const phone of [false, true]) {
  for (const f of PAGES) {
    if (!fs.existsSync(path.join(ROOT, f))) { check(`smoke ${f}`, false, 'file missing'); continue; }
    const { pg, st, ctx } = await page({ phone });
    const r = await pg.goto(`${BASE}/${f}`, { waitUntil: 'networkidle' }).catch((e) => ({ status: () => 0, e }));
    await pg.waitForTimeout(500);
    const info = await pg.evaluate(() => ({ h1: !!document.querySelector('h1'), wide: document.documentElement.scrollWidth - window.innerWidth, xss: !!window.__xss }));
    check(`${phone ? 'phone' : 'desktop'} ${f}: loads`, r.status() === 200 && info.h1, `status ${r.status()} h1 ${info.h1}`);
    check(`${phone ? 'phone' : 'desktop'} ${f}: no JS errors`, st.errors.length === 0, st.errors.slice(0, 2).join(' | '));
    if (phone) check(`phone ${f}: no sideways scroll`, info.wide <= 1, `overflow ${info.wide}px`);
    check(`${phone ? 'phone' : 'desktop'} ${f}: no XSS from data`, !info.xss);
    await ctx.close();
  }
}

// jobs.html only forwards visitors to the freelance platform
{
  const html = fs.readFileSync(path.join(ROOT, 'jobs.html'), 'utf8');
  check('jobs: forwards to biosynforfreelance.com', /biosynforfreelance\.com/.test(html));
}

// 2) pricing lists only the three public plans (the hidden offer plan stays hidden)
{
  const { pg, ctx } = await page();
  await pg.goto(`${BASE}/pricing.html`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(600);
  const names = await pg.$$eval('.bs-plan .bs-plan-name', (e) => e.map((x) => x.textContent.trim()));
  check('pricing: 3 public plans, no hidden offer', names.length === 3 && !names.some((n) => /رأس السنة/.test(n)), names.join(', '));
  await ctx.close();
}

// 3) course page: data with HTML in it is shown as text, lectures render, the offer box appears for visitors
{
  const { pg, ctx } = await page();
  await pg.goto(`${BASE}/course-computational-biology.html`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(800);
  const c = await pg.evaluate(() => ({ xss: !!window.__xss, offer: !!document.querySelector('.bx-offerbox'), lect: document.body.textContent.includes('Part 2')}));
  check('course: malicious course title does not run code', !c.xss);
  check('course: lectures listed', c.lect);
  check('course: New Year offer box shown to visitors', c.offer);
  await ctx.close();
}

// 4) login: a wrong password shows an error and stays on the page; an off-site ?next= is ignored
{
  const { pg, ctx } = await page();
  await pg.goto(`${BASE}/login.html?next=https://evil.example/phish`, { waitUntil: 'networkidle' });
  const email = await pg.$('input[type=email]'), pass = await pg.$('input[type=password]');
  if (email && pass) {
    await email.fill('e2e@biosyneg.test'); await pass.fill('wrong-password');
    await pass.press('Enter'); await pg.waitForTimeout(800);
    const t = await pg.evaluate(() => document.body.innerText);
    check('login: wrong password shows an error', /غير صحيح|خطأ|invalid/i.test(t));
    check('login: stays on our site', pg.url().startsWith(BASE));
  } else check('login: form present', false, 'no email/password inputs');
  const src = fs.readFileSync(path.join(ROOT, 'js/pages.js'), 'utf8');
  const m = src.match(/const nextUrl = \(\) => \{[^}]*?(\/\^\[a-z0-9-\][^/]*\/i)/);
  if (m) {
    const re = eval(m[1]);
    check('login: next= rejects other sites', !re.test('https://evil.example/') && !re.test('//evil.example') && !re.test('javascript:alert(1)') && re.test('new-year.html?buy=1'));
  } else check('login: next= validator found', false);
  await ctx.close();
}

// 5) offer page: visitor → sign-up with a way back; signed-in → payment window opens on top, no code box
{
  const { pg, ctx } = await page();
  await pg.goto(`${BASE}/new-year.html`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(500);
  await Promise.all([pg.waitForNavigation({ timeout: 5000 }).catch(() => {}), pg.click('.ny-hero [data-buy]')]);
  check('offer: visitor goes to sign-up and comes back to pay', /login\.html\?mode=signup&next=new-year\.html%3Fbuy%3D1/.test(pg.url()), pg.url());
  await ctx.close();
}
for (const phone of [false, true]) {
  for (const fails of [false, true]) {
    const { pg, st, ctx } = await page({ phone, loggedIn: true, state: { uploadFails: fails } });
    if (process.env.DEBUG) pg.on('framenavigated', (f) => { if (f === pg.mainFrame()) console.log('NAV', f.url()); });
    await pg.goto(`${BASE}/new-year.html?buy=1`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(900);
    if (!pg.url().includes('new-year')) { check(`offer ${phone ? 'phone' : 'desktop'}: stays on the offer page when signed in`, false, 'went to ' + pg.url()); await ctx.close(); continue; }
    const modal = await pg.evaluate(() => { const b = document.querySelector('.bx-modal-back'); return b ? { pos: getComputedStyle(b).position, coupon: !(document.querySelector('.bx-coupon') || {}).hidden } : null; });
    const tag = `${phone ? 'phone' : 'desktop'}${fails ? ' (upload fails)' : ''}`;
    if (!fails) check(`offer ${tag}: payment window opens on top of the page`, modal && modal.pos === 'fixed', JSON.stringify(modal));
    if (!fails) check(`offer ${tag}: no discount-code box on the offer`, modal && !modal.coupon);
    await pg.evaluate(() => document.querySelector('input[name=gw][value="manual:instapay"]').click());
    await pg.fill('#mref', 'E2E-123');
    // a 3000x3000 PNG (several MB) like a phone photo
    const png = makePng(1600, 1600);
    await pg.setInputFiles('#mproof', { name: 'transfer.png', mimeType: 'image/png', buffer: png });
    await pg.click('[data-go]'); await pg.waitForTimeout(fails ? 2500 : 2000);
    const msg = await pg.evaluate(() => (document.querySelector('.bx-modal .bx-formmsg:not([data-cpnmsg])') || {}).innerText || '');
    if (!fails) {
      check(`offer ${tag}: InstaPay request sent`, st.manual.length === 1 && st.manual[0].p_plan_code === 'newyear-2y' && !st.manual[0].p_coupon, JSON.stringify(st.manual[0] || {}));
      check(`offer ${tag}: big image shrunk to JPEG before upload`, st.uploads[0] === 'image/jpeg', st.uploads.join(','));
      check(`offer ${tag}: confirmation shown`, /استلمنا طلبك/.test(msg), msg.slice(0, 80));
    } else {
      check(`offer ${tag}: retries once, then a WhatsApp fallback (no endless spinner)`, st.uploads.length === 2 && /واتساب/.test(msg) && st.manual.length === 0, `${st.uploads.length} uploads | ${msg.slice(0, 80)}`);
    }
    await ctx.close();
  }
}

// 6) offer page: real student feedback section
for (const phone of [false, true]) {
  const tag = phone ? 'phone' : 'desktop';
  const { pg, st, ctx } = await page({ phone });
  await pg.goto(`${BASE}/new-year.html`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(600);
  const fb = await pg.evaluate(() => { const s = document.getElementById('feedback'); return { shown: s && !s.hidden, cards: document.querySelectorAll('.ny-fbc').length, before: s && s.compareDocumentPosition(document.getElementById('courses')) === 4, xss: !!window.__xss, raw: !!document.querySelector('.ny-fbt img, .ny-fbt b b'), wide: document.documentElement.scrollWidth - innerWidth }; });
  check(`feedback ${tag}: section shows all student messages`, fb.shown && fb.cards === 3, JSON.stringify(fb));
  check(`feedback ${tag}: placed before the course list`, fb.before);
  check(`feedback ${tag}: text from the database cannot run code`, !fb.xss && !fb.raw);
  if (phone) check('feedback phone: no sideways page scroll', fb.wide <= 1, fb.wide + 'px');
  await pg.click('.ny-fbc[data-img]');
  const lb = await pg.evaluate(() => { const d = document.querySelector('[data-lb]'); return { open: d.open, src: document.querySelector('[data-lbi]').getAttribute('src') }; });
  check(`feedback ${tag}: tapping a message opens it large`, lb.open && /favicon-64/.test(lb.src), JSON.stringify(lb));
  await pg.click('[data-lbm="1"]');
  const nx = await pg.evaluate(() => document.querySelector('[data-lbi]').getAttribute('src'));
  check(`feedback ${tag}: next arrow moves to the next message`, /biosyn-logo/.test(nx), nx);
  await pg.keyboard.press('Escape');
  check(`feedback ${tag}: Esc closes it`, !(await pg.evaluate(() => document.querySelector('[data-lb]').open)));
  check(`feedback ${tag}: no JS errors`, st.errors.length === 0, st.errors.slice(0, 2).join(' | '));
  await ctx.close();
}
{
  const { pg, ctx } = await page({ state: { noFeedback: true } });
  await pg.goto(`${BASE}/new-year.html`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(400);
  check('feedback: section stays hidden when there are no testimonials', await pg.evaluate(() => document.getElementById('feedback').hidden));
  await ctx.close();
}

// 7) offer page conversion pieces: free lecture, who-for, instructors, reminder, ad match, per-course price, proof
for (const phone of [false, true]) {
  const tag = phone ? 'phone' : 'desktop';
  const { pg, st, ctx } = await page({ phone });
  await pg.goto(`${BASE}/new-year.html?c=computational&utm_source=fb`, { waitUntil: 'networkidle' }); await pg.waitForTimeout(700);
  const v = await pg.evaluate(() => ({
    freeCta: !!document.querySelector('.ny-hero [data-freecta][href="#courses"]'),
    freeTag: [...document.querySelectorAll('.ny-course')].filter((a) => a.querySelector('.ny-free')).map((a) => a.getAttribute('href')),
    first: document.querySelector('.ny-course') && document.querySelector('.ny-course').getAttribute('href'), firstOn: document.querySelector('.ny-course.on') === document.querySelector('.ny-course'),
    match: !document.querySelector('[data-match]').hidden && /Computational Biology/.test(document.querySelector('[data-match]').textContent),
    who: document.querySelectorAll('.ny-who > div').length, whoBeforeCmp: document.getElementById('for-who').compareDocumentPosition(document.querySelector('.ny-cmp')) === 4,
    ins: document.getElementById('instructors').hidden ? 0 : document.querySelectorAll('.ny-in1').length,
    pc: !document.querySelector('[data-pcw]').hidden && document.querySelector('[data-pc]').textContent,
    proof: document.querySelector('[data-proof]').hidden ? 0 : document.querySelectorAll('[data-proof] button').length,
    xss: !!window.__xss, wide: document.documentElement.scrollWidth - innerWidth }));
  check(`offer+ ${tag}: free first lecture button in the hero`, v.freeCta);
  check(`offer+ ${tag}: courses with a free lecture are marked`, v.freeTag.length === 1 && /computational-biology/.test(v.freeTag[0]), v.freeTag.join(','));
  check(`offer+ ${tag}: ad link ?c= puts that course first and names it`, /computational-biology/.test(v.first) && v.firstOn && v.match, JSON.stringify(v));
  check(`offer+ ${tag}: "who is it for" has 4 groups, before the comparison`, v.who === 4 && v.whoBeforeCmp);
  check(`offer+ ${tag}: instructors shown`, v.ins === 4, v.ins);
  check(`offer+ ${tag}: price per course shown (2499 / 3 courses -> under 840)`, /840/.test(v.pc || ''), v.pc);
  check(`offer+ ${tag}: two student messages next to the final button`, v.proof === 2);
  check(`offer+ ${tag}: names and titles from the database cannot run code`, !v.xss);
  if (phone) check('offer+ phone: no sideways page scroll', v.wide <= 1, v.wide + 'px');
  // reminder form: bad email is caught on the page, good one is saved
  await pg.fill('#rem-e', 'not-an-email'); await pg.click('[data-rem] button'); await pg.waitForTimeout(200);
  const bad = await pg.textContent('[data-remmsg]');
  check(`offer+ ${tag}: reminder rejects a bad email without sending`, /صحيح/.test(bad) && !(st.remind || []).length, bad);
  await pg.fill('#rem-e', 'student@example.com'); await pg.fill('#rem-p', '+201000000000'); await pg.click('[data-rem] button'); await pg.waitForTimeout(500);
  const good = await pg.textContent('[data-remmsg]');
  const sent = (st.remind || [])[0] || {};
  check(`offer+ ${tag}: reminder saved with email, WhatsApp and ad source`, sent.p_email === 'student@example.com' && sent.p_phone === '+201000000000' && sent.p_source === 'new-year:fb' && /سنرسل/.test(good), JSON.stringify(sent) + ' ' + good);
  await pg.click('[data-proof] button'); await pg.waitForTimeout(200);
  check(`offer+ ${tag}: tapping a message by the final button opens it large`, await pg.evaluate(() => document.querySelector('[data-lb]').open));
  check(`offer+ ${tag}: no JS errors`, st.errors.length === 0, st.errors.slice(0, 2).join(' | '));
  await ctx.close();
}

await browser.close(); server.close();
const failed = results.filter((r) => !r.ok);
for (const r of results) console.log(`${r.ok ? 'PASS' : 'FAIL'}  ${r.name}${r.ok || !r.detail ? '' : '  — ' + r.detail}`);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length ? 1 : 0);
