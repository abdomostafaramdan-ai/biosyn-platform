// Resend webhook: signature, payload mapping. Run: node --experimental-strip-types backend/tests/email_growth.test.mjs
import assert from 'node:assert'; import { createHmac } from 'node:crypto';
globalThis.Deno = { env: { get: (k) => ({ SUPABASE_URL: 'https://x.test', SUPABASE_SERVICE_ROLE_KEY: 'k', RESEND_WEBHOOK_SECRET: 'whsec_' + Buffer.from('secret-key').toString('base64') })[k] } };
const w = await import('../supabase/functions/resend-webhook/index.ts'), { unsubHeaders } = await import('../supabase/functions/_shared/mail.ts').catch(() => ({}));
const sec = Deno.env.get('RESEND_WEBHOOK_SECRET'), ts = String(Math.floor(Date.now() / 1000)), sign = (b, t = ts) => 'v1,' + createHmac('sha256', 'secret-key').update(`id1.${t}.${b}`).digest('base64');
const body = JSON.stringify({ type: 'email.bounced', created_at: '2026-12-31T10:00:00Z', data: { email_id: 'p1', to: ['A@x.com'], bounce: { type: 'Permanent', subType: 'General', message: 'no such user' } } });
assert(await w.verify(sec, 'id1', ts, body, sign(body))); assert(await w.verify(sec, 'id1', ts, body, 'v1,AAAA ' + sign(body)));
assert(!(await w.verify(sec, 'id1', ts, body + ' ', sign(body)))); assert(!(await w.verify('', 'id1', ts, body, sign(body))));
const old = String(ts - 900); assert(!(await w.verify(sec, 'id1', old, body, sign(body, old))));
assert.deepEqual(w.toRow('id1', JSON.parse(body)), { p_event: 'id1', p_provider: 'p1', p_email: 'A@x.com', p_kind: 'bounced', p_detail: 'Permanent | General | no such user', p_hard: true, p_at: '2026-12-31T10:00:00Z' });
assert.equal(w.toRow('x', { type: 'email.opened', data: {} }), null);
const calls = []; globalThis.fetch = async (u, o) => { calls.push([u, JSON.parse(o.body)]); return new Response('', { status: 200 }); };
const post = (s) => w.handle(new Request('https://x.test', { method: 'POST', body, headers: { 'svix-id': 'id1', 'svix-timestamp': ts, 'svix-signature': s } }));
assert.equal((await post('v1,bad')).status, 401); assert.equal(calls.length, 0); assert.equal((await post(sign(body))).status, 200); assert.equal(calls.length, 1);
if (unsubHeaders) { const t = '00000000-0000-4000-8000-000000000001', h = unsubHeaders(`<a href="https://biosyneg.com/unsubscribe.html?t=${t}">`, 'c@x'); assert.equal(h['List-Unsubscribe-Post'], 'List-Unsubscribe=One-Click'); assert(h['List-Unsubscribe'].includes(t)); assert(!('List-Unsubscribe-Post' in unsubHeaders('<p>receipt</p>', 'c@x'))); console.log('unsub headers ok'); }
console.log('webhook ok');
