import type { admin as AdminFn } from './db.ts';
import { loadSecrets, sec } from './secrets.ts';

type Sb = ReturnType<typeof AdminFn>;

// Plain-text twin of the HTML body: mail filters score HTML-only messages worse.
export function htmlToText(html: string) {
  return html
    .replace(/<(style|title|head)[^>]*>[\s\S]*?<\/\1>/gi, '')
    .replace(/<div style="display:none[^>]*>[\s\S]*?<\/div>/i, '')
    .replace(/<a [^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi, (_m, href, label) => {
      const t = label.replace(/<[^>]+>/g, '').trim();
      if (!t) return '';
      return href.startsWith('mailto:') || href.includes(t) ? t : `${t}: ${href}`;
    })
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(p|h1|h2|tr|div|table)>/gi, '\n\n')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}

// Marketing emails carry an unsubscribe link with a token: expose it as a one-click header (RFC 8058, required by Gmail for bulk senders).
export function unsubHeaders(html: string, replyTo: string): Record<string, string> {
  const t = html.match(/unsubscribe\.html\?t=([0-9a-f-]{36})/i)?.[1], mail = `<mailto:${replyTo}?subject=unsubscribe>`;
  if (!t) return { 'List-Unsubscribe': mail };
  return { 'List-Unsubscribe': `<${Deno.env.get('SUPABASE_URL')}/functions/v1/email-unsub?t=${t}>, ${mail}`, 'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click' };
}

// Sends queued rows from email_outbox through Resend. Safe to call from anywhere (webhooks, cron).
// Without RESEND_API_KEY nothing is claimed, so rows simply wait in the queue.
export async function sendPending(sb: Sb, max = 20): Promise<{ sent: number; failed: number; skipped?: string }> {
  await loadSecrets(sb);
  const key = sec('RESEND_API_KEY'), from = sec('MAIL_FROM');
  if (!key || !from) return { sent: 0, failed: 0, skipped: 'RESEND_API_KEY / MAIL_FROM not set' };
  const replyTo = sec('MAIL_REPLY_TO') || 'contact@biosyneg.com';
  const { data: rows, error } = await sb.rpc('claim_emails', { p_n: max });
  if (error || !rows) return { sent: 0, failed: 0, skipped: error?.message };
  let sent = 0, failed = 0;
  // Resend allows 10 requests/second per account and several callers can drain the queue at once: keep each one at ~4/s,
  // and treat a 429 as "try again later" (it doesn't use up one of the row's 5 attempts).
  const pause = (ms: number) => new Promise((ok) => setTimeout(ok, ms));
  let first = true;
  for (const r of rows as Array<{ id: string; to_email: string; subject: string; body_html: string; attempts: number }>) {
    if (!first) await pause(250);
    first = false;
    try {
      const post = () => fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json', 'Idempotency-Key': r.id },
        body: JSON.stringify({
          from, to: [r.to_email], subject: r.subject, html: r.body_html, text: htmlToText(r.body_html),
          reply_to: replyTo,
          headers: { ...unsubHeaders(r.body_html, replyTo), 'X-Entity-Ref-ID': r.id },
        }),
      });
      let res = await post();
      if (res.status === 429) { await res.text(); await pause(1500); res = await post(); }
      if (res.status === 429) {
        await res.text();
        await sb.from('email_outbox').update({ status: 'pending', attempts: Math.max(0, r.attempts - 1), last_error: 'resend 429 (rate limit), will retry' }).eq('id', r.id);
        continue;
      }
      // 4xx other than 408 / 409 / 401 / 403 means this message itself is wrong (bad address...): trying four more times cannot help
      if (!res.ok && /^(400|404|413|422)$/.test(String(res.status))) r.attempts = 5;
      if (!res.ok) throw new Error(`resend ${res.status}: ${(await res.text()).slice(0, 300)}`);
      const pid = (await res.json().catch(() => null))?.id ?? null;   // Resend's id: links later delivery / bounce events to this row
      await sb.from('email_outbox').update({ status: 'sent', sent_at: new Date().toISOString(), last_error: null, provider_id: pid }).eq('id', r.id);
      sent++;
    } catch (e) {
      failed++;
      await sb.from('email_outbox').update({ status: r.attempts >= 5 ? 'failed' : 'pending', last_error: String(e).slice(0, 500) }).eq('id', r.id);
    }
  }
  return { sent, failed };
}
