import { sec } from './secrets.ts';

// Fawaterk API v3 (v2 is retired on 1 Jan 2027).
// v3 authenticates with OAuth client credentials (vendor dashboard → Integrations → OAuth client credentials):
// POST /oauth/token {grant_type:'client_credentials', client_id, client_secret} → Bearer token for /api/v3/*.
// While FAWATERK_CLIENT_ID / FAWATERK_CLIENT_SECRET are not set we keep using v2 with the vendor API key.

export const fawaterkBase = () => (sec('FAWATERK_BASE_URL') || 'https://app.fawaterk.com').replace(/\/+$/, '');
export const fawaterkV3 = () => !!(sec('FAWATERK_CLIENT_ID') && sec('FAWATERK_CLIENT_SECRET'));
export const fawaterkOn = () => !!(sec('FAWATERK_API_KEY') || fawaterkV3());
// webhook signatures are HMAC-SHA256 with the vendor API key (same key in v2 and v3)
export const fawaterkSigningKey = () => sec('FAWATERK_VENDOR_KEY') || sec('FAWATERK_API_KEY');
// v2 invoice ids are numeric; a v3 intent_key is not (the docs say UUID, live keys look like "zyacmyd9hp6izksakq")
export const isIntentKey = (ref: string | null | undefined) => !!ref && !/^\d+$/.test(ref) && /^[A-Za-z0-9-]{8,64}$/.test(ref);

let tok: { v: string; exp: number; base: string; id: string } | null = null;

export async function fawaterkToken(): Promise<string> {
  const base = fawaterkBase(), id = sec('FAWATERK_CLIENT_ID');
  if (tok && tok.base === base && tok.id === id && Date.now() < tok.exp) return tok.v;
  const r = await fetch(`${base}/oauth/token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ grant_type: 'client_credentials', client_id: id, client_secret: sec('FAWATERK_CLIENT_SECRET') }),
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok || !d.access_token) throw new Error(`fawaterk oauth ${r.status}: ${String(d.message || d.error || '').slice(0, 120)}`);
  tok = { v: d.access_token, exp: Date.now() + Math.max(60, Number(d.expires_in) || 3600) * 1000 - 120_000, base, id };
  return tok.v;
}

export async function fawaterkV3Call(path: string, body: unknown): Promise<any> {
  const call = async () => fetch(`${fawaterkBase()}${path}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await fawaterkToken()}`, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(body),
  });
  let r = await call();
  if (r.status === 401) { tok = null; r = await call(); }   // token revoked or expired early: one fresh exchange
  const d = await r.json().catch(() => null);
  if (!r.ok || !d || d.status !== 'success') throw new Error(`fawaterk ${path} ${r.status}: ${JSON.stringify(d).slice(0, 200)}`);
  return d.data;
}
