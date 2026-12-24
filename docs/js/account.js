/* Student account */
(() => {
  'use strict';
  const D = window.Dash;
  let me;

  async function subscription() {
    const rows = await sb.get('subscriptions', { select: '*,plans(name,duration_months)', order: 'ends_at.desc', limit: 10 });
    const now = Date.now();
    const active = rows.filter((s) => new Date(s.starts_at) <= now && new Date(s.ends_at) >= now);
    const upcoming = rows.filter((s) => new Date(s.starts_at) > now);
    return { rows, current: active[0] || null, upcoming };
  }

  async function myCourses() {
    const prog = await sb.get('lecture_progress', { select: 'lecture_id,completed,max_pct,updated_at,lectures(id,title,position,course_id)', order: 'updated_at.desc', limit: 500 });
    const ids = [...new Set(prog.map((p) => p.lectures && p.lectures.course_id).filter(Boolean))];
    if (!ids.length) return [];
    const cs = await sb.get('courses', { select: 'id,slug,title,cover_code,lectures(id,position,title)', id: 'in.(' + ids.join(',') + ')' });
    return cs.map((c) => {
      const mine = prog.filter((p) => p.lectures && p.lectures.course_id === c.id);
      const done = mine.filter((p) => p.completed).length, total = (c.lectures || []).length;
      const last = mine[0];
      return { ...c, done, total, pct: total ? Math.round((done / total) * 100) : 0, last, updated: last ? last.updated_at : null };
    }).sort((a, b) => new Date(b.updated) - new Date(a.updated));
  }


  const GWN = { paymob: 'Paymob', stripe: 'Stripe', fawaterk: 'Fawaterk', manual: 'تحويل يدوي' };
  function receiptModal(p) {
    const item = p.plans ? 'اشتراك: ' + p.plans.name : p.courses ? 'دورة تفاعلية: ' + p.courses.title : '—';
    const loc = p.currency && p.currency !== 'EGP';
    const amt = loc ? Number(p.amount_local) : Number(p.amount_egp), fee = loc ? Number(p.fee_local || 0) : Number(p.fee_egp || 0), total = amt + fee;
    const disc = loc ? 0 : Number(p.discount_egp || 0), list = loc ? amt : Number(p.list_price_egp ?? p.amount_egp);
    const M = (v) => (loc ? `${EGP(v)} ${p.currency}` : D.money(v));
    const row = (k, v) => `<tr><td style="padding:6px 0;color:inherit;opacity:.75">${k}</td><td style="padding:6px 0;text-align:left">${v}</td></tr>`;
    ui.modal(`<div class="bx-cert" style="text-align:right"><h4 style="text-align:center">Biosyn Eg</h4><small style="display:block;text-align:center">إيصال دفع</small>
      <table style="width:100%;border-collapse:collapse;margin-top:12px;font-size:14px">
      ${row('رقم الإيصال', `<b class="bs-latin">${esc(String(p.receipt_no || '—'))}</b>`)}${row('التاريخ', D.dateTime(p.paid_at || p.created_at))}${row('العميل', esc(me.full_name || '') + '<br><span class="bs-latin">' + esc(sb.user.email) + '</span>')}
      ${row('البند', esc(item))}${row('السعر', M(list))}${disc ? row('الخصم', '− ' + M(disc)) : ''}${fee ? row('رسوم بوابة الدفع', M(fee)) : ''}
      <tr><td style="padding:10px 0;border-top:1px solid currentColor"><b>الإجمالي المدفوع</b></td><td style="padding:10px 0;border-top:1px solid currentColor;text-align:left"><b>${M(total)}</b></td></tr>
      ${row('طريقة الدفع', esc(GWN[p.gateway] || p.gateway))}${row('الحالة', p.status === 'refunded' ? 'مُسترد' : 'مدفوع')}</table>
      <small style="display:block;margin-top:12px;text-align:center">هذا إيصال إلكتروني صادر من المنصة · contact@biosyneg.com</small></div>
      <div class="bx-modal-actions"><button type="button" class="bs-btn bs-btn-primary" data-print>طباعة / حفظ PDF</button><button type="button" class="bs-btn bs-btn-ghost" data-x>إغلاق</button></div>`,
    (m, close) => { $('[data-print]', m).onclick = () => window.print(); $('[data-x]', m).onclick = close; });
  }

  const views = {
    async home(main) {
      const [sub, courses, enr, certs, legacy, evc] = await Promise.all([subscription(), myCourses(), sb.get('enrollments', { select: '*,courses(slug,title,cover_code,starts_at,ends_at)' }), sb.get('certificates', { select: 'id', limit: 50 }), sb.get('legacy_users', { select: 'founding', user_id: 'eq.' + sb.user.id, founding: 'is.true' }).catch(() => []), sb.rpc('my_event_certificates').catch(() => [])]);
      const last = courses.find((c) => c.pct < 100) || courses[0];
      const first = (me.full_name || '').split(' ')[0] || 'بك';
      const fnd = legacy && legacy.length ? ' <span class="bx-founder" title="كنت معنا منذ البداية">★ عضو مؤسس</span>' : '';
      main.innerHTML = `<div id="paybanner"></div>
        ${last ? `<section class="bx-resume" aria-labelledby="hi"><span class="bs-wm bs-wm-brand" aria-hidden="true"></span><div class="bx-resume-cover" aria-hidden="true"><span>${esc(last.cover_code || last.title.slice(0, 2).toUpperCase())}</span></div><div class="bx-resume-body"><span class="bx-eyebrow">أهلاً ${esc(first)} · تابع من حيث توقفت</span>${fnd}<h2 id="hi" class="bs-latin" style="direction:ltr;text-align:right">${esc(last.title)}</h2><p style="margin:0">أنهيت ${last.done} من ${last.total} محاضرة</p><div class="bx-progress" role="progressbar" aria-valuenow="${last.pct}" aria-valuemin="0" aria-valuemax="100"><i style="width:${last.pct}%"></i></div></div><a href="watch.html?c=${esc(last.slug)}" class="bs-btn bs-btn-primary bs-btn-lg">تابع التعلم ←</a></section>`
          : `<section class="bx-resume"><span class="bs-wm bs-wm-brand" aria-hidden="true"></span><div class="bx-resume-body"><span class="bx-eyebrow">أهلاً ${esc(first)}</span>${fnd}<h2 id="hi">ابدأ رحلتك التعليمية</h2><p style="margin:0">${sub.current ? 'اشتراكك ساري. اختر دورة وابدأ المشاهدة.' : 'اشترك في إحدى الباقات للوصول إلى كل الدورات المسجلة.'}</p></div><a href="${sub.current ? 'courses.html' : 'pricing.html'}" class="bs-btn bs-btn-primary bs-btn-lg">${sub.current ? 'تصفح الدورات' : 'اختر باقة'}</a></section>`}
        <div class="bx-stats">
          ${(() => {
            if (!sub.current) return D.stat('الاشتراك', 'غير مشترك', '<a class="bx-link" href="pricing.html">عرض الباقات</a>');
            const lastEnd = sub.rows.reduce((m, r) => (new Date(r.ends_at) > m ? new Date(r.ends_at) : m), new Date(0));
            const soon = lastEnd - Date.now() <= 7 * 864e5, maxM = Math.max(...sub.rows.filter((r) => new Date(r.ends_at) > Date.now() && r.plans).map((r) => r.plans.duration_months || 0), 0);
            const act = soon ? '<a class="bx-link" href="pricing.html">جدّد الآن</a>' : maxM < 12 ? '<a class="bx-link" href="pricing.html">ترقية الباقة ↑</a>' : '';
            return D.stat('الاشتراك', esc(sub.current.plans.name), 'ساري حتى ' + D.date(lastEnd) + (act ? ' · ' + act : ''));
          })()}
          ${D.stat('دورات بدأتها', courses.length)}
          ${D.stat('محاضرات مكتملة', courses.reduce((s, c) => s + c.done, 0))}
          ${D.stat('الشهادات', certs.length + (evc || []).length)}
        </div>
        ${D.panel('دوراتي', courses.length ? courses.map((c) => `<div class="bx-crow"><div class="bx-mine-code">${esc(c.cover_code || c.title.slice(0, 2).toUpperCase())}</div><div><h4>${esc(c.title)}</h4><div class="bx-progress" role="progressbar" aria-valuenow="${c.pct}" aria-valuemin="0" aria-valuemax="100"><i style="width:${c.pct}%"></i></div><small>${c.done} من ${c.total} محاضرة</small></div><a href="watch.html?c=${esc(c.slug)}" class="bs-btn bs-btn-primary bs-btn-sm">${c.pct >= 100 ? 'مراجعة' : 'تابع'}</a></div>`).join('') : '<div class="bx-empty-big"><b>لم تبدأ أي دورة بعد</b><a class="bx-link" href="courses.html">تصفح الدورات المسجلة</a></div>')}
        ${enr.length ? D.panel('دوراتي التفاعلية', enr.map((e) => `<div class="bx-crow"><div class="bx-mine-code" style="font-size:18px">${esc((e.courses.cover_code || e.courses.title.slice(0, 2)).toUpperCase())}</div><div><h4>${esc(e.courses.title)}</h4><small>${e.courses.starts_at ? 'يبدأ ' + D.date(e.courses.starts_at) : 'سنوافيك بموعد الجلسات'}${e.courses.ends_at ? ' · ينتهي ' + D.date(e.courses.ends_at) + ' وتصدر شهادتك تلقائيًا' : ''}</small></div><span class="bx-st bx-st-ok">مسجّل</span></div>`).join('')) : ''}`;
      const q = new URLSearchParams(location.search), pay = q.get('payment');
      if (pay === 'cancelled') $('#paybanner').innerHTML = '<div class="bx-banner bx-appmsg" role="status">لم تكتمل عملية الدفع. لم يُخصم منك أي مبلغ، ويمكنك المحاولة مرة أخرى.</div>';
      if (pay === 'success') watchPayment(q.get('id'));
    },

    async payments(main) {
      const [rows, myRefs] = await Promise.all([sb.get('payments', { select: '*,plans(name),courses(title)', order: 'created_at.desc', limit: 100 }), sb.get('requests', { select: 'status,payload', type: 'eq.refund', user_id: 'eq.' + sb.user.id }).catch(() => [])]);
      const refOf = Object.fromEntries(myRefs.map((r) => [r.payload && r.payload.payment_id, r]));
      const REF_ST = { new: ['طلب الاسترداد وصل', 'warn'], in_review: ['طلب الاسترداد قيد المراجعة', 'info'], accepted: ['تم الاسترداد', 'ok'], rejected: ['رُفض طلب الاسترداد', 'mute'] };
      const sub = await subscription();
      main.innerHTML = D.panel('الاشتراك', sub.current
        ? `<p style="margin:0">باقتك الحالية: <b>${esc(sub.current.plans.name)}</b> · تنتهي في <b>${D.date(sub.current.ends_at)}</b>${sub.upcoming[0] ? ` · الباقة التالية تبدأ ${D.date(sub.upcoming[0].starts_at)}` : ''}.</p><p class="bx-hint">الاشتراك لا يتجدد تلقائيًا، يمكنك التمديد بالاشتراك في باقة جديدة وستبدأ بعد انتهاء الحالية. <a class="bx-link" href="pricing.html">عرض الباقات</a></p>`
        : '<p style="margin:0">ليس لديك اشتراك ساري. <a class="bx-link" href="pricing.html">اختر باقة</a></p>')
        + D.panel('المدفوعات', D.table(['التاريخ', 'البند', 'المبلغ', 'الحالة', ''], rows.map((p) => {
          const rq = refOf[p.id];
          const refundable = !rq && p.purpose === 'interactive_course' && p.status === 'paid' && p.paid_at && Date.now() <= new Date(p.paid_at).getTime() + 7 * 864e5;
          const rqTag = rq && p.status !== 'refunded' ? `<br><span class="bx-st bx-st-${REF_ST[rq.status][1]}" style="margin-top:4px">${REF_ST[rq.status][0]}</span>${rq.status === 'rejected' && rq.payload.decision_note ? `<br><small class="bx-hint">${esc(rq.payload.decision_note)}</small>` : ''}` : '';
          return [D.date(p.created_at), esc(p.plans ? p.plans.name : p.courses ? p.courses.title : p.purpose === 'consultation' ? 'استشارة' : '—'), paidTxt(p, 'total') + (Number(p.fee_egp) ? `<br><small class="bx-hint">منها ${paidTxt(p, 'fee')} رسوم البوابة</small>` : ''), D.badge('pay', p.status) + (p.gateway === 'manual' && p.status === 'pending' ? '<br><small class="bx-hint">تحويل يدوي قيد المراجعة</small>' : '') + rqTag, [p.receipt_no ? `<button class="bx-linkbtn" data-rc="${p.id}">الإيصال</button>` : '', refundable ? `<button class="bx-linkbtn" data-refund="${p.id}">اطلب الاسترداد</button>` : ''].filter(Boolean).join(' · ')];
        }), 'لا توجد مدفوعات بعد'));
      $$('[data-rc]', main).forEach((b) => (b.onclick = () => receiptModal(rows.find((p) => p.id === b.dataset.rc))));
      $$('[data-refund]', main).forEach((b) => (b.onclick = () => ui.modal(`<h3>طلب استرداد</h3><p>يمكن استرداد رسوم الدورة التفاعلية خلال أسبوع من الدفع، ويُلغى تسجيلك في الدورة بعد الاسترداد.</p><p class="bx-warnnote"><b>تنبيه:</b> يمكنك طلب الاسترداد مرة واحدة فقط لكل عملية دفع، فتأكد من قرارك قبل الإرسال.</p>
          <div class="bx-field"><label for="rr">السبب *</label><select id="rr" class="bx-select"><option value="">اختر السبب</option><option>المحتوى غير مناسب لمستواي</option><option>المواعيد غير مناسبة لي</option><option>اشتركت بالغلط</option><option>مشكلة تقنية في الحضور</option><option>سبب آخر</option></select></div>
          <div class="bx-field"><label for="rn">تفاصيل (اختياري)</label><textarea id="rn" class="bx-textarea" maxlength="1000"></textarea></div><div class="bx-formmsg" aria-live="polite"></div><div class="bx-modal-actions"><button class="bs-btn bs-btn-primary" data-ok>إرسال الطلب</button><button class="bs-btn bs-btn-ghost" data-x>إلغاء</button></div>`, (m, close) => {
        $('[data-x]', m).onclick = close;
        $('[data-ok]', m).onclick = async (ev) => { const t = $('.bx-formmsg', m), reason = $('#rr', m).value; if (!reason) { t.className = 'bx-formmsg err'; t.textContent = 'اختر سبب الاسترداد.'; return; } ev.target.disabled = true; try { await sb.rpc('request_refund', { p_payment: b.dataset.refund, p_note: $('#rn', m).value.trim() || null, p_reason: reason }); close(); ui.toast('وصل طلب الاسترداد وسنراجعه قريبًا، وسيصلك بريد إلكتروني بالقرار.'); D.reload(); } catch (e) { ev.target.disabled = false; t.className = 'bx-formmsg err'; t.textContent = /already requested/.test(e.message) ? 'سبق أن طلبت الاسترداد لهذه العملية، ويُقدَّم الطلب مرة واحدة فقط.' : /window/.test(e.message) ? 'انتهت مهلة الاسترداد (أسبوع من الدفع).' : arErr(e); } };
      })));
    },

    async messages(main) {
      main.innerHTML = D.panel('الرسائل والدعم', `<p class="bx-hint" style="margin-top:0">هنا أسئلتك للمحاضرين (من زر «اسأل المحاضر» في صفحة الدورة) وتذاكر الدعم والشكاوى مع فريق Biosyn.</p><div data-ib></div>`);
      await Chat.inbox($('[data-ib]', main), { mode: 'student', newTicket: true, empty: 'لا توجد رسائل بعد. إذا واجهتك مشكلة فافتح تذكرة جديدة.' });
      D.setBadge('messages', 0);
    },

    async certs(main) {
      const [own, enr, evc] = await Promise.all([
        sb.get('certificates', { select: '*,courses(title,kind)', order: 'issued_at.desc' }),
        sb.get('enrollments', { select: 'course_id,courses(title,kind,ends_at)' }).catch(() => []),
        sb.rpc('my_event_certificates').catch(() => []),
      ]);
      // programme certificates (claim.html, e.g. Research School) are listed with the course ones
      const certs = [...own, ...(evc || []).map((c) => ({ code: c.code, holder_name: c.holder_name, issued_at: c.issued_at, courses: { title: c.title } }))].sort((a, b) => new Date(b.issued_at) - new Date(a.issued_at));
      const have = new Set(certs.map((c) => c.course_id));
      const soon = enr.filter((e) => e.courses && e.courses.kind === 'interactive' && !have.has(e.course_id));
      main.innerHTML = D.panel('شهاداتي', (certs.length
        ? certs.map((c) => `<div class="bx-crow"><div class="bx-mine-code">${D.ic('cert')}</div><div><h4 dir="auto" style="text-align:right">${esc(c.courses.title)}</h4><small>صدرت في ${D.date(c.issued_at)} · رقم <span class="bs-latin" dir="ltr">${esc(c.code)}</span>${c.holder_name ? '' : ' · <b style="color:var(--warning,#f5b84a)">اكتب اسمك على الشهادة</b>'}</small></div><a class="bs-btn bs-btn-secondary bs-btn-sm" href="certificate.html?c=${encodeURIComponent(c.code)}">عرض وتحميل</a></div>`).join('')
        : '<div class="bx-empty-big"><b>لا توجد شهادات بعد</b>تظهر شهادة الدورة المسجلة هنا فور إتمام جميع محاضراتها، وتظهر شهادة الدورة التفاعلية تلقائيًا يوم انتهائها.</div>')
        + (soon.length ? `<h4 style="margin:22px 0 8px">شهادات في الطريق</h4>` + soon.map((e) => `<div class="bx-crow"><div class="bx-mine-code">${D.ic('cert')}</div><div><h4 dir="auto" style="text-align:right">${esc(e.courses.title)}</h4><small>${e.courses.ends_at ? 'ستصدر تلقائيًا يوم ' + D.date(e.courses.ends_at) + '، وسيصلك إشعار وبريد إلكتروني.' : 'ستصدر تلقائيًا بعد انتهاء الدورة، وسيصلك إشعار وبريد إلكتروني.'}</small></div><span class="bx-st">قريبًا</span></div>`).join('') : '')
        + `<p class="bx-hint" style="margin:16px 0 0">الاسم الذي يظهر على الشهادة مأخوذ من «الاسم على الشهادة» في الإعدادات، ويُثبَّت على كل شهادة وقت صدورها.</p>`);
    },
    async invite(main) {
      const refs = await sb.rpc('my_referrals').catch(() => null);
        if (!refs || !refs.code) { main.innerHTML = D.panel('شهر مجاني', '<div class="bx-empty-big"><b>رابط الدعوة غير جاهز</b>حاول مرة أخرى بعد قليل.</div>'); return; }
        const link = new URL('index.html?ref=' + refs.code, location.href).href;
        const since = Math.min(3, Number(refs.since_last || 0)), total = Number(refs.subscribed || 0);
        const wait = refs.next_month_at && new Date(refs.next_month_at) > new Date();
        const left = 3 - since, leftTxt = left === 1 ? 'صديق واحد إضافي' : left === 2 ? 'صديقان إضافيان' : '3 أصحاب';
        const bar = (v, max) => `<div class="rf-bar"><i style="width:${Math.min(100, (v / max) * 100)}%"></i></div>`;
        main.innerHTML = D.panel('ادعُ أصحابك واكسب شهور مجانية 🎁', `<p style="margin-top:0">شارك رابطك. صاحبك بيتحسب لما يشترك في أي باقة مدفوعة لأول مرة.</p>
          <ul class="rf-rules"><li><b>3 أصحاب يشتركوا</b> = <b>شهر مجاني</b>، ويمكنك الحصول عليه مجددًا كل 6 أشهر بدعوة 3 أصدقاء جدد.</li><li><b>10 أصحاب يشتركوا</b> = <b>6 شهور مجانًا</b> (مرة واحدة).</li></ul>
          <div style="display:flex;gap:8px;flex-wrap:wrap"><input class="bx-input" dir="ltr" readonly value="${esc(link)}" id="reflink" style="flex:1;min-width:220px"><button class="bs-btn bs-btn-secondary" id="refcopy" type="button">نسخ الرابط</button></div>
          <div class="rf-prog"><div><span>الشهر المجاني الجاي</span><b>${since} من 3</b>${bar(since, 3)}<small>${since >= 3 && wait ? 'هيتضاف تلقائي يوم ' + D.date(refs.next_month_at) : wait && since < 3 ? `المتبقي ${leftTxt} · ومتاح بعد ${D.date(refs.next_month_at)}` : since < 3 ? `المتبقي ${leftTxt}` : 'هيتضاف تلقائي'}</small></div>
          <div><span>6 شهور مجانًا</span><b>${refs.semiannual_done ? '✓' : Math.min(total, 10) + ' من 10'}</b>${bar(refs.semiannual_done ? 10 : total, 10)}<small>${refs.semiannual_done ? 'كسبتها 🎉' : `المتبقي ${10 - Math.min(total, 10)} صاحب`}</small></div></div>
          <p class="bx-hint">سجّلوا من رابطك: <b>${refs.signed_up}</b> · اشتركوا: <b>${total}</b> · ما حصلت عليه حتى الآن: <b>${refs.months_earned || 0}</b> شهر مجاني</p>`);
        $('#refcopy', main).onclick = async () => { try { await navigator.clipboard.writeText(link); ui.toast('تم نسخ رابط الدعوة.'); } catch { $('#reflink', main).select(); } };
          },
    async settings(main) {
      main.innerHTML = D.panel('بيانات الحساب', `<form class="bx-form2" id="pf" novalidate><div class="row2"><div class="bx-field"><label for="pn">الاسم الكامل</label><input id="pn" class="bx-input" value="${esc(me.full_name)}"></div><div class="bx-field"><label for="pcn">الاسم على الشهادة (بالإنجليزي)</label><input id="pcn" class="bx-input" dir="ltr" maxlength="80" placeholder="Ahmed Mohamed Ali" value="${esc(me.cert_name || '')}"></div><div class="bx-field"><label for="pe">البريد الإلكتروني</label><input id="pe" class="bx-input" dir="ltr" value="${esc(sb.user.email)}" disabled></div></div>
        <div class="row2"><div class="bx-field"><label for="pp">الهاتف</label><input id="pp" class="bx-input" dir="ltr" type="tel" value="${esc(me.phone || '')}"></div><div class="bx-field"><label for="pw">واتساب</label><input id="pw" class="bx-input" dir="ltr" type="tel" value="${esc(me.whatsapp || '')}"></div><div class="bx-field"><label for="pc">الدولة</label><input id="pc" class="bx-input" value="${esc(me.country || '')}"></div></div>
        <div class="bx-formmsg" aria-live="polite"></div><div class="bx-btnrow"><button class="bs-btn bs-btn-primary" type="submit">حفظ</button></div></form>`);
      // change password (Google-only accounts have none: they use "forgot password" to create one)
      main.insertAdjacentHTML('beforeend', D.panel('كلمة المرور', `<form class="bx-form2" id="cpw" novalidate><div class="row2"><div class="bx-field"><label for="np1">كلمة المرور الجديدة</label><input id="np1" class="bx-input" type="password" dir="ltr" autocomplete="new-password" minlength="8" placeholder="8 أحرف على الأقل"></div><div class="bx-field"><label for="np2">أعد كتابتها</label><input id="np2" class="bx-input" type="password" dir="ltr" autocomplete="new-password" minlength="8"></div></div>
        <div class="bx-formmsg" aria-live="polite"></div><div class="bx-btnrow"><button class="bs-btn bs-btn-secondary" type="submit">تغيير كلمة المرور</button></div></form>`));
      $('#cpw', main).onsubmit = async (ev) => {
        ev.preventDefault(); const f = ev.currentTarget, m = $('.bx-formmsg', f), a = $('#np1', f).value, b = $('#np2', f).value, btn = $('button', f);
        if (a.length < 8) { m.className = 'bx-formmsg err'; m.textContent = 'كلمة المرور يجب ألا تقل عن 8 أحرف.'; return; }
        if (a !== b) { m.className = 'bx-formmsg err'; m.textContent = 'كلمتا المرور غير متطابقتين.'; return; }
        btn.disabled = true;
        try { await sb.auth.updatePassword(a); f.reset(); m.className = 'bx-formmsg ok'; m.textContent = 'تم تغيير كلمة المرور ✓'; }
        catch (e) { m.className = 'bx-formmsg err'; m.textContent = /reauth|recent/i.test(e.message) ? 'لأمان حسابك: سجّل خروج وادخل تاني، أو استخدم «نسيت كلمة المرور» من صفحة الدخول.' : /same|different from the old/i.test(e.message) ? 'اختر كلمة مرور مختلفة عن السابقة.' : arErr(e); }
        btn.disabled = false;
      };
      const devs = await sb.get('user_devices', { select: '*', user_id: 'eq.' + sb.user.id, order: 'last_seen.desc' }).catch(() => []);
      const myDev = window.deviceId && deviceId();
      main.insertAdjacentHTML('beforeend', D.panel('الأجهزة', `<p class="bx-hint" style="margin-top:0">يمكنك مشاهدة المحاضرات من جهازين كحد أقصى. لإضافة جهاز جديد أزل جهازًا قديمًا (مرة كل 7 أيام).</p>` +
        D.table(['الجهاز', 'آخر استخدام', ''], devs.map((d) => [esc(d.label || 'جهاز') + (d.device_id === myDev ? ' <span class="bs-badge bs-badge-new">هذا الجهاز</span>' : ''), D.dateTime(d.last_seen), `<button class="bx-linkbtn" data-rmdev="${esc(d.device_id)}">إزالة</button>`]), 'لم تشاهد من أي جهاز بعد')));
      $$('[data-rmdev]', main).forEach((b) => (b.onclick = async () => {
        if (!confirm('إزالة هذا الجهاز؟ يمكنك إزالة جهاز مرة واحدة كل 7 أيام.')) return;
        try { await sb.rpc('remove_my_device', { p_device: b.dataset.rmdev }); ui.toast('تمت إزالة الجهاز.'); D.reload(); } catch (err) { ui.toast(arErr(err), 'err'); }
      }));
      $('#pf', main).onsubmit = async (e) => {
        e.preventDefault(); const m = $('.bx-formmsg', main);
        try { const r = await sb.update('profiles', { id: 'eq.' + sb.user.id }, { full_name: $('#pn').value.trim(), cert_name: $('#pcn').value.trim() || null, phone: $('#pp').value.trim() || null, whatsapp: $('#pw').value.trim() || null, country: $('#pc').value.trim() || null }); me = r[0] || me; m.className = 'bx-formmsg ok'; m.textContent = 'تم الحفظ.'; }
        catch (err) { m.className = 'bx-formmsg err'; m.textContent = arErr(err); }
      };
    },
  };

  async function watchPayment(id) {
    const box = $('#paybanner'); if (!box || !id) return;
    box.innerHTML = '<div class="bx-banner bx-appmsg" role="status">استلمنا عودتك من صفحة الدفع، ننتظر تأكيد البوابة…</div>';
    for (let i = 0; i < 15; i++) {
      try { const p = await sb.one('payments', { select: 'status,amount_egp,fee_egp,gateway', id: 'eq.' + id });
        // Fawaterk: ask the server to check the invoice with Fawaterk right away (no waiting for the webhook)
        if (p && p.status === 'pending' && p.gateway === 'fawaterk' && i % 2 === 0) { const v = await sb.fn('webhook-fawaterk', { verify: id }).catch(() => null); if (v && v.status === 'paid') p.status = 'paid'; }
        if (p && p.status === 'paid') { window.track && track('purchase', { id, value: Number(p.amount_egp) + Number(p.fee_egp) }); ui.toast('تم تأكيد الدفع. اشتراكك فعّال الآن!'); history.replaceState(null, '', 'account.html'); D.reload(); return; } if (p && p.status === 'failed') { box.innerHTML = '<div class="bx-banner bx-appmsg" role="alert">فشلت عملية الدفع. لم يُخصم منك أي مبلغ.</div>'; return; } } catch {}
      await new Promise((r) => setTimeout(r, 3000));
    }
    box.innerHTML = '<div class="bx-banner bx-appmsg" role="status">ما زلنا في انتظار تأكيد البوابة. إذا خُصم المبلغ فسيتفعّل اشتراكك تلقائيًا خلال دقائق، وتجده في «الاشتراك والمدفوعات».</div>';
  }

  window.BiosynPages.account = async () => {
    me = await D.guard(['student', 'instructor', 'support', 'admin']); if (!me) return;
    const shared = await sb.rpc('my_shared_forms').catch(() => []);
    if (shared && shared.length) views.forms = (main) => window.FormsUI.shared(main);
    await D.shell({
      title: 'حسابي', who: me.full_name || sb.user.email, sub: D.roleAr[me.role],
      items: [{ id: 'home', label: 'الرئيسية', icon: 'home' }, { id: 'payments', label: 'الاشتراك والمدفوعات', icon: 'card' }, { id: 'certs', label: 'الشهادات', icon: 'cert' }, { id: 'invite', label: 'شهر مجاني', icon: 'gift' }, { id: 'messages', label: 'الرسائل والدعم', icon: 'chat' }, ...(shared && shared.length ? [{ id: 'forms', label: 'نماذج مشتركة معي', icon: 'list' }] : []), { id: 'settings', label: 'الإعدادات', icon: 'cog' }],
      views, topLink: '<a href="courses.html" class="bs-btn bs-btn-secondary bs-btn-sm">تصفح الدورات</a>',
    });
    if (window.Chat) Chat.unreadCounts().then((u) => D.setBadge('messages', (u && u.student) || 0));
  };
})();
