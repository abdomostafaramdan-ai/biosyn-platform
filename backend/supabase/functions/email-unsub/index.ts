// One-click unsubscribe (RFC 8058). Gmail and Yahoo POST here from the button next to the sender name.
// A GET never unsubscribes (link scanners open links): it goes to the normal page with its own button.
const SB = Deno.env.get('SUPABASE_URL')!, KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
Deno.serve(async (req) => {
  const t = new URL(req.url).searchParams.get('t') ?? '';
  if (!/^[0-9a-f-]{36}$/i.test(t)) return new Response('invalid', { status: 400 });
  if (req.method !== 'POST') return new Response(null, { status: 302, headers: { Location: 'https://biosyneg.com/unsubscribe.html?t=' + t, 'Referrer-Policy': 'no-referrer' } });
  const r = await fetch(`${SB}/rest/v1/rpc/reactivation_unsubscribe`, { method: 'POST', headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_token: t }) });
  return new Response(r.ok ? 'ok' : 'retry', { status: r.ok ? 200 : 500 });
});
