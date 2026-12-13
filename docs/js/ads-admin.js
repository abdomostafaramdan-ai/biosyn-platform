/* Admin → «الحملات الإعلانية»: follow every conversion ad campaign end to end.
   Data: ad_campaigns / ad_spend / ad_agent_reports, ad_campaign_report() (visits -> sign-ups -> checkouts -> purchases,
   attributed through the browser id), and the ads-agent Edge Function (daily AI report, also on demand).
   The rules below mirror `rules()` in backend/supabase/functions/ads-agent/index.ts: keep them in step. */
(function () {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const D = window.Dash;
  const num = (v) => Number(v || 0);
  const n = (v) => num(v).toLocaleString('en-US');
  const egp = (v) => (v == null ? '—' : Math.round(num(v)).toLocaleString('en-US') + ' ج');
  const pct = (v) => (v == null ? '—' : num(v).toLocaleString('en-US', { maximumFractionDigits: 2 }) + '%');
  const STATUS = { active: ['شغالة', 'ok'], paused: ['متوقفة', 'warn'], draft: ['مسودة', 'mute'], ended: ['انتهت', 'mute'] };
  const DEV = { mobile: 'موبايل', desktop: 'كمبيوتر', tablet: 'تابلت', unknown: 'غير معروف' };
  let CN = null; try { CN = new Intl.DisplayNames(['ar'], { type: 'region' }); } catch {}
  const country = (k) => (k === '??' ? 'غير معروف' : (CN && CN.of(k)) || k);
  const cairoDay = (d = new Date()) => new Date(d.getTime() + 2 * 3600e3).toISOString().slice(0, 10);
  const toLocalInput = (iso) => (iso ? new Date(new Date(iso).getTime() + 2 * 3600e3).toISOString().slice(0, 16) : '');
  const fromLocalInput = (v) => (v ? new Date(v + ':00+02:00').toISOString() : null);

  // ---------- decision rules (same as the agent) ----------
  function rules(R) {
    const k = R.kpi || {}, c = R.campaign || {}, out = [];
    const be = num(c.break_even_cpa), tgt = num(c.target_cpa), spend = num(k.spend), buys = num(k.purchases), vis = num(k.visitors);
    const hoursLive = (Date.now() - Date.parse(c.starts_at)) / 3600e3;
    if (num(k.spend_days) < num(k.days)) out.push({ level: 'info', title: 'الصرف مش متسجّل لكل الأيام', why: `مسجّل ${n(k.spend_days)} يوم من ${n(k.days)}، فتكلفة البيعة والعائد مش دقيقين.`, action: 'اربط Meta Ads تحت، أو اكتب صرف كل يوم في «الصرف اليومي».' });
    if (num(k.outside_target) > vis && num(k.outside_target) >= 10) out.push({ level: 'info', title: 'زيارات من خارج الدول المستهدفة', why: `${n(k.outside_target)} زيارة من خارج الاستهداف مقابل ${n(vis)} من جوه. غالبًا سيرفرات مراجعة Meta وروابط المعاينة.`, action: 'مش محسوبة في الأرقام. لو فضلت كتير بعد أول يومين، راجع الـ Placements وشيل Audience Network.' });
    if (hoursLive < 48 || vis < 30) out.push({ level: 'info', title: 'بدري على الحكم', why: `الحملة شغالة من ${Math.max(0, Math.round(hoursLive))} ساعة و${n(vis)} زائر حقيقي.`, action: 'متغيّرش حاجة في أول 48 ساعة إلا لو فيه مشكلة تقنية (رابط بايظ أو صفحة مش بتفتح).' });
    if (spend >= 1000 && buys === 0) out.push({ level: 'stop', title: 'صرف 1,000 جنيه من غير ولا بيعة', why: `اتصرف ${egp(spend)} و${n(k.checkouts)} محاولة دفع و0 بيع.`, action: 'وقّف الإعلان الأضعف فورًا، وراجع الصفحة والعرض قبل ما تصرف أكتر.' });
    if (buys > 0 && be && spend / buys > be) out.push({ level: 'stop', title: 'تكلفة البيعة فوق نقطة التعادل', why: `${egp(spend / buys)} للبيعة والتعادل ${egp(be)}.`, action: 'قلّل الميزانية 30% أو وقّف أضعف إعلان، وجرّب زاوية إعلان جديدة.' });
    if (buys > 0 && tgt && spend / buys <= tgt && hoursLive >= 48) out.push({ level: 'good', title: 'تكلفة البيعة تحت الهدف', why: `${egp(spend / buys)} للبيعة والهدف ${egp(tgt)}.`, action: 'زوّد الميزانية 20% كل يومين طول ما التكلفة تحت الهدف.' });
    if (vis >= 30 && num(k.bounce_rate) >= 70) out.push({ level: 'warn', title: 'نسبة خروج عالية من أول صفحة', why: `${pct(k.bounce_rate)} بيخرجوا من غير ما يفتحوا صفحة تانية.`, action: 'خلّي أول شاشة في صفحة العرض تقول نفس وعد الإعلان (السعر والمدة) وزرار الدفع واضح، واتأكد إنها بتفتح بسرعة على الموبايل.' });
    if (vis >= 100 && num(k.visit_to_checkout) < 1) out.push({ level: 'warn', title: 'الزوار مش بيبدأوا الدفع', why: `${pct(k.visit_to_checkout)} بس بدأوا الدفع من ${n(vis)} زائر.`, action: 'حط إثبات اجتماعي قريب من زرار الدفع (عدد الطلاب، آراء حقيقية) واختصر خطوات التسجيل قبل الدفع.' });
    if (num(k.checkouts) >= 3 && num(k.checkout_to_purchase) < 50) out.push({ level: 'warn', title: 'ناس بتبدأ الدفع ومبتكمّلش', why: `${n(k.abandoned)} محاولة دفع ما اكتملتش من ${n(k.checkouts)}.`, action: 'كلّمهم واتساب في نفس اليوم واعرض طرق دفع تانية (فودافون كاش / إنستاباي).' });
    const ends = (R.offer && R.offer.sale_ends) || c.ends_at;
    if (ends) { const d = Math.ceil((Date.parse(ends) - Date.now()) / 864e5); if (d >= 0 && d <= 7) out.push({ level: 'info', title: `فاضل ${d} يوم على نهاية العرض`, why: 'آخر أسبوع غالبًا أعلى أسبوع بيع.', action: 'شغّل إعلان العد التنازلي، وابعت تذكير للي زاروا ومشتروش.' }); }
    const ads = (R.by_ad || []).filter((a) => a.ad !== '(بدون اسم إعلان)');
    if (!ads.length && vis >= 5) out.push({ level: 'info', title: 'أسماء الإعلانات مش ظاهرة', why: 'الزيارات بتوصل من غير utm_content، فمش هتعرف أنهي إعلان جاب إيه.', action: 'في كل إعلان على Meta: Tracking ← URL parameters، حط الرابط اللي في «رابط التتبع» تحت (فيه utm_content={{ad.name}}).' });
    if (ads.length >= 2 && vis >= 60) {
      const best = [...ads].sort((a, b) => num(b.purchases) - num(a.purchases) || num(a.bounce) - num(b.bounce))[0];
      const worst = [...ads].filter((a) => num(a.visitors) >= 15).sort((a, b) => num(b.bounce) - num(a.bounce))[0];
      if (best) out.push({ level: 'good', title: `أحسن إعلان لحد دلوقتي: ${best.ad}`, why: `${n(best.visitors)} زائر، خروج ${pct(best.bounce)}، ${n(best.purchases)} بيعة.`, action: 'اعمل منه نسختين بزاوية مختلفة، وحوّل له ميزانية لو بقى ليه بيعتين على الأقل.' });
      if (worst && worst.ad !== best.ad && num(worst.bounce) >= 85) out.push({ level: 'warn', title: `إعلان بيجيب زوار مش مهتمين: ${worst.ad}`, why: `خروج ${pct(worst.bounce)} من ${n(worst.visitors)} زائر.`, action: 'الوعد في الإعلان مش زي اللي في الصفحة. وقّفه أو غيّر الصفحة اللي بيودّي عليها.' });
    }
    return out;
  }
  const ORDER = { stop: 0, warn: 1, good: 2, info: 3 }, LV = { stop: ['وقّف', 'danger'], warn: ['انتبه', 'warn'], good: ['كويس', 'ok'], info: ['ملاحظة', 'info'] };

  // ---------- small renderers ----------
  const mdHtml = (md) => esc(md || '').split('\n').map((l) => {
    const t = l.trim(); if (!t) return '';
    const h = t.match(/^#{1,3}\s*(.+)$/); if (h) return `<h4 class="ad-h">${h[1]}</h4>`;
    const b = t.replace(/\*\*(.+?)\*\*/g, '<b>$1</b>').replace(/`(.+?)`/g, '<code>$1</code>');
    if (/^[-*•]\s+/.test(t)) return `<p class="ad-li">• ${b.replace(/^[-*•]\s+/, '')}</p>`;
    return `<p>${b}</p>`;
  }).join('');
  function funnel(k) {
    const steps = [['زوار حقيقيين', k.visitors], ['شافوا صفحة العرض', k.offer_viewers], ['سجّلوا حساب', k.signups], ['بدأوا الدفع', k.checkouts], ['اشتروا', k.purchases]];
    const top = Math.max(num(k.visitors), 1);
    return `<div class="ad-funnel">${steps.map(([l, v], i) => {
      const prev = i ? num(steps[i - 1][1]) : null, rate = i && prev ? Math.round((num(v) / prev) * 1000) / 10 : null;
      return `<div class="ad-step"><span class="ad-sl">${l}</span><div class="ad-bar"><i style="width:${Math.max(1.5, (num(v) / top) * 100)}%"></i></div><b>${n(v)}</b><small>${i ? (prev ? rate + '% من اللي قبلها' : '—') : ''}</small></div>`;
    }).join('')}</div>`;
  }
  function daily(series) {
    if (!series || !series.length) return '<p class="bx-hint">مفيش أيام لسه.</p>';
    const W = 760, H = 220, P = 30, maxV = Math.max(...series.map((s) => num(s.visitors)), 1), maxS = Math.max(...series.map((s) => num(s.spend)), 1), bw = (W - P * 2) / series.length;
    const y = (v, m) => H - P - (v / m) * (H - P * 2), step = Math.ceil(series.length / 12);
    const bars = series.map((s, i) => `<g><rect x="${P + i * bw + (bw - Math.max(3, Math.min(56, bw * 0.6))) / 2}" y="${y(num(s.visitors), maxV)}" width="${Math.max(3, Math.min(56, bw * 0.6))}" height="${H - P - y(num(s.visitors), maxV)}" rx="3" class="tx-bar"><title>${s.d}: ${n(s.visitors)} زائر · ${n(s.signups)} تسجيل · ${n(s.checkouts)} دفع بدأ · ${n(s.purchases)} بيعة · صرف ${egp(s.spend)}</title></rect>${num(s.purchases) ? `<circle cx="${P + i * bw + bw / 2}" cy="${y(num(s.visitors), maxV) - 10}" r="5" class="ad-dot"><title>${n(s.purchases)} بيعة</title></circle>` : ''}${i % step === 0 ? `<text x="${P + i * bw + bw / 2}" y="${H - 8}" text-anchor="middle" class="tx-ax">${s.d.slice(8)}/${s.d.slice(5, 7)}</text>` : ''}</g>`).join('');
    const line = series.some((s) => num(s.spend)) ? `<path class="tx-line" d="${series.map((s, i) => `${i ? 'L' : 'M'}${(P + i * bw + bw / 2).toFixed(1)},${y(num(s.spend), maxS).toFixed(1)}`).join(' ')}"/>` : '';
    return `<svg class="tx-chart" viewBox="0 0 ${W} ${H}" role="img" aria-label="الزوار والصرف يوميًا"><line x1="${P}" x2="${W - P}" y1="${H - P}" y2="${H - P}" class="tx-grid"/><text x="${P}" y="${y(maxV, maxV) - 6}" class="tx-ax">${n(maxV)} زائر</text>${bars}${line}</svg>
      <div class="tx-legend"><span><i class="tx-k1"></i>زوار</span><span><i class="tx-k2"></i>صرف (أعلى يوم ${egp(maxS)})</span><span><i class="ad-k3"></i>يوم فيه بيع</span></div>`;
  }
  const list = (rows, label, total, mark) => rows && rows.length
    ? `<ul class="tx-list">${rows.map((r) => `<li${mark && mark(r) ? ' class="ad-out"' : ''}><span class="tx-name" dir="auto">${label(r)}</span><span class="tx-num">${n(r.n)}<small>${total ? Math.round((num(r.n) / total) * 100) : 0}%</small></span><i style="width:${Math.max(2, total ? (num(r.n) / total) * 100 : 0)}%"></i></li>`).join('')}</ul>`
    : '<p class="bx-hint">مفيش بيانات لسه.</p>';

  // ---------- campaign form ----------
  async function editCampaign(c, done) {
    let plans = []; try { plans = await sb.get('plans', { select: 'code,name', order: 'name' }); } catch {}
    const v = (k, d = '') => esc(c && c[k] != null ? c[k] : d);
    ui.modal(`<h3>${c ? 'تعديل الحملة' : 'حملة جديدة'}</h3>
      <form class="bx-form ad-form" novalidate>
        <div class="bx-field"><label for="cf-name">اسم الحملة</label><input id="cf-name" class="bx-input" required value="${v('name')}" placeholder="عرض رأس السنة | Meta"></div>
        <div class="row2"><div class="bx-field"><label for="cf-plat">المنصة</label><select id="cf-plat" class="bx-select">${['meta', 'google', 'tiktok', 'other'].map((p) => `<option value="${p}" ${c && c.platform === p ? 'selected' : ''}>${p === 'meta' ? 'Meta (فيسبوك وإنستجرام)' : p === 'google' ? 'Google' : p === 'tiktok' ? 'TikTok' : 'أخرى'}</option>`).join('')}</select></div>
        <div class="bx-field"><label for="cf-obj">الهدف</label><select id="cf-obj" class="bx-select">${[['sales', 'مبيعات'], ['leads', 'عملاء محتملين'], ['messages', 'رسائل']].map(([k, l]) => `<option value="${k}" ${c && c.objective === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div></div>
        <div class="row2"><div class="bx-field"><label for="cf-src">utm_source</label><input id="cf-src" class="bx-input" dir="ltr" value="${v('utm_source', 'meta')}"></div>
        <div class="bx-field"><label for="cf-cmp">utm_campaign</label><input id="cf-cmp" class="bx-input" dir="ltr" value="${v('utm_campaign')}" placeholder="newyear-2y"><small class="bx-hint">لازم يطابق اللي في رابط الإعلان</small></div></div>
        <label class="bx-check"><input type="checkbox" id="cf-fb" ${c && c.source_fallback ? 'checked' : ''}> احسب كمان زيارات نفس المصدر اللي من غير utm_campaign في فترة الحملة</label>
        <div class="row2"><div class="bx-field"><label for="cf-st">تبدأ</label><input id="cf-st" class="bx-input" type="datetime-local" value="${toLocalInput(c ? c.starts_at : new Date().toISOString())}"></div>
        <div class="bx-field"><label for="cf-en">تنتهي (اختياري)</label><input id="cf-en" class="bx-input" type="datetime-local" value="${toLocalInput(c && c.ends_at)}"></div></div>
        <div class="row2"><div class="bx-field"><label for="cf-plan">العرض اللي بتبيعه (اختياري)</label><select id="cf-plan" class="bx-select"><option value="">أي شراء</option>${plans.map((p) => `<option value="${esc(p.code)}" ${c && c.plan_code === p.code ? 'selected' : ''}>${esc(p.name)}</option>`).join('')}</select></div>
        <div class="bx-field"><label for="cf-cc">الدول المستهدفة</label><input id="cf-cc" class="bx-input" dir="ltr" value="${esc(c && c.target_countries ? c.target_countries.join(',') : 'EG')}" placeholder="EG,SA"><small class="bx-hint">الباقي يتعدّ لوحده ومبيدخلش في الأرقام</small></div></div>
        <div class="row3"><div class="bx-field"><label for="cf-bud">الميزانية اليومية (ج)</label><input id="cf-bud" class="bx-input" type="number" min="0" value="${v('daily_budget')}"></div>
        <div class="bx-field"><label for="cf-tgt">هدف تكلفة البيعة (ج)</label><input id="cf-tgt" class="bx-input" type="number" min="0" value="${v('target_cpa')}"></div>
        <div class="bx-field"><label for="cf-be">نقطة التعادل (ج)</label><input id="cf-be" class="bx-input" type="number" min="0" value="${v('break_even_cpa')}"></div></div>
        <div class="row3"><div class="bx-field"><label for="cf-att">نافذة الإسناد (أيام)</label><input id="cf-att" class="bx-input" type="number" min="1" max="60" value="${v('attribution_days', 7)}"></div>
        <div class="bx-field"><label for="cf-mid">رقم الحملة على Meta</label><input id="cf-mid" class="bx-input" dir="ltr" value="${v('meta_campaign_id')}" placeholder="1202…"></div>
        <div class="bx-field"><label for="cf-sts">الحالة</label><select id="cf-sts" class="bx-select">${Object.entries(STATUS).map(([k, [l]]) => `<option value="${k}" ${(c ? c.status : 'active') === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div></div>
        <div class="bx-field"><label for="cf-notes">ملاحظات للوكيل (الإعلانات، الاستهداف، أي تغيير عملته)</label><textarea id="cf-notes" class="bx-textarea" rows="3">${v('notes')}</textarea></div>
        <div class="bx-btnrow" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><button type="submit" class="bs-btn bs-btn-primary">حفظ</button>${c ? '<button type="button" class="bs-btn bs-btn-ghost" data-del>حذف الحملة</button>' : ''}</div>
        <div class="bx-formmsg" aria-live="polite"></div></form>`, (m, close) => {
      const f = $('form', m), say = (t) => { const x = $('.bx-formmsg', m); x.className = 'bx-formmsg err'; x.textContent = t; };
      f.onsubmit = async (e) => {
        e.preventDefault();
        const nv = (id) => { const x = $('#' + id, m).value.trim(); return x === '' ? null : Number(x); };
        const row = {
          name: $('#cf-name', m).value.trim(), platform: $('#cf-plat', m).value, objective: $('#cf-obj', m).value,
          utm_source: ($('#cf-src', m).value.trim() || 'meta').toLowerCase(), utm_campaign: $('#cf-cmp', m).value.trim() || null, source_fallback: $('#cf-fb', m).checked,
          starts_at: fromLocalInput($('#cf-st', m).value) || new Date().toISOString(), ends_at: fromLocalInput($('#cf-en', m).value), plan_code: $('#cf-plan', m).value || null,
          target_countries: $('#cf-cc', m).value.split(/[\s,]+/).map((x) => x.trim().toUpperCase()).filter((x) => /^[A-Z]{2}$/.test(x)),
          daily_budget: nv('cf-bud'), target_cpa: nv('cf-tgt'), break_even_cpa: nv('cf-be'), attribution_days: nv('cf-att') || 7,
          meta_campaign_id: $('#cf-mid', m).value.trim() || null, status: $('#cf-sts', m).value, notes: $('#cf-notes', m).value.trim() || null,
        };
        if (!row.name) return say('اكتب اسم الحملة.');
        if (!row.utm_campaign && !row.source_fallback) return say('اكتب utm_campaign أو فعّل حساب زيارات المصدر، وإلا مفيش حاجة هتتربط بالحملة.');
        if (!row.target_countries.length) row.target_countries = null;
        try { const r = c ? await sb.update('ad_campaigns', { id: 'eq.' + c.id }, row) : await sb.insert('ad_campaigns', row); close(); ui.toast('اتحفظت ✓'); done(r && r[0] && r[0].id); }
        catch (x) { say(arErr(x)); }
      };
      const del = $('[data-del]', m);
      if (del) del.onclick = async () => {
        if (del.dataset.sure !== '1') { del.dataset.sure = '1'; del.textContent = 'اضغط تاني للتأكيد (هتتمسح التقارير والصرف كمان)'; return; }
        try { await sb.remove('ad_campaigns', { id: 'eq.' + c.id }); close(); ui.toast('اتمسحت.'); done(null); } catch (x) { say(arErr(x)); }
      };
    });
  }

  // ---------- page ----------
  window.adsDashboard = async function (main) {
    let sel = null; try { sel = localStorage.getItem('biosyn.ads.sel'); } catch {}
    let integ = {}; try { integ = (await sb.rpc('ads_integrations')) || {}; } catch {}

    async function draw() {
      let all = [];
      try { all = await sb.rpc('ad_campaigns_overview'); } catch (e) { main.innerHTML = `<div class="bx-formmsg err">${esc(arErr(e))}</div>`; return; }
      if (!all.length) {
        main.innerHTML = `<div class="bx-empty-big"><b>مفيش حملات متسجّلة لسه</b>سجّل الحملة اللي شغالة على Meta أو Google، والصفحة هتربط زياراتها ومبيعاتها بيها وتطلعلك اقتراحات، والوكيل هيبعتلك تقرير كل يوم.<div style="margin-top:14px"><button class="bs-btn bs-btn-primary" data-new>إضافة حملة</button></div></div>`;
        $('[data-new]', main).onclick = () => editCampaign(null, (id) => { sel = id; draw(); });
        return;
      }
      if (!all.some((x) => x.c.id === sel)) sel = all[0].c.id;
      try { localStorage.setItem('biosyn.ads.sel', sel); } catch {}
      const tabs = `<div class="ad-tabs" role="tablist">${all.map((x) => { const [sl, sc] = STATUS[x.c.status] || ['', 'mute']; return `<button type="button" role="tab" class="ad-tab" aria-selected="${x.c.id === sel}" data-sel="${x.c.id}"><b>${esc(x.c.name)}</b><small><span class="bx-st bx-st-${sc}">${sl}</span> ${n(x.kpi && x.kpi.visitors)} زائر · ${n(x.kpi && x.kpi.purchases)} بيعة</small></button>`; }).join('')}<button type="button" class="bs-btn bs-btn-secondary bs-btn-sm" data-new>+ حملة جديدة</button></div>`;
      main.innerHTML = tabs + '<div id="ad-body"><div class="bx-loading">جارٍ التحليل…</div></div>';
      $$('[data-sel]', main).forEach((b) => (b.onclick = () => { sel = b.dataset.sel; draw(); }));
      $('[data-new]', main).onclick = () => editCampaign(null, (id) => { sel = id || sel; draw(); });
      await body($('#ad-body', main));
    }

    async function body(box) {
      let R, reports = [], spend = [];
      try {
        [R, reports, spend] = await Promise.all([
          sb.rpc('ad_campaign_report', { p_id: sel }),
          sb.get('ad_agent_reports', { select: 'id,created_at,trigger,report,model,error', campaign_id: 'eq.' + sel, order: 'created_at.desc', limit: 15 }),
          sb.get('ad_spend', { select: '*', campaign_id: 'eq.' + sel, order: 'day.desc', limit: 60 }),
        ]);
      } catch (e) { box.innerHTML = `<div class="bx-formmsg err">${esc(arErr(e))}</div>`; return; }
      const c = R.campaign, k = R.kpi, flags = rules(R).sort((a, b) => ORDER[a.level] - ORDER[b.level]);
      const top = flags[0], [sl, sc] = STATUS[c.status] || ['', 'mute'];
      const endsAt = (R.offer && R.offer.sale_ends) || c.ends_at, left = endsAt ? Math.ceil((Date.parse(endsAt) - Date.now()) / 864e5) : null;
      const cpaHint = k.cpa == null ? 'محتاج صرف ومبيعات' : c.target_cpa ? (num(k.cpa) <= num(c.target_cpa) ? '✓ تحت الهدف ' : '✗ فوق الهدف ') + egp(c.target_cpa) : '';
      const rep = reports[0];
      const link = `utm_source=${encodeURIComponent(c.utm_source || 'meta')}&utm_medium=paid&utm_campaign=${encodeURIComponent(c.utm_campaign || 'campaign')}&utm_content={{ad.name}}`;
      box.innerHTML = `
        <div class="ad-head">
          <div><h2 class="ad-title">${esc(c.name)}</h2><p class="bx-muted ad-meta"><span class="bx-st bx-st-${sc}">${sl}</span> بدأت ${D.dateTime(c.starts_at)}${endsAt ? ` · تنتهي ${D.date(endsAt)}${left != null && left >= 0 ? ` (فاضل ${left} يوم)` : ''}` : ''}${c.daily_budget ? ` · ميزانية ${egp(c.daily_budget)}/يوم` : ''}${R.offer ? ` · العرض: ${esc(R.offer.name)} ${egp(R.offer.price)}` : ''}</p></div>
          <div class="ad-actions"><button class="bs-btn bs-btn-primary" data-run>حلّل الآن بالذكاء الاصطناعي</button><button class="bs-btn bs-btn-secondary" data-edit>إعدادات الحملة</button></div>
        </div>
        ${top ? `<div class="ad-verdict ad-v-${top.level}"><span class="bx-st bx-st-${LV[top.level][1]}">${LV[top.level][0]}</span><div><b>${esc(top.title)}</b><span>${esc(top.why)} ${esc(top.action)}</span></div></div>` : ''}
        <div class="bx-stats ad-kpis">
          ${D.stat('الصرف', egp(k.spend), num(k.spend_days) < num(k.days) ? `مسجّل ${n(k.spend_days)} من ${n(k.days)} يوم` : `متوسط ${egp(k.avg_daily_spend)}/يوم`)}
          ${D.stat('زوار حقيقيين', n(k.visitors), `${num(k.outside_target) ? n(k.outside_target) + ' من خارج الاستهداف مستبعدين · ' : ''}خروج ${pct(k.bounce_rate)}`)}
          ${D.stat('تسجيلات', n(k.signups), `${pct(k.visit_to_signup)} من الزوار${k.cost_per_signup ? ' · ' + egp(k.cost_per_signup) + ' للتسجيل' : ''}`)}
          ${D.stat('بدأوا الدفع', n(k.checkouts), `${pct(k.visit_to_checkout)} من الزوار · ${n(k.abandoned)} ما كمّلوش`)}
          ${D.stat('مبيعات', n(k.purchases), `${R.offer ? n(k.offer_purchases) + ' من العرض · ' : ''}${pct(k.visit_to_purchase)} من الزوار`)}
          ${D.stat('الإيراد', egp(k.revenue), k.roas != null ? `العائد ${num(k.roas).toFixed(2)}x على الصرف` : 'العائد محتاج صرف')}
          ${D.stat('تكلفة البيعة', egp(k.cpa), cpaHint)}
          ${D.stat('تكلفة الزائر', egp(k.cost_per_visitor), k.ctr != null ? `CTR ${pct(k.ctr)} · ${n(k.clicks)} نقرة` : 'النقرات بتيجي من ربط Meta')}
        </div>
        <div class="tx-grid2">
          ${D.panel('مسار التحويل', funnel(k), '<small class="bx-muted">من أول زيارة لحد الدفع</small>')}
          ${D.panel('اقتراحات', flags.length ? `<ul class="ad-flags">${flags.map((f) => `<li class="ad-f-${f.level}"><span class="bx-st bx-st-${LV[f.level][1]}">${LV[f.level][0]}</span><div><b>${esc(f.title)}</b><small>${esc(f.why)}</small><p>${esc(f.action)}</p></div></li>`).join('')}</ul>` : '<p class="bx-hint">مفيش ملاحظات دلوقتي.</p>', '<small class="bx-muted">بتتحدث مع كل فتحة للصفحة</small>')}
        </div>
        ${D.panel('يوم بيوم', daily(R.daily))}
        ${D.panel('حسب الإعلان', D.table(['الإعلان', 'زوار', 'خروج', 'تسجيل', 'بدأوا الدفع', 'بيع', 'إيراد'], (R.by_ad || []).map((a) => [`<span dir="auto">${esc(a.ad)}</span>`, n(a.visitors), pct(a.bounce), n(a.signups), n(a.checkouts), `<b>${n(a.purchases)}</b>`, egp(a.revenue)]), 'مفيش زيارات للحملة لسه'), '<small class="bx-muted">الإعلان = أول إعلان جاب الزائر (utm_content)</small>')}
        <div class="tx-grid2">
          ${D.panel('الأجهزة', list(R.by_device, (r) => esc(DEV[r.k] || r.k), num(k.visitors)))}
          ${D.panel('الدول', list(R.by_country, (r) => esc(country(r.k)) + (r.in ? '' : ' <small class="bx-muted">(مستبعد)</small>'), (R.by_country || []).reduce((s, r) => s + num(r.n), 0), (r) => !r.in))}
          ${D.panel('الصفحات اللي اتفتحت', list(R.top_pages, (r) => esc(r.k), (R.top_pages || []).reduce((s, r) => s + num(r.n), 0)))}
          ${D.panel('مقارنة بالموقع كله في نفس الفترة', `<ul class="tx-list ad-cmp"><li><span>زوار الموقع</span><span class="tx-num">${n(R.site.visitors)}<small>الحملة ${R.site.visitors ? Math.round((num(k.visitors) / num(R.site.visitors)) * 100) : 0}%</small></span></li><li><span>مبيعات الموقع</span><span class="tx-num">${n(R.site.purchases)}<small>الحملة ${n(k.purchases)}</small></span></li><li><span>إيراد الموقع</span><span class="tx-num">${egp(R.site.revenue)}<small>الحملة ${egp(k.revenue)}</small></span></li></ul>`)}
        </div>
        <div class="tx-grid2">
          ${D.panel('وكيل الإعلانات (AI)', `<div class="ad-agent">
              <p class="bx-hint">بيراجع الحملة كل يوم الساعة 9:15 الصبح بتوقيت القاهرة، ويكتب تقرير بالأرقام والقرارات${integ.notify ? ' ويبعته على إيميل الإشعارات' : ''}. ${integ.gemini ? '' : '<b>مفتاح Gemini مش متضاف، فالتقرير هيطلع من القواعد بس.</b>'}</p>
              ${reports.length > 1 ? `<label class="bx-hint" for="ad-rsel">تقرير:</label> <select id="ad-rsel" class="bx-select ad-rsel">${reports.map((r, i) => `<option value="${i}">${D.dateTime(r.created_at)}${r.trigger === 'manual' ? ' (يدوي)' : ''}</option>`).join('')}</select>` : ''}
              <div class="ad-report" id="ad-report">${rep ? mdHtml(rep.report) + `<p class="bx-hint ad-rmeta">${D.dateTime(rep.created_at)} · ${esc(rep.model || 'قواعد فقط')}${rep.error ? ' · ' + esc(rep.error) : ''}</p>` : '<p class="bx-hint">مفيش تقارير لسه. اضغط «حلّل الآن».</p>'}</div></div>`)}
          <div>
            ${D.panel('الصرف اليومي', `<form class="ad-spendf" novalidate><input class="bx-input" type="date" id="sp-d" value="${cairoDay()}" aria-label="اليوم"><input class="bx-input" type="number" min="0" step="0.01" id="sp-a" placeholder="الصرف (ج)" aria-label="الصرف"><input class="bx-input" type="number" min="0" id="sp-i" placeholder="ظهور" aria-label="مرات الظهور"><input class="bx-input" type="number" min="0" id="sp-c" placeholder="نقرات" aria-label="النقرات"><button class="bs-btn bs-btn-secondary" type="submit">حفظ</button></form>
              ${spend.length ? `<div class="bx-tablewrap"><table class="bx-table"><thead><tr><th>اليوم</th><th>الصرف</th><th>ظهور</th><th>نقرات</th><th>المصدر</th><th></th></tr></thead><tbody>${spend.map((s) => `<tr><td>${s.day}</td><td>${egp(s.spend)}</td><td>${s.impressions == null ? '—' : n(s.impressions)}</td><td>${s.clicks == null ? '—' : n(s.clicks)}</td><td>${s.source === 'meta_api' ? 'Meta تلقائي' : 'يدوي'}</td><td><button class="bs-btn bs-btn-ghost bs-btn-sm" data-sdel="${s.day}" aria-label="مسح">×</button></td></tr>`).join('')}</tbody></table></div>` : '<p class="bx-hint">مفيش صرف متسجّل. من Meta Ads Manager: عمود Amount spent لكل يوم.</p>'}`)}
            ${D.panel('ربط Meta Ads (اختياري)', integ.meta_ads
              ? `<p class="bx-hint">✓ متصل. الوكيل بيسحب الصرف والظهور والنقرات لكل يوم، وأداء كل إعلان (CTR والتكرار) من رقم الحملة ${c.meta_campaign_id ? `<code dir="ltr">${esc(c.meta_campaign_id)}</code>` : '<b>(اكتب رقم الحملة في الإعدادات)</b>'}.</p><button class="bs-btn bs-btn-ghost bs-btn-sm" data-unmeta>فصل الربط</button>`
              : `<p class="bx-hint">عشان الصرف يتسجّل لوحده: من business.facebook.com ← Business settings ← System users، اعمل System user وأعطيه صلاحية على حساب الإعلانات، ثم Generate token بصلاحية <code dir="ltr">ads_read</code> والصقه هنا.</p><form class="ad-metaf" novalidate><input class="bx-input" id="mt" type="password" dir="ltr" autocomplete="off" placeholder="EAAB…"><button class="bs-btn bs-btn-secondary" type="submit">ربط</button></form>`)}
            ${D.panel('رابط التتبع للإعلانات', `<p class="bx-hint">في كل إعلان على Meta: Tracking ← URL parameters، الصق ده. كده كل زيارة هتتربط بالحملة وباسم الإعلان.</p><div class="ad-copy"><code dir="ltr" id="ad-link">${esc(link)}</code><button class="bs-btn bs-btn-ghost bs-btn-sm" data-copy>نسخ</button></div>`)}
          </div>
        </div>`;

      $('[data-edit]', box).onclick = () => editCampaign(c, (id) => { if (id === null) sel = null; draw(); });
      const run = $('[data-run]', box);
      run.onclick = async () => {
        run.disabled = true; run.textContent = 'الوكيل بيحلّل… (حوالي 30 ثانية)';
        try { await sb.fn('ads-agent', { trigger: 'manual', campaign_id: c.id }); ui.toast('التقرير جاهز ✓'); await body(box); }
        catch (e) { run.disabled = false; run.textContent = 'حلّل الآن بالذكاء الاصطناعي'; ui.toast(arErr(e), 'err'); }
      };
      const rsel = $('#ad-rsel', box);
      if (rsel) rsel.onchange = () => { const r = reports[Number(rsel.value)]; $('#ad-report', box).innerHTML = mdHtml(r.report) + `<p class="bx-hint ad-rmeta">${D.dateTime(r.created_at)} · ${esc(r.model || 'قواعد فقط')}${r.error ? ' · ' + esc(r.error) : ''}</p>`; };
      $('.ad-spendf', box).onsubmit = async (e) => {
        e.preventDefault();
        const day = $('#sp-d', box).value, amt = $('#sp-a', box).value, imp = $('#sp-i', box).value, clk = $('#sp-c', box).value;
        if (!day || amt === '') return ui.toast('اكتب اليوم والصرف.', 'err');
        const row = { spend: Number(amt), impressions: imp === '' ? null : Number(imp), clicks: clk === '' ? null : Number(clk), source: 'manual', updated_at: new Date().toISOString() };
        try {
          const u = await sb.update('ad_spend', { campaign_id: 'eq.' + c.id, day: 'eq.' + day }, row);
          if (!u || !u.length) await sb.insert('ad_spend', { campaign_id: c.id, day, ...row });
          ui.toast('اتسجّل ✓'); await body(box);
        } catch (x) { ui.toast(arErr(x), 'err'); }
      };
      $$('[data-sdel]', box).forEach((b) => (b.onclick = async () => { try { await sb.remove('ad_spend', { campaign_id: 'eq.' + c.id, day: 'eq.' + b.dataset.sdel }); await body(box); } catch (x) { ui.toast(arErr(x), 'err'); } }));
      const mf = $('.ad-metaf', box);
      if (mf) mf.onsubmit = async (e) => { e.preventDefault(); const t = $('#mt', box).value.trim(); if (t.length < 20) return ui.toast('الصق التوكن كامل.', 'err'); try { await sb.rpc('set_integration_secret', { p_key: 'META_ADS_TOKEN', p_value: t }); integ.meta_ads = true; ui.toast('اتربط ✓ اضغط «حلّل الآن» عشان يسحب الصرف.'); await body(box); } catch (x) { ui.toast(arErr(x), 'err'); } };
      const um = $('[data-unmeta]', box);
      if (um) um.onclick = async () => { try { await sb.rpc('set_integration_secret', { p_key: 'META_ADS_TOKEN', p_value: '' }); integ.meta_ads = false; await body(box); } catch (x) { ui.toast(arErr(x), 'err'); } };
      $('[data-copy]', box).onclick = async () => { try { await navigator.clipboard.writeText($('#ad-link', box).textContent); ui.toast('اتنسخ ✓'); } catch { ui.toast('انسخه يدوي.', 'err'); } };
    }

    await draw();
  };
})();
