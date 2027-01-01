// Resend -> delivery status (delivered / bounced / complained ...). Signed by Svix: HMAC-SHA256 over "id.timestamp.body".
// Secret: RESEND_WEBHOOK_SECRET (whsec_...). Without it every request is refused.
// Opens and clicks are NOT taken from Resend: email-track already records them, so nothing is counted twice.
const SB = Deno.env.get('SUPABASE_URL')!, KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const KIND: Record<string, string> = { 'email.delivered': 'delivered', 'email.delivery_delayed': 'delayed', 'email.bounced': 'bounced', 'email.complained': 'complained', 'email.failed': 'failed', 'email.suppressed': 'suppressed' };

export async function verify(secret: string, id: string, ts: string, body: string, sigs: string, now = Date.now()) {
  if (!secret || !id || !/^\d+$/.test(ts) || Math.abs(now / 1000 - Number(ts)) > 300) return false;
  const raw = Uint8Array.from(atob(secret.replace(/^whsec_/, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('raw', raw, { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
  const data = new TextEncoder().encode(`${id}.${ts}.${body}`);
  for (const s of sigs.split(' ')) {
    const [v, b64] = s.split(',');
    if (v !== 'v1' || !b64) continue;
    try { if (await crypto.subtle.verify('HMAC', key, Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)), data)) return true; } catch { /* malformed signature */ }
  }
  return false;
}

export function toRow(id: string, e: any) {
  const kind = KIND[e?.type]; if (!kind) return null;
  const d = e.data ?? {}, b = d.bounce ?? d.suppressed ?? d.failed ?? {};
  return { p_event: id, p_provider: d.email_id ?? null, p_email: Array.isArray(d.to) ? d.to[0] : d.to ?? null, p_kind: kind,
    p_detail: [b.type, b.subType, b.message ?? b.reason].filter(Boolean).join(' | ') || null, p_hard: b.type === 'Permanent', p_at: e.created_at ?? null };
}

export async function handle(req: Request) {
  if (req.method !== 'POST') return new Response('method', { status: 405 });
  const body = await req.text(), id = req.headers.get('svix-id') ?? '';
  let secret = Deno.env.get('RESEND_WEBHOOK_SECRET') ?? '';
  if (!(await verify(secret, id, req.headers.get('svix-timestamp') ?? '', body, req.headers.get('svix-signature') ?? ''))) return new Response('bad signature', { status: 401 });
  let row; try { row = toRow(id, JSON.parse(body)); } catch { return new Response('bad json', { status: 400 }); }
  if (!row) return new Response('ignored');
  const r = await fetch(`${SB}/rest/v1/rpc/record_email_delivery`, { method: 'POST', headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' }, body: JSON.stringify(row) });
  if (!r.ok) { console.error('record_email_delivery', r.status); return new Response('retry', { status: 500 }); }   // Resend tries again
  return new Response('ok');
}
if (import.meta.main) Deno.serve(handle);
