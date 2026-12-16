import type { admin as AdminFn } from './db.ts';
import { loadSecrets, sec } from './secrets.ts';

type Sb = ReturnType<typeof AdminFn>;

const sha256 = async (s: string) =>
  [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s.trim().toLowerCase())))].map((b) => b.toString(16).padStart(2, '0')).join('');

// Meta Conversions API "Purchase" (server side). event_id = payment id, so it de-duplicates with the browser pixel event.
// Optional: does nothing unless META_PIXEL_ID and META_CAPI_TOKEN are set.
// Match keys: hashed email, phone, external id (user id) and country, plus the browser's _fbp/_fbc cookies, IP and
// user agent saved at checkout (payment_attribution). Returns Meta's answer so callers can show it.
export async function sendMetaPurchase(sb: Sb, paymentId: string) {
  await loadSecrets(sb);
  const pixel = sec('META_PIXEL_ID'), token = sec('META_CAPI_TOKEN');
  if (!pixel || !token) return { ok: false, skipped: 'not configured' };
  const { data: p } = await sb.from('payments').select('id,user_id,amount_egp,fee_egp,paid_at,status,country,plan_id,course_id').eq('id', paymentId).single();
  if (!p || p.status !== 'paid') return { ok: false, skipped: 'not paid' };
  const [{ data: u }, { data: prof }, { data: att }] = await Promise.all([
    sb.auth.admin.getUserById(p.user_id),
    sb.from('profiles').select('phone').eq('id', p.user_id).maybeSingle(),
    sb.from('payment_attribution').select('fbp,fbc,client_ip,client_ua,page_url').eq('payment_id', p.id).maybeSingle(),
  ]);
  const email = u?.user?.email;
  let phone = String(prof?.phone ?? '').replace(/\D/g, '').replace(/^00/, '');
  if (/^01\d{9}$/.test(phone)) phone = '20' + phone.slice(1); // Egyptian local format -> country code
  const ud: Record<string, unknown> = { external_id: [await sha256(String(p.user_id))] };
  if (email) ud.em = [await sha256(email)];
  if (phone.length >= 8) ud.ph = [await sha256(phone)];
  if (p.country && /^[A-Za-z]{2}$/.test(p.country)) ud.country = [await sha256(p.country)];
  if (att?.fbp) ud.fbp = att.fbp;
  if (att?.fbc) ud.fbc = att.fbc;
  if (att?.client_ip) ud.client_ip_address = att.client_ip;
  if (att?.client_ua) ud.client_user_agent = att.client_ua;
  const site = (sec('SITE_URL') || 'https://biosyneg.com').replace(/\/$/, '');
  // Meta rejects events older than 7 days; a late manual approval is sent with the approval time
  const paidMs = new Date(p.paid_at ?? Date.now()).getTime(), t = Math.floor(Math.max(paidMs, Date.now() - 6 * 86400_000) / 1000);
  const body = {
    data: [{
      event_name: 'Purchase', event_time: t, event_id: p.id,
      action_source: 'website', event_source_url: att?.page_url || site + '/account',
      user_data: ud,
      custom_data: { currency: 'EGP', value: Number(p.amount_egp) + Number(p.fee_egp), content_type: 'product', content_ids: [String(p.plan_id ?? p.course_id ?? '')].filter(Boolean) },
    }],
  };
  const r = await fetch(`https://graph.facebook.com/v21.0/${pixel}/events?access_token=${encodeURIComponent(token)}`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
  });
  const txt = (await r.text()).slice(0, 300);
  if (!r.ok) console.error('meta capi failed', r.status, txt);
  return { ok: r.ok, status: r.status, meta: txt };
}
