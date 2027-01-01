// The whole chain on the REAL pages, the REAL edge functions and a REAL (local) Postgres with migrations up to 0201. Nothing leaves this machine.
//   email sent -> delivery webhook -> mail scanner clicks -> a person clicks on a phone -> pages -> registers -> pays -> the three dashboards
// PGDATABASE=t2 node --experimental-strip-types tests/e2e/analytics_journey.mjs [folder for screenshots]
import { chromium } from 'playwright'; import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert'; import { execFileSync } from 'node:child_process'; import { createHmac } from 'node:crypto';
const ROOT = path.resolve('docs'), PORT = 8795, BASE = `http://localhost:${PORT}`, SHOTS = process.argv[2], DB = process.env.PGDATABASE || 't2';
const sql = (q) => execFileSync('psql', ['-h', '/tmp', '-p', '5544', '-U', 'postgres', '-d', DB, '-qAt', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8', maxBuffer: 5e7, stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const lit = (v) => (v == null ? 'null' : `'${String(typeof v === 'object' ? JSON.stringify(v) : v).replace(/'/g, "''")}'`);
const uid = (req) => { const t = (req.headers.authorization || '').replace('Bearer ', ''); return t === 'service' ? 'service' : /^user:/.test(t) ? t.slice(5) : ''; };
const as = (u, q) => `begin; set local role ${u === 'service' ? 'service_role' : u ? 'authenticated' : 'anon'}; select set_config('request.jwt.claim.sub', ${lit(u === 'service' ? '' : u)}, true), set_config('request.jwt.claims', ${lit({ sub: u, role: u ? 'authenticated' : 'anon' })}, true) \\g /dev/null\n${q}; commit;`;
const run = (q) => execFileSync('psql', ['-h', '/tmp', '-p', '5544', '-U', 'postgres', '-d', DB, '-qAt', '-v', 'ON_ERROR_STOP=1'], { input: q, encoding: 'utf8', maxBuffer: 5e7 }).trim();
// ---------- the edge functions, unchanged, with a small Deno stand-in ----------
const env = { SUPABASE_URL: BASE, SUPABASE_SERVICE_ROLE_KEY: 'service', RESEND_WEBHOOK_SECRET: 'whsec_' + Buffer.from('k').toString('base64') }; let H = null;
globalThis.Deno = { env: { get: (k) => env[k] }, serve: (h) => { H = h; } };
await import('../../backend/supabase/functions/email-track/index.ts'); const track = H;
const { handle: hook } = await import('../../backend/supabase/functions/resend-webhook/index.ts');
await import('../../backend/supabase/functions/email-unsub/index.ts'); const unsub = H;
const T = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.json': 'application/json', '.webp': 'image/webp', '.png': 'image/png', '.woff2': 'font/woff2' }, errors = [];
const srv = http.createServer(async (req, res) => {
  const u = new URL(req.url, BASE); let body = ''; for await (const c of req) body += c;
  const send = (s, b, h = {}) => { res.writeHead(s, { 'Access-Control-Allow-Origin': '*', 'Content-Type': 'application/json', ...h }); res.end(b); };
  try {
    if (u.pathname.startsWith('/rest/v1/rpc/')) {
      const fn = u.pathname.split('/').pop(), a = JSON.parse(body || '{}'), set = sql(`select proretset from pg_proc where proname = ${lit(fn)} limit 1`);
      if (!set) return send(404, '{"message":"no function"}');
      const call = `public.${fn}(${Object.entries(a).map(([k, v]) => `${k} => ${lit(v)}`).join(', ')})`;
      const out = run(as(uid(req), set === 't' ? `select coalesce(json_agg(r), '[]') from ${call} r` : `select to_json(x) from (select ${call}) t(x)`)); return send(200, out || 'null');
    }
    if (u.pathname.startsWith('/rest/v1/')) {
      const t = u.pathname.split('/').pop(), w = [...u.searchParams].filter(([, v]) => /^eq\./.test(v)).map(([k, v]) => `"${k}"::text = ${lit(v.slice(3))}`);
      const or = (u.searchParams.get('order') || '').split(',').filter(Boolean).map((o) => o.split('.')[0] + (o.includes('.desc') ? ' desc' : '')).join(',');
      if (req.method !== 'GET') return send(200, '[]');
      try { return send(200, run(as(uid(req), `select coalesce(json_agg(r), '[]') from (select * from public."${t}" ${w.length ? 'where ' + w.join(' and ') : ''} ${or ? 'order by ' + or : ''} limit 200) r`))); } catch { return send(200, '[]'); }
    }
    if (u.pathname === '/functions/v1/geo') return send(200, JSON.stringify({ country: req.headers['x-cc'] || 'EG', currency: 'EGP', symbol: 'ج.م', factor: 1, decimals: 2, gateways: [] }));
    if (u.pathname === '/functions/v1/email-track') { const r = await track(new Request(BASE + req.url, { headers: { 'user-agent': req.headers['user-agent'] || '' } })); const h = Object.fromEntries(r.headers); if (h.location) h.location = h.location.replace('https://biosyneg.com', BASE); return send(r.status, Buffer.from(await r.arrayBuffer()), h); }   // same path, local host
    if (/^\/(auth|functions)\/v1/.test(u.pathname)) return send(200, '{}');
    let p = path.join(ROOT, decodeURIComponent(u.pathname)); if (p.endsWith('/')) p += 'index.html'; if (!fs.existsSync(p)) p += '.html';
    if (!p.startsWith(ROOT) || !fs.existsSync(p)) return send(404, 'no');
    let b = fs.readFileSync(p); if (p.endsWith('config.js')) b = b.toString().replace('https://qdlvvwwlsofcngedoaya.supabase.co', BASE);
    send(200, b, { 'Content-Type': T[path.extname(p)] || 'application/octet-stream' });
  } catch (e) { errors.push(u.pathname + ' ' + String(e.stderr || e).slice(0, 300)); send(400, JSON.stringify({ message: String(e.stderr || e).slice(0, 200) })); }
});
await new Promise((r) => srv.listen(PORT, r));
const step = (t) => console.log('✓ ' + t);
// ---------- data ----------
sql(`delete from visits; delete from email_events; delete from growth_clicks; delete from email_delivery; delete from campaign_recipients; delete from email_campaigns; delete from payments; delete from email_outbox; delete from legacy_users; delete from email_optouts;
  insert into app_settings(key, value) values ('site_url', 'https://biosyneg.com') on conflict (key) do update set value = excluded.value;
  insert into auth.users(email, created_at, email_confirmed_at) values ('boss@t.co', now() - interval '90 days', now()) on conflict do nothing; update profiles set role = 'admin', full_name = 'المدير', phone = '01000000000', whatsapp = '01000000000' where id = (select id from auth.users where email = 'boss@t.co');
  insert into legacy_users(email, full_name, status) values ('sara@lead.co', 'سارة أحمد', 'sent'), ('office@univ.edu', 'قسم الأحياء', 'sent'), ('quiet@lead.co', 'منى', 'sent'), ('dead@lead.co', 'x', 'sent'); delete from email_outbox;`);
sql(`insert into email_outbox(dedupe_key, to_email, subject, body_html, status, created_at, sent_at) select 'reactivation:' || id, email, 's', '', 'sent', now() - interval '9 days', now() - interval '9 days' from legacy_users; update legacy_users set sent_at = now() - interval '9 days', variant = case when email < 'o' then 'A' else 'B' end`);
const admin = sql(`select id from auth.users where email = 'boss@t.co'`);
const cid = sql(`insert into email_campaigns(name, subject, heading, body, cta_label, cta_url, audience) values ('حملة الاختبار الكاملة', '{name}، دورات جديدة', 'مرحبًا {name}', 'نص الرسالة التجريبية هنا', 'الباقات', 'pricing.html?utm_source=campaign&utm_medium=email&utm_campaign=journey', 'legacy_pending') returning id`).split('\n')[0];
sql(`update email_campaigns set status = 'scheduled', scheduled_at = now() - interval '1 minute' where id = '${cid}'; update site_content set data = data || '{"total_daily_cap":8000}' where key = 'reactivation'; insert into site_content(key, data) values ('reactivation', '{"total_daily_cap":8000}') on conflict do nothing; select campaign_tick()`);
assert.equal(sql(`select count(*) from email_outbox where status = 'pending' and dedupe_key like 'campaign:%'`), '4'); step('scheduled campaign started by itself and queued 4 emails');
sql(`update email_outbox set status = 'sent', provider_id = 're_' || split_part(to_email, '@', 1), sent_at = now() - interval '1 hour' where dedupe_key like 'campaign:%'`);
// ---------- delivery webhook (signed) ----------
const wh = (type, who, extra = {}, sig) => { const b = JSON.stringify({ type, created_at: new Date().toISOString(), data: { email_id: 're_' + who.split('@')[0], to: [who], ...extra } }), ts = String(Math.floor(Date.now() / 1000)), id = type + who; return hook(new Request(BASE, { method: 'POST', body: b, headers: { 'svix-id': id, 'svix-timestamp': ts, 'svix-signature': sig || 'v1,' + createHmac('sha256', 'k').update(`${id}.${ts}.${b}`).digest('base64') } })); };
for (const w of ['sara@lead.co', 'office@univ.edu', 'quiet@lead.co']) assert.equal((await wh('email.delivered', w)).status, 200);
await wh('email.delivered', 'sara@lead.co'); await wh('email.bounced', 'dead@lead.co', { bounce: { type: 'Permanent', subType: 'General', message: 'no such user' } });
assert.equal((await wh('email.delivered', 'x@x.co', {}, 'v1,AAAA')).status, 401); assert.equal(sql('select count(*) from email_delivery'), '4'); step('webhook: 3 delivered, 1 bounced, a repeat ignored, a forged one refused');
// ---------- the scanner: opens the link 15 s after sending, from a data centre, and runs the page ----------
const tok = (e) => sql(`select token from campaign_recipients where email = '${e}'`), link = (e) => `${BASE}/functions/v1/email-track?t=${tok(e)}&l=cta`;
sql(`update email_outbox set sent_at = now() - interval '15 seconds' where to_email = 'office@univ.edu'`);
const br = await chromium.launch({ args: ['--disable-blink-features=AutomationControlled'] });
const person = async (o, cc) => { const c = await br.newContext(o); await c.addInitScript(() => Object.defineProperty(navigator, 'webdriver', { get: () => false })); await c.route(/^https?:\/\/(?!localhost)/, (r) => r.abort()); await c.route(/functions\/v1\/geo/, (r) => r.continue({ headers: { ...r.request().headers(), 'x-cc': cc } })); return c; };
const WIN = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/155.0.0.0 Safari/537.36', PHONE = 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Mobile Safari/537.36';
let c = await person({ userAgent: WIN }, 'NL'), p = await c.newPage(); await p.goto(link('office@univ.edu')); await p.waitForTimeout(1500); await c.close();
assert.equal(sql(`select auto from growth_clicks where email = 'office@univ.edu'`), 't'); step('mail scanner: click stored and labelled automatic');
// ---------- Sara on her phone ----------
c = await person({ userAgent: PHONE, viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true }, 'EG'); p = await c.newPage(); const jsErr = []; p.on('pageerror', (e) => jsErr.push(String(e)));
await p.goto(link('sara@lead.co')); await p.waitForTimeout(1500); assert(!/[?&]ec=/.test(p.url()) && !/sara/.test(p.url()), 'click id or email left in the address bar: ' + p.url());
await p.mouse.wheel(0, 600); await p.touchscreen.tap(200, 20); await p.waitForTimeout(1500); await p.goto(BASE + '/course-python-in-bioinformatics.html'); await p.waitForTimeout(1200);
await p.goto(BASE + '/new-year.html?utm_source=site&utm_medium=topbar&utm_campaign=newyear'); await p.waitForTimeout(1200);
await p.goto(BASE + '/login.html?mode=signup'); await p.waitForTimeout(1200);
await p.goto(BASE + '/pricing.html', { referer: 'https://accounts.google.com/' }); await p.waitForTimeout(1200);      // back from «sign in with Google»
const vid = await p.evaluate(() => localStorage.getItem('biosyn.vid'));
assert.equal(sql(`select count(distinct sid) || '/' || count(distinct source) from visits where vid = '${vid}'`), '1/1', 'our own banner split the session'); step('our own banner link and coming back from Google sign-in no longer starts a new session or steals the source');
assert(Number(sql(`select coalesce(max(eng_ms), 0) from visits where vid = '${vid}' and act`)) >= 1000, 'no engagement recorded'); step('visible time and real gestures recorded: ' + sql(`select string_agg(path || '=' || coalesce(eng_ms, 0), ' ' order by at) from visits where vid = '${vid}'`));
// registers with ANOTHER address, comes back signed in, pays
sql(`insert into auth.users(email, created_at, email_confirmed_at) values ('sara.personal@gmail.co', now(), now())`); const sara = sql(`select id from auth.users where email = 'sara.personal@gmail.co'`); sql(`insert into profiles(id, full_name) values ('${sara}', 'سارة أحمد') on conflict (id) do nothing; update profiles set phone = '01000000000', whatsapp = '01000000000' where id = '${sara}'`);
const login = (ctx, id, email) => ctx.addInitScript(([i, e]) => { if (location.protocol === 'about:') return; localStorage.setItem('biosyn.hb', String(Date.now())); localStorage.setItem('biosyn.session', JSON.stringify({ access_token: 'user:' + i, refresh_token: 'x', expires_at: Date.now() / 1000 + 9e5, user: { id: i, email: e } })); }, [id, email]);
await login(c, sara, 'sara.personal@gmail.co'); await p.goto(BASE + '/pricing.html'); await p.waitForTimeout(1500); await c.close();
sql(`insert into payments(user_id, gateway, purpose, plan_id, amount_egp, fee_egp, status, paid_at) select '${sara}', 'manual', 'subscription', id, 499, 0, 'paid', now() from plans where code = 'annual'`);
// ---------- what the dashboards say, as the manager sees them ----------
c = await person({ userAgent: WIN, viewport: { width: 1440, height: 900 } }, 'EG'); await login(c, admin, 'boss@t.co'); p = await c.newPage(); p.on('pageerror', (e) => jsErr.push(String(e)));
const show = async (h, n) => { await p.goto('about:blank'); await p.goto(`${BASE}/admin.html#${h}`); await p.waitForFunction(() => { const m = document.querySelector('#main'); return m && !m.querySelector('.bx-loading') && m.children.length && m.innerText.length > 80; }, null, { timeout: 15000 }); await p.waitForTimeout(900); if (SHOTS) await p.screenshot({ path: `${SHOTS}/${n}.png`, fullPage: true }); return p.innerText('#main'); };
let t = await show('mailcampaigns', 'campaigns'); assert(/اشتروا بعد الضغط[\s\S]{0,20}499|499[\s\S]{0,10}ج\.م/.test(t), t.slice(0, 900)); assert(t.includes('استُبعد 1 ضغط آلي')); step('«حملات البريد»: one sale of 499, one automatic click left out');
await p.click('[data-r]'); await p.waitForSelector('#cr-l table'); let m = await p.innerText('#cr-l'); assert(m.includes('sara@lead.co') && m.includes('499') && !m.includes('office@univ.edu'), m); if (SHOTS) await p.screenshot({ path: `${SHOTS}/campaign-report.png` });
await p.click('[data-f="bounced"]'); await p.waitForFunction(() => document.querySelector('#cr-l').innerText.includes('dead@lead.co')); step('campaign report: Sara clicked and paid; dead@ bounced');
t = await show('mailgrowth', 'growth'); await p.waitForTimeout(800); t = await p.innerText('#main'); assert(/سارة|sara@lead\.co/.test(t) && t.includes('دورة: python-in-bioinformatics'), 'journey missing');
await p.fill('#gx-pe', 'sara@lead.co'); await p.click('#gx-pf button'); await p.waitForSelector('.gx-tl'); m = await p.innerText('#gx-pr'); assert(m.includes('sara.personal@gmail.co') && m.includes('دفع') && m.includes('وصلت') && m.includes('ضغط') && m.includes('زار صفحة'), m); if (SHOTS) await p.screenshot({ path: `${SHOTS}/person.png`, fullPage: true }); step('person log: sent, delivered, clicked, pages visited');
t = await show('traffic', 'traffic'); assert(/استُبعد من الأرقام 1 زائر آلي/.test(t.replace(/\s+/g, ' ')), t.slice(0, 600)); assert(t.includes('معدل الارتداد')); step('«زيارات المنصة»: scanner left out of the visitors');
t = await show('campaign', 'reactivation'); assert(t.includes('عادوا بعد الرسالة')); t = await show('insights', 'insights'); assert(t.includes('499')); step('reactivation and insights pages render');
// ---------- the four sources agree ----------
const a = JSON.parse(run(as(admin, `select row_to_json(x) from campaign_analytics() x where id = '${cid}'`))), g = JSON.parse(run(as(admin, `select growth_dashboard(30, '${cid}')`))).k, tr = JSON.parse(run(as(admin, `select admin_traffic(now() - interval '1 day', now())`))).range;
assert.deepEqual([a.sent, a.delivered, a.bounced, a.clicked, a.clicked_auto, a.purchases, Number(a.revenue), a.new_accounts], [4, 3, 1, 1, 1, 1, 499, 1]);
assert.deepEqual([g.sent, g.delivered, g.bounced, g.clicked, g.clicked_auto, g.buyers, Number(g.revenue), g.signups, g.landed], [4, 3, 1, 1, 1, 1, 499, 1, 1]); assert.deepEqual([tr.visitors, tr.auto_v, tr.paid, Number(tr.revenue)], [1, 1, 1, 499]);
step('webhook log = database = API = dashboard');
// English mode: every visible string on these pages has a translation
const miss = new Set(); await c.addInitScript(() => { if (location.protocol !== 'about:') localStorage.setItem('biosyn.lang', 'en'); });
for (const h of ['ads', 'finance', 'seo', 'mailcampaigns', 'mailgrowth', 'traffic', 'campaign', 'insights']) { await show(h, 'en-' + h); if (h === 'mailcampaigns') { await p.click('[data-r]'); await p.waitForTimeout(900); } if (h === 'mailgrowth') { await p.fill('#gx-pe', 'sara@lead.co'); await p.click('#gx-pf button'); await p.waitForTimeout(900); } (await p.evaluate(() => [...(window.__i18nMissing || [])])).forEach((x) => miss.add(h + ' | ' + x)); }
console.log('untranslated:', miss.size); if (process.env.MISS) fs.writeFileSync(process.env.MISS, [...miss].join('\n'));
// one-click unsubscribe works with POST only
assert.equal((await unsub(new Request(`${BASE}/u?t=${tok('quiet@lead.co')}`))).status, 302); assert.equal(sql(`select count(*) from email_optouts where email = 'quiet@lead.co'`), '0');
assert.equal((await unsub(new Request(`${BASE}/u?t=${tok('quiet@lead.co')}`, { method: 'POST' }))).status, 200); assert.equal(sql(`select count(*) from email_optouts where email = 'quiet@lead.co'`), '1'); step('one-click unsubscribe: POST works, a scanner GET does not unsubscribe');
await br.close(); srv.close(); console.log('page errors:', jsErr.length ? jsErr : 'none', '| server errors:', errors.length ? errors : 'none'); assert(!jsErr.length);
