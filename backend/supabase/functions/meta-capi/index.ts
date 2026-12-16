import { admin, asUser, currentUser } from './_shared/db.ts';
import { cors, withCors, json } from './_shared/lib.ts';
import { sendMetaPurchase } from './_shared/track.ts';

// Admin only. POST { payment_ids: uuid[] } -> sends the server-side Meta Purchase for payments confirmed by hand
// (InstaPay / Vodafone Cash / PayPal approvals and admin status changes), which never pass through a gateway webhook.
// Same event_id as before (the payment id), so sending twice is de-duplicated by Meta.
Deno.serve(withCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const user = await currentUser(req);
  if (!user) return json({ error: 'unauthorized' }, 401);
  const { data: isAdmin } = await asUser(req).rpc('is_admin');
  if (!isAdmin) return json({ error: 'admin only' }, 403);
  const b = await req.json().catch(() => ({}));
  const ids = (Array.isArray(b.payment_ids) ? b.payment_ids : [b.payment_id]).filter((x: unknown) => typeof x === 'string' && /^[0-9a-f-]{36}$/i.test(x)).slice(0, 50);
  if (!ids.length) return json({ error: 'payment_ids required' }, 400);
  const sb = admin(), out: Record<string, unknown> = {};
  for (const id of ids) { try { out[id] = await sendMetaPurchase(sb, id); } catch (e) { out[id] = { ok: false, error: String(e).slice(0, 200) }; } }
  return json({ results: out });
}));
