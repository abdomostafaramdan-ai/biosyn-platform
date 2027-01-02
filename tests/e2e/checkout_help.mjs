// The checkout sheet shows the reassurance line and the WhatsApp help button, and still opens the gateway.  node tests/e2e/checkout_help.mjs [screenshots folder]
import { createRequire } from 'node:module'; import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert';
const { chromium } = createRequire('/opt/npm-tools/node_modules/')('playwright'), BASE = 'http://localhost:8798';
const T = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.woff2': 'font/woff2' }; let sent = null;
const srv = http.createServer(async (req, res) => {
  const u = new URL(req.url, BASE); let body = ''; for await (const c of req) body += c; const send = (b, t = 'application/json') => { res.writeHead(200, { 'Content-Type': t }); res.end(b); };
  if (/^\/(rest|auth|functions|storage)\//.test(u.pathname)) {
    if (u.pathname.endsWith('/geo')) return send(JSON.stringify({ country: 'EG', currency: 'EGP', symbol: 'ج.م', factor: 1, decimals: 2, gateways: null, manual: true }));
    if (u.pathname.endsWith('/public_settings')) return send(JSON.stringify({ gateways: ['fawaterk'], instapay: 'x@instapay', vodafone_cash: '01000000000' }));
    if (u.pathname.endsWith('/create-checkout')) { sent = JSON.parse(body); return send(JSON.stringify({ url: BASE + '/terms.html?gw=1', payment_id: 'p1' })); }
    if (u.pathname === '/rest/v1/profiles') return send('[{"id":"a","role":"student","full_name":"س","phone":"+201","whatsapp":"+201"}]');
    return send(u.pathname.includes('/rpc/') ? 'null' : '[]');
  }
  const p = path.join('docs', u.pathname); if (!fs.existsSync(p)) { res.writeHead(404); return res.end(); }
  let b = fs.readFileSync(p); if (p.endsWith('config.js')) b = b.toString().replace('https://qdlvvwwlsofcngedoaya.supabase.co', BASE); send(b, T[path.extname(p)] || 'application/octet-stream');
}).listen(8798);
const br = await chromium.launch({ executablePath: fs.existsSync('/usr/bin/google-chrome') ? '/usr/bin/google-chrome' : undefined, args: ['--no-sandbox'] });
try {
  const pg = await br.newPage({ viewport: { width: 390, height: 844 } }); const errs = []; pg.on('pageerror', (e) => errs.push(String(e)));
  await pg.goto(BASE + '/teach.html'); await pg.evaluate(() => localStorage.setItem('biosyn.session', JSON.stringify({ access_token: 'x.e30.x', refresh_token: 'r', expires_at: Math.floor(Date.now() / 1000) + 3600, user: { id: 'a', email: 'a@t.co' } })));
  await pg.goto(BASE + '/terms.html'); await pg.waitForFunction(() => window.checkout && window.sb);
  await pg.evaluate(() => { checkout({ plan_code: 'monthly', title: 'باقة شهر', price: 349 }); }); await pg.waitForSelector('input[name=gw]');
  const h = pg.locator('.bx-payhelp'); assert.match(await h.innerText(), /بلا تجديد تلقائي[\s\S]*المحاضرة الأولى/); const wa = await pg.getAttribute('[data-wahelp]', 'href'); assert.match(wa, /^https:\/\/wa\.me\/201069151456\?text=/); assert.match(decodeURIComponent(wa), /باقة شهر/);
  assert.equal(await pg.locator('input[name=gw]').first().getAttribute('value'), 'fawaterk'); if (process.argv[2]) await pg.screenshot({ path: process.argv[2] + '/checkout.png' });
  await pg.click('[data-go]'); await pg.waitForURL(/gw=1/); assert.equal(sent.plan_code, 'monthly'); console.log('✓ plan: help shown, gateway still opens');
  await pg.evaluate(() => { checkout({ course_id: 'c1', title: 'دبلومة "x" & y', price: 5000 }); }); await pg.waitForSelector('[data-wahelp]'); assert.doesNotMatch(await pg.locator('.bx-payhelp').innerText(), /المحاضرة الأولى/); assert.deepEqual(errs, []); console.log('✓ interactive course: only the WhatsApp button');
} finally { await br.close(); srv.close(); }
