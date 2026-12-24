/* Admin → «شهادات البرامج»: people who claimed a certificate through a programme link (claim.html), with stop/restore and name fix. */
(function () {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  window.eventCertsAdmin = async function (main) {
    const D = window.Dash;
    const draw = async () => {
      const [progs, all] = await Promise.all([sb.get('event_programs', { select: '*', order: 'created_at.desc' }), sb.get('event_certificates', { select: '*', order: 'created_at.desc', limit: 2000 })]);
      const link = (p) => 'https://biosyneg.com/claim?k=' + p.key;
      const live = (p) => p.open && (!p.closes_at || new Date(p.closes_at) > new Date());
      main.innerHTML = progs.map((p) => {
        const l = all.filter((c) => c.program_id === p.id), off = l.filter((c) => !c.on_list && !c.revoked).length;
        return D.panel(`<span class="bs-latin" dir="ltr">${esc(p.title)}</span>`, `<div class="bx-stats">${D.stat('شهادات صادرة', l.filter((c) => !c.revoked).length)}${D.stat('من خارج القائمة المسجّلة', off, 'تحتاج إلى مراجعتك')}${D.stat('التسجيل', live(p) ? 'مفتوح' : 'مغلق', live(p) && p.closes_at ? 'حتى ' + D.dateTime(p.closes_at) : '')}</div>
          <p class="bx-hint">يستطيع كل من لديه الرابط إصدار شهادة، لذلك أرسله إلى مشتركي البرنامج فقط، وأغلق التسجيل بعد انتهائهم. إذا وجدت شخصًا من غير المشتركين، فأوقف شهادته.</p>
          <div class="bx-btnrow" style="margin-bottom:14px"><button class="bs-btn bs-btn-primary bs-btn-sm" data-copy="${esc(link(p))}">نسخ رابط الفورم</button><button class="bs-btn bs-btn-secondary bs-btn-sm" data-open="${p.id}">${live(p) ? 'إغلاق التسجيل' : 'فتح التسجيل 36 ساعة'}</button><button class="bs-btn bs-btn-ghost bs-btn-sm" data-csv="${p.id}">تنزيل البيانات (CSV)</button></div>
          ${D.table(['الاسم على الشهادة', 'البريد', 'واتساب', 'رقم الشهادة', 'التاريخ', 'الحالة', ''], l.map((c) => [`<b dir="auto">${esc(c.holder_name)}</b>`, `<span dir="ltr">${esc(c.email)}</span>`, `<a class="bx-link" dir="ltr" target="_blank" rel="noopener" href="https://wa.me/${esc(c.phone.replace(/\D/g, '').replace(/^0(?=1\d{9}$)/, '20'))}">${esc(c.phone)}</a>`, `<a class="bx-link" dir="ltr" target="_blank" href="certificate.html?c=${esc(c.code)}">${esc(c.code)}</a>`, D.dateTime(c.created_at),
            `<span class="bx-st bx-st-${c.revoked ? 'danger' : c.on_list ? 'ok' : 'warn'}">${c.revoked ? 'موقوفة' : c.on_list ? 'في القائمة ✓' : 'خارج القائمة'}</span>`,
            `<div class="bx-btnrow" style="margin:0"><button class="bs-btn bs-btn-ghost bs-btn-sm" data-name="${c.id}">تعديل الاسم</button><button class="bs-btn bs-btn-ghost bs-btn-sm" data-rev="${c.id}">${c.revoked ? 'استعادة' : 'إيقاف'}</button></div>`]), 'لم يُصدر أحد شهادته بعد.')}`);
      }).join('') || D.panel('شهادات البرامج', '<p class="bx-hint">لا توجد برامج.</p>');
      const save = async (t, id, v, ok) => { try { await sb.update(t, { id: 'eq.' + id }, v); ui.toast(ok); await draw(); } catch (e) { ui.toast(arErr(e), 'err'); } };
      $$('[data-copy]', main).forEach((b) => (b.onclick = async () => { try { await navigator.clipboard.writeText(b.dataset.copy); ui.toast('تم نسخ الرابط.'); } catch { ui.toast(b.dataset.copy); } }));
      $$('[data-open]', main).forEach((b) => (b.onclick = () => { const p = progs.find((x) => x.id === b.dataset.open); save('event_programs', p.id, live(p) ? { open: false } : { open: true, closes_at: new Date(Date.now() + 36 * 36e5).toISOString() }, live(p) ? 'تم إغلاق التسجيل.' : 'تم فتح التسجيل.'); }));
      $$('[data-rev]', main).forEach((b) => (b.onclick = () => { const c = all.find((x) => x.id === b.dataset.rev); if (!c.revoked && !confirm('هل تريد إيقاف هذه الشهادة؟ لن تظهر بعدها في صفحة التحقق.')) return; save('event_certificates', c.id, { revoked: !c.revoked }, c.revoked ? 'تمت استعادة الشهادة.' : 'تم إيقاف الشهادة.'); }));
      $$('[data-name]', main).forEach((b) => (b.onclick = () => {
        const c = all.find((x) => x.id === b.dataset.name);
        ui.modal(`<h3>تعديل الاسم على الشهادة</h3><div class="bx-field"><label for="ec-n">الاسم</label><input id="ec-n" class="bx-input" dir="auto" maxlength="60" value="${esc(c.holder_name)}"></div><div class="bx-modal-actions"><button class="bs-btn bs-btn-primary" data-go>حفظ</button><button class="bs-btn bs-btn-ghost" data-x>إلغاء</button></div>`, (m, close) => {
          $('[data-x]', m).onclick = close;
          $('[data-go]', m).onclick = () => { const v = $('#ec-n', m).value.trim(); if (v.length < 5) return; close(); save('event_certificates', c.id, { holder_name: v }, 'تم تعديل الاسم.'); };
        });
      }));
      $$('[data-csv]', main).forEach((b) => (b.onclick = () => {
        // a leading = + - @ would run as a formula in Excel
        const cell = (v) => `"${String(v ?? '').replace(/^([=+\-@])/, "'$1").replace(/"/g, '""')}"`;
        const rows = [['الاسم', 'البريد', 'واتساب', 'رقم الشهادة', 'التاريخ', 'في القائمة', 'موقوفة'], ...all.filter((c) => c.program_id === b.dataset.csv).map((c) => [c.holder_name, c.email, c.phone, c.code, c.created_at, c.on_list ? 'نعم' : 'لا', c.revoked ? 'نعم' : 'لا'])];
        const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['\ufeff' + rows.map((r) => r.map(cell).join(',')).join('\n')], { type: 'text/csv;charset=utf-8' })); a.download = 'certificates.csv'; a.click();
      }));
    };
    await draw();
  };
})();
