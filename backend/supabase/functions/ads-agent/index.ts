// Ads agent: follows every active conversion campaign and writes a report (admin → «الحملات الإعلانية»).
//   POST {}                                   -> cron (no user): all active campaigns, at most one report per campaign per 20 h
//   POST { campaign_id?, trigger: 'manual' }  -> staff: run now, returns the reports
// For each campaign:
//   1. if META_ADS_TOKEN is set and the campaign has meta_campaign_id: pull daily spend / impressions / clicks into ad_spend,
//      and per-ad delivery (spend, CTR, CPM, frequency) for the report
//   2. ad_campaign_report_core(): funnel from our own data (visits -> sign-ups -> checkouts -> purchases)
//   3. decision rules (the same ones the page shows) -> flags
//   4. Gemini writes the report in Egyptian Arabic from those numbers only -> ad_agent_reports + email to notify_email
// Keys never leave the server. Self-contained (no _shared imports) so it deploys on its own.

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SRV = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ORIGINS = (Deno.env.get('ALLOWED_ORIGINS') ?? 'https://biosyneg.com,https://www.biosyneg.com').split(',').map((s) => s.trim()).filter(Boolean);
const MODELS = [Deno.env.get('ADS_AGENT_MODEL'), 'gemini-3.6-flash', 'gemini-3.5-flash-lite', 'gemini-3.1-flash-lite'].filter(Boolean) as string[];
const GRAPH = 'https://graph.facebook.com/v21.0';

const headers = (req: Request) => {
  const h: Record<string, string> = { 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Vary': 'Origin', 'Content-Type': 'application/json' };
  const o = req.headers.get('origin') || ''; if (ORIGINS.includes(o)) h['Access-Control-Allow-Origin'] = o;
  return h;
};
const srv = { apikey: SRV, Authorization: `Bearer ${SRV}`, 'Content-Type': 'application/json' };
const rest = async (path: string, init: RequestInit = {}) => {
  const r = await fetch(`${URL_}/rest/v1/${path}`, { ...init, headers: { ...srv, ...(init.headers || {}) } });
  const t = await r.text(); let d: any = null; try { d = t ? JSON.parse(t) : null; } catch { d = t; }
  if (!r.ok) throw new Error(`${path.split('?')[0]}: ${r.status} ${typeof d === 'string' ? d : JSON.stringify(d)}`.slice(0, 300));
  return d;
};
const rpc = (fn: string, args: unknown) => rest(`rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) });

const n = (v: any) => Number(v ?? 0);
const egp = (v: any) => Math.round(n(v)).toLocaleString('en-US') + ' ج';
const cairoDay = (d: Date) => new Date(d.getTime() + 2 * 3600e3).toISOString().slice(0, 10);

// ---------- decision rules (mirror of docs/js/ads-admin.js `rules`) ----------
type Flag = { level: 'stop' | 'warn' | 'good' | 'info'; title: string; why: string; action: string };
function rules(R: any, meta: any[] | null): Flag[] {
  const k = R.kpi || {}, c = R.campaign || {}, out: Flag[] = [];
  const be = n(c.break_even_cpa), tgt = n(c.target_cpa), spend = n(k.spend), buys = n(k.purchases), vis = n(k.visitors);
  const hoursLive = (Date.now() - Date.parse(c.starts_at)) / 3600e3;
  if (n(k.spend_days) < n(k.days)) out.push({ level: 'info', title: 'الصرف مش متسجّل لكل الأيام', why: `مسجّل ${n(k.spend_days)} يوم من ${n(k.days)}، فتكلفة البيعة والعائد مش دقيقين.`, action: 'اربط Meta Ads من التكاملات (META_ADS_TOKEN) أو اكتب صرف كل يوم في خانة الصرف.' });
  if (n(k.outside_target) > vis && n(k.outside_target) >= 10) out.push({ level: 'info', title: 'زيارات من خارج الدول المستهدفة', why: `${n(k.outside_target)} زيارة من خارج الاستهداف مقابل ${vis} من جوه. غالبًا سيرفرات مراجعة Meta وروابط المعاينة.`, action: 'متتحسبش. لو فضلت كتير بعد أول يومين، راجع الـ Placements وشيل Audience Network.' });
  if (hoursLive < 48 || vis < 30) out.push({ level: 'info', title: 'بدري على الحكم', why: `الحملة شغالة من ${Math.round(hoursLive)} ساعة و${vis} زائر حقيقي.`, action: 'متغيّرش حاجة في أول 48 ساعة إلا لو فيه مشكلة تقنية (رابط بايظ أو صفحة مش بتفتح).' });
  if (spend >= 1000 && buys === 0) out.push({ level: 'stop', title: 'صرف 1,000 جنيه من غير ولا بيعة', why: `اتصرف ${egp(spend)} و${n(k.checkouts)} محاولة دفع و0 بيع.`, action: 'وقّف الإعلان الأضعف فورًا، وراجع الصفحة والعرض قبل ما تصرف أكتر.' });
  if (buys > 0 && be && spend / buys > be) out.push({ level: 'stop', title: 'تكلفة البيعة فوق نقطة التعادل', why: `${egp(spend / buys)} للبيعة والتعادل ${egp(be)}.`, action: 'قلّل الميزانية 30% أو وقّف أضعف إعلان، وجرّب زاوية إعلان جديدة.' });
  if (buys > 0 && tgt && spend / buys <= tgt && hoursLive >= 48) out.push({ level: 'good', title: 'تكلفة البيعة تحت الهدف', why: `${egp(spend / buys)} للبيعة والهدف ${egp(tgt)}.`, action: 'زوّد الميزانية 20% كل يومين طول ما التكلفة تحت الهدف.' });
  if (vis >= 30 && n(k.bounce_rate) >= 70) out.push({ level: 'warn', title: 'نسبة خروج عالية من أول صفحة', why: `${n(k.bounce_rate)}% بيخرجوا من غير ما يفتحوا صفحة تانية.`, action: 'خلّي أول شاشة في صفحة العرض تقول نفس وعد الإعلان (السعر والمدة) وزرار الدفع واضح، واتأكد إنها بتفتح بسرعة على الموبايل.' });
  if (vis >= 100 && n(k.visit_to_checkout) < 1) out.push({ level: 'warn', title: 'الزوار مش بيبدأوا الدفع', why: `${n(k.visit_to_checkout)}% بس بدأوا الدفع من ${vis} زائر.`, action: 'جرّب إثبات اجتماعي قريب من زرار الدفع (عدد الطلاب، آراء حقيقية) واختصر خطوات التسجيل قبل الدفع.' });
  if (n(k.checkouts) >= 3 && n(k.checkout_to_purchase) < 50) out.push({ level: 'warn', title: 'ناس بتبدأ الدفع ومبتكمّلش', why: `${n(k.abandoned)} محاولة دفع ما اكتملتش من ${n(k.checkouts)}.`, action: 'كلّمهم واتساب في نفس اليوم واعرض طرق دفع تانية (فودافون كاش / إنستاباي).' });
  const ends = R.offer?.sale_ends || c.ends_at;
  if (ends) { const d = Math.ceil((Date.parse(ends) - Date.now()) / 864e5); if (d >= 0 && d <= 7) out.push({ level: 'info', title: `فاضل ${d} يوم على نهاية العرض`, why: 'آخر أسبوع غالبًا أعلى أسبوع بيع.', action: 'شغّل إعلان العد التنازلي، وابعت تذكير للي زاروا ومشتروش.' }); }
  for (const a of meta || []) {
    if (n(a.impressions) >= 3000 && n(a.ctr) < 0.8) out.push({ level: 'warn', title: `إعلان ضعيف الجذب: ${a.ad_name}`, why: `CTR ${n(a.ctr).toFixed(2)}% بعد ${n(a.impressions).toLocaleString('en-US')} ظهور.`, action: 'بدّل الصورة أو الهوك، أو وقّفه وخلّي الميزانية تروح للإعلان الأحسن.' });
    if (n(a.frequency) >= 3) out.push({ level: 'warn', title: `نفس الناس شافت الإعلان كتير: ${a.ad_name}`, why: `التكرار ${n(a.frequency).toFixed(1)}.`, action: 'نزّل كريتيف جديد بنفس العرض.' });
  }
  return out;
}

// ---------- Meta Ads (optional) ----------
async function metaPull(token: string, c: any, R: any) {
  const since = cairoDay(new Date(c.starts_at)), until = cairoDay(new Date());
  const tr = encodeURIComponent(JSON.stringify({ since, until }));
  const get = async (q: string) => { const r = await fetch(`${GRAPH}/${c.meta_campaign_id}/insights?${q}&time_range=${tr}&access_token=${encodeURIComponent(token)}`); const d = await r.json(); if (!r.ok) throw new Error('meta: ' + (d?.error?.message || r.status)); return d.data || []; };
  const days = await get('fields=spend,impressions,clicks,inline_link_clicks&time_increment=1&limit=100');
  for (const d of days) {
    await rest('ad_spend?on_conflict=campaign_id,day', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates' },
      body: JSON.stringify({ campaign_id: c.id, day: d.date_start, spend: n(d.spend), impressions: n(d.impressions), clicks: n(d.inline_link_clicks || d.clicks), source: 'meta_api', updated_at: new Date().toISOString() }) });
  }
  const ads = await get('level=ad&fields=ad_name,spend,impressions,inline_link_clicks,ctr,cpm,frequency,actions&limit=100');
  return ads.map((a: any) => ({ ad_name: a.ad_name, spend: n(a.spend), impressions: n(a.impressions), link_clicks: n(a.inline_link_clicks), ctr: n(a.ctr), cpm: n(a.cpm), frequency: n(a.frequency),
    meta_purchases: n((a.actions || []).find((x: any) => /purchase/.test(x.action_type))?.value) }));
}

// ---------- Gemini ----------
async function gemini(key: string, system: string, user: string) {
  for (const model of MODELS) {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
      method: 'POST', headers: { 'x-goog-api-key': key, 'content-type': 'application/json' },
      body: JSON.stringify({ systemInstruction: { parts: [{ text: system }] }, contents: [{ role: 'user', parts: [{ text: user }] }], generationConfig: { maxOutputTokens: 8000, temperature: 0.3 } }),
    });
    if (r.status === 404 || r.status === 429 || r.status >= 500) { console.error('gemini', model, r.status); continue; }
    if (!r.ok) { console.error('gemini', model, r.status, (await r.text()).slice(0, 300)); return null; }
    const d = await r.json();
    const text = (d.candidates?.[0]?.content?.parts ?? []).filter((p: any) => typeof p.text === 'string' && !p.thought).map((p: any) => p.text).join('').trim();
    if (text) return { text, model };
  }
  return null;
}
const SYSTEM = `أنت محلل إعلانات أداء (Performance Marketer) بتشتغل مع Abdo، مؤسس منصة Biosyn Eg التعليمية في مصر.
اكتب تقرير متابعة لحملة إعلانات تحويل بالعامية المصرية، مختصر وعملي، كأنك زميل خبير بيكلمه.
قواعد صارمة:
- استخدم الأرقام الموجودة في البيانات فقط. ممنوع تخترع أرقام أو متوسطات سوق. لو رقم ناقص قول إنه ناقص.
- الزيارات من خارج الدول المستهدفة متحسبهاش (غالبًا مراجعة Meta).
- في أول 48 ساعة أو أقل من 30 زائر: متقترحش قفل أو تكبير، ركّز على مشاكل التتبع أو الصفحة.
- القرارات تمشي على القواعد المرفقة (flags) ونقطة التعادل والهدف.
- اكتب Markdown بالعناوين دي بالظبط:
## الخلاصة
(سطرين: الحملة ماشية ازاي والقرار الأهم النهارده)
## الأرقام
(نقاط قصيرة: الصرف، الزوار الحقيقيين، التسجيلات، محاولات الدفع، المبيعات، تكلفة البيعة، العائد، مع المقارنة بالتقرير السابق لو موجود)
## اللي شغال واللي مش شغال
(حسب الإعلان والجهاز والصفحات)
## اعمل النهارده
(من 1 لـ 4 خطوات مرقمة، كل خطوة فعل واضح ومين/فين)
## ملاحظات التتبع
(أي نقص في البيانات وإزاي يتصلح، سطر أو اتنين)`;

function mdToEmailLines(md: string) {
  const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  return md.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
    const h = l.match(/^#{1,3}\s*(.+)$/); if (h) return `<b style="font-size:16px;color:#010232">${esc(h[1])}</b>`;
    return esc(l.replace(/^[-*]\s+/, '• ')).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>');
  });
}

Deno.serve(async (req) => {
  const H = headers(req);
  if (req.method === 'OPTIONS') return new Response('ok', { headers: H });
  const body = await req.json().catch(() => ({}));
  const auth = req.headers.get('Authorization') || '';
  const staff = auth && !auth.endsWith(ANON) ? await fetch(`${URL_}/rest/v1/rpc/is_staff`, { method: 'POST', headers: { apikey: ANON, Authorization: auth, 'Content-Type': 'application/json' }, body: '{}' }).then((r) => r.json()).catch(() => false) : false;
  const manual = staff === true && body.trigger === 'manual';

  try {
    const secrets = new Map<string, string>((await rest('integration_secrets?select=key,value')).map((r: any) => [r.key, r.value]));
    const sec = (k: string) => Deno.env.get(k) || secrets.get(k) || '';
    let q = 'ad_campaigns?select=*&status=eq.active';
    if (manual && body.campaign_id) q = `ad_campaigns?select=*&id=eq.${encodeURIComponent(String(body.campaign_id))}`;
    const camps: any[] = await rest(q);
    const out: any[] = [];
    for (const c of camps) {
      // cron: one report per campaign per 20 hours
      const last = (await rest(`ad_agent_reports?select=created_at,metrics&campaign_id=eq.${c.id}&error=is.null&order=created_at.desc&limit=1`))[0];
      if (!manual && last && Date.now() - Date.parse(last.created_at) < 20 * 3600e3) { out.push({ id: c.id, skipped: true }); continue; }
      let meta: any[] | null = null, metaErr = '';
      if (sec('META_ADS_TOKEN') && c.meta_campaign_id) { try { meta = await metaPull(sec('META_ADS_TOKEN'), c, null); } catch (e) { metaErr = String((e as Error).message); } }
      const R = await rpc('ad_campaign_report_core', { p_id: c.id });
      const flags = rules(R, meta);
      const metrics = { kpi: R.kpi, by_ad: R.by_ad, by_device: R.by_device, by_country: R.by_country, top_pages: R.top_pages, daily: R.daily, offer: R.offer, site: R.site, meta_ads: meta, meta_error: metaErr || undefined, flags };
      const prev = last?.metrics?.kpi ? { at: last.created_at, kpi: last.metrics.kpi } : null;
      const key = sec('GEMINI_API_KEY');
      let report = '', model = '', error: string | null = null;
      if (!key) error = 'GEMINI_API_KEY missing';
      else {
        const user = `الحملة: ${c.name}\nالمنصة: ${c.platform} · الهدف: ${c.objective} · الميزانية اليومية: ${c.daily_budget ?? 'غير محددة'} ج · هدف تكلفة البيعة: ${c.target_cpa ?? '—'} ج · نقطة التعادل: ${c.break_even_cpa ?? '—'} ج · الدول المستهدفة: ${(c.target_countries || []).join(',') || 'كل الدول'}\nبدأت: ${c.starts_at} · تنتهي: ${c.ends_at ?? '—'} · نافذة الإسناد: ${c.attribution_days} أيام\nملاحظات: ${c.notes ?? ''}\nالوقت الآن: ${new Date().toISOString()}\n\nالبيانات (JSON):\n${JSON.stringify(metrics)}\n\nالتقرير السابق:\n${prev ? JSON.stringify(prev) : 'لا يوجد'}`;
        const g = await gemini(key, SYSTEM, user);
        if (g) { report = g.text; model = g.model; } else error = 'AI unavailable';
      }
      if (!report) {   // the rules alone still make a useful report
        report = `## الخلاصة\nتقرير آلي من القواعد بس (${error}).\n## اعمل النهارده\n` + (flags.length ? flags.map((f, i) => `${i + 1}. **${f.title}**: ${f.action}`).join('\n') : '1. مفيش ملاحظات.');
      }
      const ins = await rest('ad_agent_reports', { method: 'POST', headers: { Prefer: 'return=representation' }, body: JSON.stringify({ campaign_id: c.id, trigger: manual ? 'manual' : 'cron', metrics, report, model: model || null, error }) });
      const notify = (await rest("app_settings?select=value&key=eq.notify_email"))[0]?.value;
      if (notify && !manual) {
        const html = await rpc('email_html', { p_heading: `تقرير حملة: ${c.name}`, p_lines: mdToEmailLines(report), p_link_label: 'افتح صفحة الحملة', p_link_path: 'admin.html#ads' });
        await rpc('enqueue_email', { p_key: 'ads_report:' + ins[0].id, p_to: notify, p_subject: `تقرير الإعلانات اليومي: ${c.name}`, p_html: html });
      }
      out.push({ id: c.id, report: staff ? ins[0] : undefined });
    }
    return new Response(JSON.stringify({ ok: true, results: staff ? out : out.map((o) => ({ id: o.id, skipped: !!o.skipped })) }), { headers: H });
  } catch (e) {
    console.error('ads-agent', e);
    return new Response(JSON.stringify({ error: staff ? String((e as Error).message || e) : 'failed' }), { status: 500, headers: H });
  }
});
