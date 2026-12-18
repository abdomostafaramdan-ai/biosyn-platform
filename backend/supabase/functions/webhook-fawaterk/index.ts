import { admin, markProcessed, recordEvent, settle } from './_shared/db.ts';
import { cors, json, verifyFawaterk } from './_shared/lib.ts';
import { loadSecrets, sec } from './_shared/secrets.ts';
import { fawaterkOn, fawaterkSigningKey, fawaterkV3, fawaterkV3Call, isIntentKey } from './_shared/fawaterk.ts';

// Fawaterk payments are never trusted from the request body. A webhook, the customer's return to the site
// ({ verify: payment_id }) or the 5-minute sweep ({ sweep: true }) only says "go check"; the invoice is then
// read from Fawaterk's API with our API key and settled only when Fawaterk itself says it is paid in full.

type Sb = ReturnType<typeof admin>;

async function confirm(sb: Sb, paymentId: string) {
  const { data: p } = await sb.from('payments').select('id,status,gateway,gateway_ref,currency,amount_egp,fee_egp,amount_local,fee_local')
    .eq('id', paymentId).maybeSingle();
  if (!p || p.gateway !== 'fawaterk') return { ok: false, reason: 'not found' };
  if (p.status === 'paid') return { ok: true, reason: 'already paid', status: 'paid' };
  // 'failed' is checked too: a retry that got the same open invoice used to mark the attempt holding it as failed,
  // and that invoice is the one the customer then paid. Fawaterk's own answer decides.
  if (!['pending', 'failed'].includes(p.status) || !p.gateway_ref) return { ok: false, reason: 'not open', status: p.status };

  const local = p.currency && p.currency !== 'EGP';
  const expected = local ? Number(p.amount_local) + Number(p.fee_local) : Number(p.amount_egp) + Number(p.fee_egp);
  const isPaid = (v: unknown) => Number(v) === 1 || String(v).toLowerCase() === 'true';
  let paidTotal: number, ref: string;

  if (isIntentKey(p.gateway_ref)) {
    // API v3 transaction (intent_key)
    if (!fawaterkV3()) return { ok: false, reason: 'fawaterk v3 credentials missing', status: 'pending' };
    const t = await fawaterkV3Call('/api/v3/getTransactionData', { intent_key: p.gateway_ref }).catch((e) => { console.error(String(e)); return null; });
    if (!t) return { ok: false, reason: 'fawaterk lookup failed', status: 'pending' };
    if (!isPaid(t.paid)) return { ok: true, reason: 'not paid yet', status: 'pending' };
    const pl = typeof t.pay_load === 'string' ? (() => { try { return JSON.parse(t.pay_load); } catch { return null; } })() : t.pay_load;
    if (pl && pl.payment_id && pl.payment_id !== p.id) console.warn('fawaterk v3 pay_load names another payment', pl.payment_id, p.id);
    // v3 reports `total` converted to EGP; the amount in the charged currency is financial_breakdown.original_amount
    const fb = t.financial_breakdown || null;
    if (!local) paidTotal = Number(t.total);
    else if (fb && fb.original_amount != null && String(fb.original_currency || '').toUpperCase().replace(/^SR$/, 'SAR') === String(p.currency).toUpperCase()) paidTotal = Number(fb.original_amount);
    else {
      // breakdown not written yet: compare in EGP against our own EGP price, allowing 3% for Fawaterk's exchange rate
      const egpExpected = Number(p.amount_egp) + Number(p.fee_egp);
      if (Number(t.total) + 0.01 < egpExpected * 0.97) return { ok: false, reason: `amount too low (EGP): ${t.total} < ${egpExpected}`, status: 'pending' };
      paidTotal = expected;
    }
    ref = String(p.gateway_ref);   // keep the intent_key: it is what getTransactionData and the webhooks use
  } else {
    // API v2 invoice (numeric id) — only for invoices opened before the switch; v2 is retired on 1 Jan 2027
    const base = sec('FAWATERK_BASE_URL') || 'https://app.fawaterk.com';
    const r = await fetch(`${base}/api/v2/getInvoiceData/${encodeURIComponent(p.gateway_ref)}`, {
      headers: { Authorization: `Bearer ${sec('FAWATERK_API_KEY')}`, 'Content-Type': 'application/json' },
    }).catch(() => null);
    const d = r ? await r.json().catch(() => null) : null;
    const inv = d && d.status === 'success' ? d.data : null;
    if (!inv) return { ok: false, reason: 'fawaterk lookup failed', status: 'pending' };
    if (!isPaid(inv.paid)) return { ok: true, reason: 'not paid yet', status: 'pending' };
    paidTotal = Number(inv.total);
    ref = String(inv.id ?? inv.invoice_id ?? p.gateway_ref);
  }

  // Fawaterk may add its own commission on top when the vendor passes fees to the customer: never accept less
  if (paidTotal + 0.01 < expected) return { ok: false, reason: `amount too low: ${paidTotal} < ${expected}`, status: 'pending' };
  const s = await settle(sb, p.id, null, ref, 2, 'fawaterk');
  return { ...s, status: s.ok ? 'paid' : 'pending' };
}

async function adoptByPayload(sb: Sb, ref: string) {
  if (!isIntentKey(ref) || !fawaterkV3()) return null;
  const t = await fawaterkV3Call('/api/v3/getTransactionData', { intent_key: ref }).catch((e) => { console.error(String(e)); return null; });
  const pl = t && (typeof t.pay_load === 'string' ? (() => { try { return JSON.parse(t.pay_load); } catch { return null; } })() : t.pay_load);
  const id = pl && typeof pl.payment_id === 'string' && /^[0-9a-f-]{36}$/i.test(pl.payment_id) ? pl.payment_id : null;
  if (!id) return null;
  const { data } = await sb.from('payments').update({ gateway_ref: ref }).eq('id', id).eq('gateway', 'fawaterk')
    .in('status', ['pending', 'failed']).is('gateway_ref', null).select('id,status');
  if (data && data.length) console.warn('fawaterk: adopted unmatched transaction key from pay_load', ref, id);
  return data && data.length ? data[0] : null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  // Fawaterk posts its webhook as a form (application/x-www-form-urlencoded), our own calls are JSON
  const raw = await req.text().catch(() => '');
  let body: any = null;
  try { body = JSON.parse(raw); } catch {
    try { const f = new URLSearchParams(raw); if ([...f.keys()].length) body = Object.fromEntries(f.entries()); } catch { body = null; }
  }
  if (body && !body.invoice_id) { const alt = body.invoiceId ?? body.data?.invoice_id ?? body.data?.invoiceId; if (alt) body.invoice_id = alt; }
  // v3 webhooks: transaction_key = our intent_key (gateway_ref), transaction_id = Fawaterk's numeric id, status = paid|pending
  const v3key = body && (body.transaction_key ?? body.transactionKey ?? body.data?.transaction_key);
  const sb = admin();
  await loadSecrets(sb);
  if (!fawaterkOn()) return json({ error: 'fawaterk not configured' }, 503);

  // customer came back from the payment page
  if (body && typeof body.verify === 'string') {
    if (!/^[0-9a-f-]{36}$/i.test(body.verify)) return json({ error: 'bad id' }, 400);
    const r = await confirm(sb, body.verify);
    return json({ status: r.status ?? 'unknown' });
  }

  // scheduled sweep: pending Fawaterk payments from the last 3 days
  if (body && body.sweep === true) {
    const since = new Date(Date.now() - 3 * 86400_000).toISOString();
    const { data } = await sb.from('payments').select('id').eq('gateway', 'fawaterk').in('status', ['pending', 'failed'])
      .not('gateway_ref', 'is', null).gte('created_at', since).order('created_at', { ascending: false }).limit(80);
    let paid = 0;
    for (const row of data ?? []) { const r = await confirm(sb, row.id); if (r.status === 'paid' && r.reason === 'fulfilled') paid++; }
    return json({ checked: (data ?? []).length, paid });
  }

  // Fawaterk webhook
  const ref = v3key ? String(v3key) : body && body.invoice_id ? String(body.invoice_id) : '';
  if (!ref && body && body.referenceId) return new Response('ignored', { status: 200 });   // cancel/expiry of an async reference: nothing to settle
  if (!ref) { console.error('fawaterk webhook without transaction_key / invoice_id', raw.slice(0, 300)); return new Response('bad request', { status: 400 }); }
  const vendor = fawaterkSigningKey();
  const signed = vendor ? await verifyFawaterk(body, vendor) : false;
  // the signature is informative only: nothing is settled from the body, confirm() asks Fawaterk's API
  if (!signed) console.warn('fawaterk webhook without a valid signature; confirming via API', ref);

  const eventId = `${ref}:${body.status ?? body.invoice_status ?? ''}`;
  if (!(await recordEvent(sb, 'fawaterk', eventId, body))) return new Response('duplicate', { status: 200 });

  // only invoices we created, matched by our gateway_ref. Fawaterk reuses an open invoice when the same customer
  // retries the same amount (its pay_load then still names the first attempt), so take the newest pending match.
  const { data: rows } = await sb.from('payments').select('id,status').eq('gateway', 'fawaterk').eq('gateway_ref', ref)
    .order('created_at', { ascending: false }).limit(5);
  let p: any = (rows ?? []).find((x: any) => x.status === 'pending') ?? (rows ?? []).find((x: any) => x.status === 'failed') ?? (rows ?? [])[0];
  // No payment holds this v3 key (e.g. create-checkout could not store it): ask Fawaterk which payment the transaction
  // was opened for (pay_load.payment_id) and adopt the key, but only onto our own open Fawaterk payment that has no key yet.
  // confirm() then still checks paid + amount against Fawaterk's API, exactly as for any other payment.
  if (!p && v3key && String(body.status ?? '').toLowerCase() === 'paid') p = await adoptByPayload(sb, ref);
  if (!p) { await markProcessed(sb, 'fawaterk', eventId); return new Response('ignored'); }

  const r = await confirm(sb, p.id);
  if (!r.ok) { console.error('fawaterk confirm failed', r.reason); return new Response(r.reason, { status: 500 }); }
  await markProcessed(sb, 'fawaterk', eventId);
  return new Response('ok');
});
