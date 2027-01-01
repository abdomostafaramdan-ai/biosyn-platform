// Instructor sign-up and the e-mailed link on the real pages, against a small TUS server that breaks the connection on purpose.
// node tests/e2e/demo_upload.mjs <path to tus.min.js 4.1.0>
import { chromium } from 'playwright'; import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert';
const ROOT = path.resolve('docs'), PORT = 8797, BASE = `http://localhost:${PORT}`, TUS = fs.readFileSync(process.argv[2]), TOK = '11111111-1111-4111-8111-111111111111';
const T = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp' };
const up = {}, log = []; let slots = 0, drop = 0, dead = false, known = false, maxPiece = 0, prof = { phone: null, whatsapp: null, role: 'student' };
const srv = http.createServer(async (req, res) => {
  const u = new URL(req.url, BASE), cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*', 'Access-Control-Expose-Headers': '*' };
  const send = (s, b = '', h = {}) => { res.writeHead(s, { ...cors, 'Content-Type': 'application/json', ...h }); res.end(typeof b === 'object' && !Buffer.isBuffer(b) ? JSON.stringify(b) : b); };
  if (req.method === 'OPTIONS') return send(200);
  if (u.pathname.startsWith('/tus')) {
    const id = req.headers.videoid, h = { 'Tus-Resumable': '1.0.0' };
    if (dead) return req.socket.destroy();
    if (req.method === 'POST') { up[id] = { size: +req.headers['upload-length'], got: 0 }; return send(201, '', { ...h, Location: BASE + '/tus/' + id }); }
    const x = up[u.pathname.split('/').pop()]; if (!x) return send(404);
    if (req.method === 'HEAD') return send(200, '', { ...h, 'Upload-Offset': String(x.got), 'Upload-Length': String(x.size) });
    if (+req.headers['upload-offset'] !== x.got) { req.resume(); return send(409, '', h); } let n = 0;
    for await (const c of req) { n += c.length; if (drop > 0 && n > 1e6) { drop--; x.got += n; return req.socket.destroy(); } } // part of the piece is kept, like Bunny
    x.got += n; maxPiece = Math.max(maxPiece, n); return setTimeout(() => send(204, '', { ...h, 'Upload-Offset': String(x.got) }), 120);
  }
  let b = Buffer.alloc(0); for await (const c of req) b = Buffer.concat([b, c]);
  if (u.pathname === '/functions/v1/bunny-upload') {
    const a = JSON.parse(b); log.push(a.action);
    if (/^create_/.test(a.action)) { const id = '00000000-0000-4000-8000-' + String(++slots).padStart(12, '0'); return send(200, { library_id: '1', video_id: id, signature: 's', expire: Math.floor(Date.now() / 1000) + 86400, endpoint: BASE + '/tus' }); }
    if (a.action === 'invite_info') return a.token === TOK ? send(200, { name: 'Dr. Sara Ali', uploaded: false }) : send(404, { error: 'invalid link' });
    const x = up[a.ref.split('/')[1]]; return x && x.got === x.size ? send(200, { ok: true }) : send(409, { error: 'not received' });
  }
  if (u.pathname === '/auth/v1/signup') { const a = JSON.parse(b); log.push('signup:' + (a.data.demo_video || '-')); return send(200, { id: 'u1', email: a.email, identities: known ? [] : [{ id: 1 }] }); }
  if (u.pathname === '/auth/v1/settings') return send(200, { external: { google: true } });
  if (u.pathname === '/auth/v1/user') return send(200, { id: 'g1', email: 'g@t.co', user_metadata: { full_name: 'محمد' } });
  if (u.pathname === '/rest/v1/profiles' && req.method === 'GET') return send(200, [{ id: 'g1', ...prof }]);
  if (u.pathname === '/rest/v1/rpc/apply_instructor') { log.push('apply:' + JSON.parse(b).p_video); return send(200, 'true'); }
  if (/^\/(rest|auth|storage|functions)\//.test(u.pathname)) { if (/storage/.test(u.pathname)) log.push('cv'); return send(200, /rest\/v1\/(?!rpc)/.test(u.pathname) ? [] : {}); }
  let p = path.join(ROOT, decodeURIComponent(u.pathname)); if (!p.startsWith(ROOT) || !fs.existsSync(p) || fs.statSync(p).isDirectory()) return send(404);
  let f = fs.readFileSync(p); if (p.endsWith('config.js')) f = f.toString().replace('https://qdlvvwwlsofcngedoaya.supabase.co', BASE); send(200, f, { 'Content-Type': T[path.extname(p)] || 'application/octet-stream' });
});
await new Promise((r) => srv.listen(PORT, r));
const br = await chromium.launch({ executablePath: fs.existsSync('/usr/bin/google-chrome') ? '/usr/bin/google-chrome' : undefined, args: ['--no-sandbox'] });
const video = '/tmp/demo-e2e.mp4'; fs.writeFileSync(video, Buffer.alloc(17e6, 7)); fs.writeFileSync('/tmp/cv-e2e.pdf', '%PDF-1.4');
const page = async (ctx) => { const pg = await ctx.newPage(); pg.errs = []; pg.on('pageerror', (e) => pg.errs.push(e.message)); pg.on('dialog', (d) => d.accept());
  await pg.route((u) => u.host !== `localhost:${PORT}`, (r) => r.request().url().includes('tus.min.js') ? r.fulfill({ body: TUS, contentType: 'text/javascript' }) : /pwned/.test(r.request().url()) ? r.fulfill({ body: '' }) : r.abort()); return pg; };
const fill = async (pg, mail) => {
  await pg.goto(BASE + '/login.html?mode=signup&as=instructor'); await pg.waitForSelector('#r-cc option', { state: 'attached' }); await pg.waitForTimeout(400);
  await pg.fill('#r-n', 'سارة علي'); await pg.fill('#r-e', mail); await pg.fill('#r-ph', '01012345678'); await pg.fill('#r-p', 'Xk29-long-pass!'); await pg.fill('#r-sp', 'أحياء جزيئية');
  await pg.setInputFiles('#r-cv', '/tmp/cv-e2e.pdf'); await pg.setInputFiles('#r-vid', video); await pg.check('#r-c'); await pg.click('#f-up button[type=submit]');
};
const ok = (t) => console.log('✓ ' + t);
try {
  // 1) the application is filed before the video, the connection drops twice, the upload still finishes
  drop = 2; let ctx = await br.newContext({ viewport: { width: 390, height: 844 } }), pg = await page(ctx); await fill(pg, 'a@t.co');
  await pg.waitForSelector('#demo-up'); const at = log.findIndex((x) => x.startsWith('signup:1/')); assert(at > log.indexOf('cv') && !log.includes('demo_done'), log.join());
  if (process.env.SHOTS) await pg.waitForTimeout(900).then(() => pg.screenshot({ path: process.env.SHOTS + '/demo-up.png' }));
  await pg.waitForSelector('#auth-sent', { timeout: 40000 }); assert.equal(up['00000000-0000-4000-8000-000000000001'].got, 17e6); assert(maxPiece <= 5 * 1048576); assert(log.includes('demo_done')); assert.equal(drop, 0);
  assert.match(await pg.textContent('#auth-sent'), /وصل طلب الانضمام/); assert.deepEqual(pg.errs, []); ok('sign-up: application first, two dropped connections, video complete');
  // 2) an address that already has an account is told so, and nothing is uploaded
  known = true; const before = log.length; ctx = await br.newContext(); pg = await page(ctx); await fill(pg, 'b@t.co'); await pg.waitForFunction(() => /مسجّل بالفعل/.test(document.querySelector('#m-up').textContent));
  assert(!log.slice(before).includes('demo_done') && !(await pg.$('#demo-up'))); known = false; ok('sign-up: existing account is told, no lost upload');
  // 3) finish later
  ctx = await br.newContext(); pg = await page(ctx); await fill(pg, 'c@t.co'); await pg.waitForSelector('#du-later'); await pg.click('#du-later'); await pg.waitForSelector('#auth-sent'); assert.match(await pg.textContent('#auth-sent'), /رابط رفعه على بريدك/); ok('sign-up: finish later');
  // 4) the e-mailed link: the page is closed half-way and reopened with the same file
  ctx = await br.newContext(); pg = await page(ctx); const go = async () => { await pg.goto(BASE + '/demo-video.html?t=' + TOK); await pg.waitForFunction(() => /Sara/.test(document.querySelector('h1').textContent)); await pg.setInputFiles('#dv-file', { name: 'demo.mp4', mimeType: 'video/mp4', buffer: Buffer.alloc(0) }).catch(() => {}); await pg.setInputFiles('#dv-file', video); await pg.click('#dv-btn'); };
  const n0 = slots; await go(); const id = '00000000-0000-4000-8000-' + String(n0 + 1).padStart(12, '0'); while (!(up[id] && up[id].got >= 5e6)) await pg.waitForTimeout(40);
  const half = up[id].got; assert(half < 17e6, 'too fast to interrupt'); await pg.reload(); await go(); await pg.waitForFunction(() => /وصلنا الفيديو/.test(document.body.textContent), null, { timeout: 30000 });
  assert.equal(slots, n0 + 1, 'continued on the same video'); assert.equal(up[id].got, 17e6); assert(log.includes('confirm_invite_demo')); assert.deepEqual(pg.errs, []); ok(`link: reopened at ${Math.round(half / 1e6)} of 17 MB and continued`);
  // 5) a wrong link
  await pg.goto(BASE + '/demo-video.html?t=x'); await pg.waitForFunction(() => /غير صالح/.test(document.querySelector('#dv-hi').textContent)); ok('link: wrong token explained');
  // 6) "instructor account" through Google: the choice survives the trip, the form asks for CV + video, and the application is filed
  const sess = JSON.stringify({ access_token: 'x.e30.x', refresh_token: 'r', expires_at: Math.floor(Date.now() / 1000) + 3600, user: { id: 'g1', email: 'g@t.co', user_metadata: { full_name: 'محمد' } } });
  ctx = await br.newContext({ viewport: { width: 390, height: 844 } }); pg = await page(ctx); await pg.goto(BASE + '/teach.html'); const href = await pg.getAttribute('a[href*="as=instructor"]', 'href');
  await pg.goto(BASE + '/' + href); await pg.waitForSelector('#oauth:not([hidden]) #g-btn'); await pg.route('**/auth/v1/authorize**', (r) => r.fulfill({ body: 'google' })); await pg.click('#g-btn'); await pg.waitForURL(/authorize/);
  const back = new URL(pg.url()).searchParams.get('redirect_to'); await pg.evaluate((v) => localStorage.setItem('biosyn.session', v), sess); await pg.goto(back);
  await pg.waitForSelector('#f-ph:not([hidden]) #c-inst:not([hidden])'); assert(await pg.isChecked('input[name="c-type"][value="instructor"]')); assert.match(await pg.textContent('#auth-h'), /كمحاضر/);
  await pg.reload(); await pg.waitForSelector('#f-ph:not([hidden]) #c-inst:not([hidden])');
  if (process.env.SHOTS) await pg.screenshot({ path: process.env.SHOTS + '/google-inst.png', fullPage: true });
  await pg.fill('#c-ph', '01012345678'); await pg.fill('#c-sp', 'أدوية'); await pg.click('#f-ph button[type=submit]'); await pg.waitForFunction(() => /السيرة الذاتية/.test(document.querySelector('#m-ph').textContent));
  await pg.setInputFiles('#c-cv', '/tmp/cv-e2e.pdf'); await pg.setInputFiles('#c-vid', video); await pg.click('#f-ph button[type=submit]');
  await pg.waitForSelector('#demo-up'); assert(log.some((x) => x.startsWith('apply:1/'))); await pg.waitForFunction(() => /وصل طلب الانضمام/.test(document.querySelector('#m-ph').textContent), null, { timeout: 30000 }); assert.deepEqual(pg.errs, []); ok('Google sign-up as instructor: CV, video and application');
  // 7) somebody who already has a complete account can apply too; a plain sign-in still goes straight to the account
  prof = { phone: '+966501234567', whatsapp: '+966501234567', country: 'SA', role: 'student' }; ctx = await br.newContext(); pg = await page(ctx); await pg.goto(BASE + '/teach.html'); await pg.evaluate((v) => localStorage.setItem('biosyn.session', v), sess);
  await pg.goto(BASE + '/' + href); await pg.waitForSelector('#f-ph:not([hidden]) #c-inst:not([hidden])'); assert.equal(await pg.inputValue('#c-ph'), '501234567'); assert.equal(await pg.inputValue('#c-cc'), 'SA');
  await pg.goto(BASE + '/login.html'); await pg.waitForURL(/account/); ok('existing account can apply; plain sign-in unchanged');
  // 8) an instructor goes to the dashboard
  prof.role = 'instructor'; await pg.goto(BASE + '/' + href); await pg.waitForURL(/instructor/); ok('approved instructor goes to the dashboard');
} finally { await br.close(); srv.close(); }
