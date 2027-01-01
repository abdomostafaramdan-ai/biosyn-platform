/* Admin → «نتائج البريد والمتابعة»: email → site → registration → payment, follow-up flows and ready-made campaign angles.
   window.GrowthView.render(data) is a pure function (data in, HTML out), so it can be tested without a backend. */
(function () {
  'use strict';
  const N = (x) => Number(x) || 0, n = (x) => N(x).toLocaleString('en-US'), E = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const pc = (a, b) => (N(b) ? (Math.round((N(a) / N(b)) * 10000) / 100).toLocaleString('en-US') + '%' : '—');
  const money = (x) => Math.round(N(x)).toLocaleString('en-US') + ' ج.م';
  const FLOW = { noopen: 'لم يفتح الرسالة', noclick: 'فتح ولم يضغط', clicked: 'ضغط ولم يسجّل', registered: 'سجّل ولم يشترك', pricing: 'شاهد الأسعار ولم يشترك', subscribed: 'ترحيب بالمشترك الجديد' };
  const STAGE = { subscriber: 'مشترك حاليًا', past_customer: 'عميل سابق', checkout_started: 'بدأ الدفع ولم يكمل', pricing_viewer: 'شاهد الأسعار', registered_active: 'مسجّل نشط', registered_inactive: 'مسجّل غير نشط', lead_engaged: 'قائمة قديمة: متفاعل', lead_quiet: 'قائمة قديمة: لم يتفاعل بعد', lead_cold: 'قائمة قديمة: خامل (لا يُراسَل)', team: 'محاضر أو إدارة' };
  const FIELD = { science: 'العلوم', pharmacy: 'الصيدلة', medicine: 'الطب', agriculture: 'الزراعة', biotech: 'التكنولوجيا الحيوية', health_tech: 'العلوم الصحية', dentistry: 'طب الأسنان', nursing: 'التمريض', veterinary: 'الطب البيطري' };
  const PAGE = { '/': 'الرئيسية', '/new-year.html': 'عرض رأس السنة', '/pricing.html': 'الباقات والأسعار', '/courses.html': 'كل الدورات', '/login.html': 'التسجيل والدخول', '/account.html': 'حسابي', '/interactive.html': 'الدورات التفاعلية', '/watch.html': 'مشاهدة المحاضرات', '/institutions.html': 'المؤسسات' };
  const label = (l) => (String(l).startsWith('flow:') ? 'متابعة: ' + (FLOW[l.slice(5)] || l.slice(5)) : l);
  const link = (l) => (l === 'cta' ? 'الزر الرئيسي' : l === 'teach' ? 'رابط ثانوي' : l.startsWith('f-') ? 'مجال: ' + (FIELD[l.slice(2)] || l.slice(2)) : l.startsWith('c-') ? 'دورة: ' + l.slice(2) : l);

  const tile = (t, v, h) => `<div class="bx-stat"><span>${t}</span><b>${v}</b>${h ? `<small class="bx-muted">${h}</small>` : ''}</div>`;
  const bars = (rows, name) => { const top = Math.max(1, ...rows.map((r) => N(r.n)));
    return rows.length ? `<div class="gx-bars">${rows.map((r) => `<div title="${E(name(r))}: ${n(r.n)}"><span dir="auto">${E(name(r))}</span><i><em style="width:${Math.max(1, (N(r.n) / top) * 100)}%"></em></i><b>${n(r.n)}</b></div>`).join('')}</div>` : '<p class="bx-hint">لا توجد بيانات في هذه الفترة.</p>'; };

  function render(d) {
    const k = d.k, hasDel = !!d.delivery_since, hasJ = !!d.journey_since, base = N(k.sent);
    const off = '<span class="gx-off">لم يُفعَّل بعد</span>';
    const steps = [['أُرسلت', k.sent, true], ['وصلت إلى خادم المستلم', k.delivered, hasDel], ['ضغطوا رابطًا', k.clicked, true], ['وصلوا إلى الموقع', k.landed, hasJ], ['شاهدوا الأسعار أو العرض', k.pricing_views, hasJ], ['فتحوا صفحة التسجيل', k.signup_tries, hasJ], ['سجّلوا حسابًا', k.signups, true], ['بدأوا الدفع', k.checkouts, true], ['دفعوا', k.buyers, true]];
    // log scale: 57,000 sent and 10 paid cannot share a linear axis; every row prints its real number
    const w = (v) => (N(v) ? Math.max(3, (Math.log10(N(v) + 1) / Math.log10(base + 1)) * 100) : 0);
    const days = d.daily || [], top = Math.max(1, ...days.map((x) => N(x.opened)));
    return `<div class="gx">
      <div class="bx-stats">
        ${tile('مشترون من البريد', n(k.buyers), pc(k.buyers, k.people) + ' من الأشخاص المستهدفين')}
        ${tile('الإيراد المنسوب للبريد', money(k.revenue), 'آخر ضغطة خلال 7 أيام قبل الدفع')}
        ${tile('حسابات جديدة', n(k.signups), 'خلال 7 أيام من الضغط')}
        ${tile('ضغطوا رابطًا', n(k.clicked), pc(k.clicked, k.sent) + (N(k.clicked_auto) ? ' · استُبعد ' + n(k.clicked_auto) + ' ضغط آلي' : ' من المُرسَل'))}
        ${tile('أثر محتمل', money(k.revenue_maybe), n(k.buyers_maybe) + ' اشتروا خلال 7 أيام من الاستلام دون ضغط')}
        ${tile('رسائل أُرسلت', n(k.sent), 'إلى ' + n(k.people) + ' شخص')}
        ${tile('وصلت', hasDel ? pc(k.delivered, k.sent) : off, hasDel ? 'ارتدّت: ' + n(k.bounced) + ' · بلاغات: ' + n(k.complained) : 'يحتاج إلى ربط إشعارات Resend')}
        ${tile('فتحوا (تقريبي)', pc(k.opened, k.sent), n(k.opened) + ' رسالة · فتح غير آلي: ' + n(k.opened_sure))}
        ${tile('ألغوا الاشتراك', n(k.unsub), pc(k.unsub, k.people))}
      </div>
      <section class="bx-panel"><div class="bx-panel-head"><h3>من الرسالة إلى الدفع</h3></div>
        <div class="gx-fun">${steps.map(([t, v, on]) => `<div><span>${t}</span><i>${on ? `<em style="width:${w(v)}%"></em>` : ''}</i><b>${on ? n(v) : off}</b><small>${on && t !== 'أُرسلت' ? pc(v, k.sent) : ''}</small></div>`).join('')}</div>
        <p class="bx-hint">طول الشريط بمقياس لوغاريتمي حتى تظهر الأعداد الصغيرة، والرقم المكتوب هو العدد الحقيقي.</p></section>
      <section class="bx-panel"><div class="bx-panel-head"><h3>الفتح والضغط حسب يوم الإرسال</h3><span class="gx-key"><i class="o"></i>فتحوا <i class="c"></i>ضغطوا</span></div>
        <div class="gx-days">${days.map((x) => `<div tabindex="0" title="${E(x.d)}: أُرسلت ${n(x.sent)}، فتحوا ${n(x.opened)}، ضغطوا ${n(x.clicked)}"><u><i class="o" style="height:${(N(x.opened) / top) * 100}%"></i><i class="c" style="height:${(N(x.clicked) / top) * 100}%"></i></u><small dir="ltr">${E(String(x.d).slice(8) + '/' + String(x.d).slice(5, 7))}</small></div>`).join('')}</div></section>
      <section class="bx-panel"><div class="bx-panel-head"><h3>كل حملة ومتابعة</h3></div><div class="gx-scroll"><table class="gx-t"><thead><tr><th>الحملة</th><th>أُرسلت</th><th>فتحوا</th><th>ضغطوا</th><th>سجّلوا</th><th>دفعوا</th><th>الإيراد</th></tr></thead><tbody>
        ${(d.items || []).map((x) => `<tr><td dir="auto">${E(label(x.label))}</td><td>${n(x.sent)}</td><td>${pc(x.opened, x.sent)}</td><td>${n(x.clicked)} <small>${pc(x.clicked, x.sent)}</small></td><td>${n(x.signups)}</td><td><b>${n(x.buyers)}</b></td><td>${N(x.revenue) ? money(x.revenue) : '—'}</td></tr>`).join('')}</tbody></table></div></section>
      <div class="gx-two">
        <section class="bx-panel"><div class="bx-panel-head"><h3>الصفحات التي زاروها بعد الضغط</h3></div>${bars(d.pages || [], (r) => pg(r.path))}</section>
        <section class="bx-panel"><div class="bx-panel-head"><h3>الدورات الأكثر زيارة من البريد</h3></div>${bars(d.courses || [], (r) => r.title)}</section>
        <section class="bx-panel"><div class="bx-panel-head"><h3>الروابط الأكثر ضغطًا</h3></div>${bars(d.links || [], (r) => link(r.link))}</section>
        <section class="bx-panel"><div class="bx-panel-head"><h3>شرائح جهات الاتصال</h3></div>${bars(Object.entries(d.stages || {}).map(([s, c]) => ({ s, n: c })).sort((a, b) => b.n - a.n), (r) => STAGE[r.s] || r.s)}</section>
      </div>
      <p class="bx-hint">الفتح رقم تقريبي وليس دليلًا على القراءة: يحمّل Apple Mail الصور تلقائيًا، وتحجبها برامج أخرى. اعتمد على الضغط والتسجيل والدفع. لا يُحسب الضغط خلال دقيقتين من الإرسال من جهاز كمبيوتر، لأنه في الغالب برنامج فحص روابط. يُحسب كل دفع مرة واحدة، لآخر رسالة ضغطها المشتري خلال 7 أيام.</p></div>`;
  }
  const CSS = `.gx{display:grid;gap:16px;margin-bottom:16px}.gx>*{margin:0}.gx-two .bx-panel{margin:0}.gx-off{font-size:.8rem;font-weight:600;opacity:.75}.gx-fun,.gx-bars{display:grid;gap:9px}.gx-fun>div,.gx-bars>div{display:grid;grid-template-columns:minmax(110px,210px) minmax(0,1fr) auto;gap:10px;align-items:center}.gx-fun>div{grid-template-columns:minmax(110px,190px) minmax(0,1fr) minmax(56px,auto) 58px}
.gx-fun span,.gx-bars span{overflow-wrap:anywhere}.gx-fun i,.gx-bars i{height:12px;border-radius:4px;background:var(--surface-raised);overflow:hidden}.gx-fun em,.gx-bars em{display:block;height:100%;background:var(--gx-a,var(--brand-lime));border-radius:4px}.gx b,.gx-t td{font-variant-numeric:tabular-nums}.gx-fun small{opacity:.75}
.gx-days{display:flex;gap:6px;align-items:end;overflow-x:auto;padding-top:6px}.gx-days>div{flex:1 0 30px;text-align:center}.gx-days u{display:flex;gap:2px;height:130px;align-items:end;justify-content:center;text-decoration:none}.gx-days u i{width:10px;min-height:1px;border-radius:3px 3px 0 0}.gx .o{background:var(--gx-a,var(--brand-lime))}.gx .c{background:var(--gx-b,#8ea2ff)}.gx-key{display:flex;gap:6px;align-items:center;font-size:.85rem}.gx-key i{width:11px;height:11px;border-radius:3px}
.gx-tl{list-style:none;margin:10px 0 0;padding:0;max-height:460px;overflow:auto}.gx-tl li{display:grid;grid-template-columns:120px 160px minmax(0,1fr);gap:10px;padding:8px 0;border-bottom:1px solid var(--line)}.gx-tl span{overflow-wrap:anywhere}.gx-tl time,.gx-tl em{opacity:.75;font-style:normal}@media(max-width:560px){.gx-tl li{grid-template-columns:1fr}}.gx-scroll{overflow-x:auto}.gx-t{width:100%;border-collapse:collapse;font-size:.92rem}.gx-t th,.gx-t td{padding:9px 8px;text-align:start;border-bottom:1px solid var(--line)}.gx-t td:first-child{min-width:190px}.gx-two{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,460px),1fr));gap:16px}@media(max-width:560px){.gx-fun>div,.gx-bars>div{grid-template-columns:minmax(0,1fr) auto}.gx-fun i,.gx-bars i{grid-column:1/-1;order:3}.gx-fun small{display:none}}`;
  const KIND = { sent: '✉️ أُرسلت رسالة', pending: '⏳ رسالة في الانتظار', sending: '⏳ رسالة قيد الإرسال', failed: '⚠️ فشل الإرسال', delivered: '📬 وصلت', delayed: '⏳ تأخر الوصول', bounced: '⚠️ ارتدّت', suppressed: '⚠️ لم تُسلَّم (عنوان موقوف)', complained: '⚠️ بلاغ بريد مزعج', open: '👁 فتح', click: '🔗 ضغط', visit: '🌐 زار صفحة', signup: '👤 أنشأ حسابًا', unsubscribed: '🚫 ألغى الاشتراك', payment_paid: '💳 دفع', payment_pending: '💳 بدأ الدفع', payment_failed: '💳 فشل الدفع', payment_refunded: '💳 استرداد' };
  const when = (d) => new Date(d).toLocaleString(window.LOC || 'ar-EG-u-nu-latn', { timeZone: 'Africa/Cairo', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
  const pg = (p) => PAGE[p] || (String(p).startsWith('/course-') ? 'دورة: ' + p.replace(/^\/course-|\.html$/g, '') : p);
  function person(d) {
    const ev = d.events || [], lb = (l) => (l === 'account' ? 'رسالة حساب' : l === 'reactivation' ? 'حملة إعادة التفعيل' : l ? label(l) : '');
    const det = (x) => (x.kind === 'visit' ? pg(x.detail) : x.kind === 'click' ? link(x.detail || 'cta') : x.kind === 'open' ? '' : x.kind.startsWith('payment_') ? money(x.detail) : x.detail || '');
    if (!ev.length) return '<p class="bx-hint">لا يوجد أي سجل لهذا البريد.</p>';
    return `<p><b dir="auto">${E(d.name || d.email)}</b> ${d.user ? `<span class="bx-st bx-st-ok">${d.other_email ? 'سجّل ببريد آخر: <bdi>' + E(d.other_email) + '</bdi>' : 'لديه حساب'}</span>` : '<span class="bx-st bx-st-mute">بلا حساب</span>'}${d.optout ? ' <span class="bx-st bx-st-warn">ألغى الاشتراك في الرسائل</span>' : ''}</p>
      <ol class="gx-tl">${ev.map((x) => `<li><time>${when(x.at)}</time><b>${KIND[x.kind] || E(x.kind)}</b><span dir="auto">${E([lb(x.label && x.kind === 'visit' ? '' : x.label), det(x)].filter(Boolean).join(' · '))}${x.auto ? ' <em>(آلي على الأرجح)</em>' : ''}</span></li>`).join('')}</ol>`;
  }
  const journeys = (r) => r.length ? `<div class="gx-scroll"><table class="gx-t"><thead><tr><th>الشخص</th><th>الرسالة</th><th>وقت الضغط</th><th>الصفحات بالترتيب</th><th>سجّل</th><th>دفع</th></tr></thead><tbody>${r.map((x) => `<tr><td dir="ltr">${E(x.email)}</td><td dir="auto">${E(label(x.label || ''))}</td><td>${when(x.clicked_at)}</td><td dir="auto">${(x.path || []).map((p) => E(pg(p))).join(' ← ') || '—'}</td><td>${x.signed_up ? 'نعم' : '—'}</td><td>${N(x.paid) ? money(x.paid) : '—'}</td></tr>`).join('')}</tbody></table></div>` : '<p class="bx-hint">تظهر الرحلات هنا مع أول ضغطة على رابط في رسالة بعد تفعيل التتبع الجديد.</p>';
  window.GrowthView = { render, person, journeys, CSS, FLOW, STAGE, FIELD };

  const ANGLES = { courses: 'الدورات المتخصصة (الرسالة الأساسية)', career: 'التطور المهني', skills: 'المهارات التطبيقية', cv: 'السيرة الذاتية العلمية', research: 'البحث العلمي', offer: 'عرض لفترة محدودة' };
  window.growthAdmin = async function (main) {
    const $ = (s, r = document) => r.querySelector(s), D = window.Dash;
    if (!$('#gx-css')) document.head.insertAdjacentHTML('beforeend', `<style id="gx-css">${CSS}</style>`);
    let days = 30, data, due, cfg;
    const load = async () => {
      [data, due, cfg] = await Promise.all([sb.rpc('growth_dashboard', { p_days: days }), sb.rpc('growth_run', { p_dry: true }).catch(() => null), sb.one('site_content', { select: 'data', key: 'eq.email_growth' }).then((r) => (r && r.data) || {}).catch(() => ({}))]);
      draw();
    };
    const pick = `<label for="gx-d" class="bx-hint">الفترة</label> <select id="gx-d" class="bx-select" style="width:auto;display:inline-block">${[7, 30, 60, 90].map((x) => `<option value="${x}">آخر ${x} ${x < 11 ? 'أيام' : 'يومًا'}</option>`).join('')}</select>`;
    function draw() {
      const on = !!cfg.enabled, fl = cfg.flows || {};
      main.innerHTML = `<div style="margin-bottom:14px">${pick}</div>${render(data)}
        ${D.panel('سجل شخص واحد', `<form id="gx-pf" style="display:flex;gap:8px;flex-wrap:wrap"><label for="gx-pe" style="position:absolute;width:1px;height:1px;overflow:hidden">البريد الإلكتروني</label><input id="gx-pe" class="bx-input" type="email" dir="ltr" required placeholder="name@example.com" style="flex:1;min-width:220px"><button class="bs-btn bs-btn-secondary">عرض السجل</button></form><p class="bx-hint">كل رسالة وصلته، وما فتحه وضغطه، والصفحات التي زارها، وتسجيله ومدفوعاته، بالترتيب الزمني.</p><div id="gx-pr" aria-live="polite"></div>`)}
        ${D.panel('آخر الرحلات من البريد إلى الموقع', '<div id="gx-jr"><p class="bx-hint">جارٍ التحميل…</p></div>')}
        ${D.panel('المتابعة التلقائية', `<div class="bx-formmsg ${on ? 'ok' : 'err'}" style="display:block">${on ? '● المتابعة تعمل' : '○ المتابعة متوقفة، ولن تُرسل أي رسالة'}</div>
          <p class="bx-hint">يستلم الشخص متابعة واحدة على الأكثر كل ${E(cfg.gap_hours || 72)} ساعة، ورسالتين تسويقيتين على الأكثر كل 7 أيام من كل مصادر المنصة. تتوقف المتابعة فور الاشتراك.</p>
          <div style="display:grid;gap:8px">${Object.entries(FLOW).map(([f, t]) => `<div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap"><label class="bx-check" style="flex:1;margin:0"><input type="checkbox" data-f="${f}" ${fl[f] ? 'checked' : ''}> ${t}</label><small class="bx-hint">مستحق الآن: ${n((due && due.due && due.due[f]) || 0)}</small><button type="button" class="bs-btn bs-btn-ghost bs-btn-sm" data-p="${f}">معاينة</button></div>`).join('')}</div>
          <div class="bx-formmsg" id="gx-m" aria-live="polite"></div><div class="bx-btnrow"><button type="button" class="bs-btn bs-btn-secondary" id="gx-s">حفظ</button><button type="button" class="bs-btn ${on ? 'bs-btn-ghost' : 'bs-btn-primary'}" id="gx-t">${on ? 'إيقاف المتابعة' : 'تشغيل المتابعة'}</button></div>`)}
        ${D.panel('رسائل حملات جاهزة', `<p class="bx-hint" style="margin-top:0">تُنشئ «مسودة» فقط. اختر الجمهور وأرسل تجربة إلى بريدك من «حملات البريد» قبل بدء الإرسال.</p><div style="display:grid;gap:8px">${Object.entries(ANGLES).map(([a, t]) => `<div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap"><b style="flex:1">${t}</b><button type="button" class="bs-btn bs-btn-ghost bs-btn-sm" data-p="${a}">معاينة</button><button type="button" class="bs-btn bs-btn-secondary bs-btn-sm" data-n="${a}">إنشاء مسودة</button></div>`).join('')}</div>`)}`;
      $('#gx-pf', main).onsubmit = async (ev) => {
        ev.preventDefault(); const box = $('#gx-pr', main); box.innerHTML = '<p class="bx-hint">جارٍ التحميل…</p>';
        try { box.innerHTML = person(await sb.rpc('email_person', { p_email: $('#gx-pe', main).value })); } catch (e) { box.innerHTML = `<p class="bx-formmsg err">${E(arErr(e))}</p>`; }
      };
      sb.rpc('growth_journey', { p_limit: 30 }).then((r) => { const b = $('#gx-jr', main); if (b) b.innerHTML = journeys(r || []); }).catch((e) => { const b = $('#gx-jr', main); if (b) b.innerHTML = `<p class="bx-formmsg err">${E(arErr(e))}</p>`; });
      const m = $('#gx-m', main), say = (t, k) => { m.className = 'bx-formmsg ' + (k || ''); m.textContent = t; };
      $('#gx-d', main).value = String(days); $('#gx-d', main).onchange = (e) => { days = +e.target.value; load().catch((x) => ui.toast(arErr(x))); };
      const save = async (extra) => { const flows = {}; main.querySelectorAll('[data-f]').forEach((c) => (flows[c.dataset.f] = c.checked)); await sb.update('site_content', { key: 'eq.email_growth' }, { data: { ...cfg, flows, ...(extra || {}) }, updated_at: new Date().toISOString() }); await load(); };
      $('#gx-s', main).onclick = () => save().then(() => ui.toast('تم الحفظ')).catch((e) => say(arErr(e), 'err'));
      $('#gx-t', main).onclick = (ev) => {
        if (!on && ev.target.dataset.sure !== '1') { ev.target.dataset.sure = '1'; ev.target.textContent = 'تأكيد التشغيل'; return say('ستبدأ المتابعة للحملات التي تُرسل من الآن فقط، ولن تُراسل من استلم حملات سابقة.'); }
        save(on ? { enabled: false } : { enabled: true, since: new Date().toISOString() }).catch((e) => say(arErr(e), 'err'));
      };
      main.querySelectorAll('[data-p]').forEach((b) => (b.onclick = async () => {
        try { const [A, B] = await Promise.all(['A', 'B'].map((v) => sb.rpc('growth_preview', { p_kind: b.dataset.p, p_variant: v })));
          ui.modal(`<h3>معاينة</h3><p class="bx-hint">العنوان (أ): <b>${E(A.subject)}</b><br>العنوان (ب): <b>${E(B.subject)}</b></p><iframe title="معاينة الرسالة" sandbox="" style="width:100%;height:560px;border:1px solid var(--line);border-radius:12px" srcdoc="${E(A.html)}"></iframe><div class="bx-modal-actions"><button type="button" class="bs-btn bs-btn-ghost" data-x>إغلاق</button></div>`, (md, close) => { $('[data-x]', md).onclick = close; });
        } catch (e) { ui.toast(/no live offer/.test(e.message || '') ? 'لا يوجد عرض سارٍ الآن.' : arErr(e)); }
      }));
      main.querySelectorAll('[data-n]').forEach((b) => (b.onclick = async () => {
        b.disabled = true;
        try { const p = await sb.rpc('growth_preview', { p_kind: b.dataset.n, p_variant: 'A' });
          await sb.insert('email_campaigns', { name: ANGLES[b.dataset.n] + ' · مسودة', subject: p.subject.replace('عبده، ', '{name}، '), heading: ANGLES[b.dataset.n], body: 'رسالة جاهزة بتصميمها ونصها. تغيير هذا النص لا يغيّر الرسالة.', audience: 'growth:leads', template: 'growth:' + b.dataset.n, status: 'draft' });
          ui.toast('أُنشئت المسودة في «حملات البريد»');
        } catch (e) { ui.toast(arErr(e)); } b.disabled = false;
      }));
    }
    main.innerHTML = '<p class="bx-hint">جارٍ التحميل…</p>';
    try { await load(); } catch (e) { main.innerHTML = D.panel('نتائج البريد', `<p class="bx-formmsg err">${E(arErr(e))}</p>`); }
  };
})();
