// Admin → payments: every row shows the customer's WhatsApp number (link, search, CSV). Fake backend, real page.  node tests/e2e/admin_payments_whatsapp.mjs [screenshots folder]
import { createRequire } from 'node:module'; import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert';
const { chromium } = createRequire('/opt/npm-tools/node_modules/')('playwright');
const ROOT = path.resolve('docs'), BASE = 'http://localhost:8797', T = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.woff2': 'font/woff2' };
const now = new Date().toISOString(), P = (id, name, wa, phone, o = {}) => ({ id, user_id: id, gateway: 'manual', manual_method: 'instapay', manual_ref: 'r' + id, purpose: 'subscription', status: 'paid', amount_egp: 499, fee_egp: 0, currency: 'EGP', created_at: now, paid_at: now, profiles: { full_name: name, whatsapp: wa, phone }, plans: { name: '6 أشهر' }, ...o });
const pays = [P('1', 'منى علي', '+201149493216', '+201149493216', { status: 'pending' }), P('2', 'سارة <b>', '+966535249873', null), P('3', 'هاتف فقط', null, '+201012345678'), P('4', 'بلا رقم', null, null)];
let q = '';
const srv = http.createServer((req, res) => {
  const u = new URL(req.url, BASE), send = (b, t = 'application/json') => { res.writeHead(200, { 'Content-Type': t }); res.end(b); };
  if (/^\/(rest|auth|functions|storage)\//.test(u.pathname)) {
    if (u.pathname === '/rest/v1/payments') { const s = u.searchParams.get('select') || ''; if (s.includes('profiles(')) q = s; return send(JSON.stringify(pays)); }
    if (u.pathname === '/rest/v1/profiles') return send(JSON.stringify([{ id: 'a', role: 'admin', full_name: 'المدير', phone: '+201', whatsapp: '+201' }]));
    if (u.pathname === '/auth/v1/user') return send('{"id":"a","email":"a@t.co"}');
    return send(u.pathname.includes('/rpc/') ? 'null' : '[]');
  }
  let p = path.join(ROOT, u.pathname); if (!fs.existsSync(p)) { res.writeHead(404); return res.end(); }
  let b = fs.readFileSync(p); if (p.endsWith('config.js')) b = b.toString().replace('https://qdlvvwwlsofcngedoaya.supabase.co', BASE); send(b, T[path.extname(p)] || 'application/octet-stream');
}).listen(8797);
const br = await chromium.launch({ executablePath: fs.existsSync('/usr/bin/google-chrome') ? '/usr/bin/google-chrome' : undefined, args: ['--no-sandbox'] });
try {
  for (const [name, width] of [['desktop', 1360], ['phone', 390]]) {
    const pg = await br.newPage({ viewport: { width, height: 860 } }); const errs = []; pg.on('pageerror', (e) => errs.push(String(e)));
    await pg.goto(BASE + '/teach.html'); await pg.evaluate(() => localStorage.setItem('biosyn.session', JSON.stringify({ access_token: 'x.e30.x', refresh_token: 'r', expires_at: Math.floor(Date.now() / 1000) + 3600, expires_in: 3600, user: { id: 'a', email: 'a@t.co' } })));
    await pg.goto(BASE + '/admin.html#payments'); await pg.waitForSelector('[data-psel="1"]', { timeout: 15000 });
    assert.match(q, /profiles\([^)]*whatsapp/);
    const links = await pg.$$eval('a[href^="https://wa.me/"]', (a) => a.map((x) => x.textContent.trim() + ' ' + x.href).filter((x) => x.startsWith('+')));
    assert.deepEqual(links, ['+201149493216 https://wa.me/201149493216', '+966535249873 https://wa.me/966535249873', '+201012345678 https://wa.me/201012345678']);
    if (process.argv[2]) await pg.screenshot({ path: `${process.argv[2]}/pay-${name}.png` });
    await pg.fill('#pq', '01149493216'); assert.equal(await pg.locator('[data-psel]').count(), 1); await pg.fill('#pq', '9665352'); assert.equal(await pg.locator('[data-psel]').count(), 1); await pg.fill('#pq', '');
    const [dl] = await Promise.all([pg.waitForEvent('download'), pg.click('#pcsv')]); const csv = fs.readFileSync(await dl.path(), 'utf8'); assert.match(csv, /"واتساب"/); assert.match(csv, /"\t\+201149493216"/);
    assert.ok(await pg.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'page scrolls sideways'); assert.deepEqual(errs, []); console.log('✓ ' + name);
  }
} finally { await br.close(); srv.close(); }
