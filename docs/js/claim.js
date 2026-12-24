/* claim.html?k=KEY — a participant of a finished programme types name, email and WhatsApp and gets the certificate and gets the certificate.
   It belongs to a student account: visitors create one here (the certificate is issued by the database once they confirm their
   email, see 0174) or sign in; signed-in students get it at once. It then shows in account.html → «شهاداتي». */
(function () {
  'use strict';
  const key = (new URLSearchParams(location.search).get('k') || '').trim(), self = 'claim.html?k=' + key;
  const ERR = {
    'bad name': 'اكتب اسمك بالكامل (اسمين على الأقل، وبدون أرقام أو رموز).', 'bad email': 'البريد الإلكتروني غير صحيح.', 'bad phone': 'رقم الواتساب غير صحيح. اكتبه كاملًا، ومع كود الدولة إذا كان من خارج مصر.',
    'invalid link': 'هذا الرابط غير صحيح.', 'registration closed': 'انتهى تسجيل بيانات الشهادات لهذا البرنامج. تواصل معنا للمساعدة.', 'certificate revoked': 'هذه الشهادة موقوفة. تواصل معنا للمساعدة.', 'too many requests': 'محاولات كثيرة. حاول مرة أخرى غدًا أو تواصل معنا.',
    'login required': 'انتهت جلستك. سجّل الدخول ثم حاول مرة أخرى.', 'already registered': 'هذا البريد مسجّل بالفعل. سجّل الدخول لاستخراج شهادتك.', 'rate limit': 'محاولات كثيرة. انتظر قليلًا ثم حاول مرة أخرى.',
  };
  const errText = (e) => ERR[Object.keys(ERR).find((k) => String(e.message).toLowerCase().includes(k))] || (e.pwned ? e.message : '') || 'تعذّر إتمام العملية. تحقق من اتصالك وحاول مرة أخرى.';
  const day = (v) => new Date(v).toLocaleDateString('ar-EG-u-nu-latn', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });

  async function page() {
    const root = document.querySelector('[data-claim]');
    const fail = (t, s) => { root.innerHTML = `<div class="bx-empty-big" style="margin:40px auto;max-width:560px"><b>${t}</b>${s || ''}</div>`; };
    if (!key) return fail('الرابط غير صحيح', 'افتح الرابط كاملًا كما وصلك من فريق Biosyn Eg.');
    let p, me = null;
    try { await sb.auth.ready; if (sb.user) me = await window.getMe(); p = await sb.rpc('event_program_info', { p_key: key }); } catch (e) { return fail('تعذّر تحميل الصفحة', 'تحقق من اتصالك ثم حدّث الصفحة.'); }
    if (!p) return fail('الرابط غير صحيح', 'افتح الرابط كاملًا كما وصلك من فريق Biosyn Eg.');
    if (!p.open) return fail('انتهت مدة استخراج الشهادات', 'انتهت المدة المتاحة لتسجيل البيانات. إذا أصدرت شهادتك من قبل، فستجدها في <a class="bx-link" href="account.html#certs">حسابك ضمن قسم «شهاداتي»</a>. وللمساعدة راسلنا على contact@biosyneg.com');
    const until = p.closes_at ? new Date(p.closes_at).toLocaleString('ar-EG-u-nu-latn', { weekday: 'long', day: 'numeric', month: 'long', hour: 'numeric', minute: '2-digit', timeZone: 'Africa/Cairo' }) : '';
    const uid = !!(sb.user && me), login = 'login.html?next=' + encodeURIComponent(self);
    root.innerHTML = `<h1>استخرج شهادة إتمام <span class="bs-latin" dir="ltr">${esc(p.title)}</span></h1>
      <p class="bx-hint cl-meta">من ${day(p.starts_at)} إلى ${day(p.ends_at)}، بإجمالي ${esc(p.hours)} ساعة تدريبية.</p>
      <form novalidate class="bx-panel cl-form">
${until ? `<p class="bx-banner" style="display:block;margin:0">الرابط متاح حتى <b>${until}</b> بتوقيت القاهرة.</p>` : ''}
        ${uid ? `<p class="bx-hint" style="margin:0">أنت مسجّل الدخول بحساب <b dir="ltr">${esc(sb.user.email || '')}</b>، وستُضاف الشهادة إليه.</p>`
          : `<p class="bx-hint" style="margin:0">أنشئ حسابك على المنصة لتصدر شهادتك وتُحفظ فيه. لديك حساب بالفعل؟ <a class="bx-link" href="${login}">سجّل الدخول</a></p>`}
        <div class="bx-field"><label for="cl-n">الاسم كما تريده على الشهادة</label><input id="cl-n" class="bx-input" dir="auto" maxlength="60" autocomplete="name" placeholder="Ahmed Mohamed Ali" value="${uid ? esc(me.cert_name || me.full_name || '') : ''}"><small class="bx-hint">يُفضّل بالإنجليزية كما في جواز السفر. راجعه جيدًا، فلا يمكن تغييره بعد إصدار الشهادة.</small></div>
        ${uid ? '' : '<div class="bx-field"><label for="cl-e">البريد الإلكتروني</label><input id="cl-e" class="bx-input" type="email" dir="ltr" maxlength="120" autocomplete="email" placeholder="name@example.com"><small class="bx-hint">سنرسل إليه رسالة تأكيد الحساب ثم الشهادة.</small></div>'}
        <div class="bx-field"><label for="cl-p">رقم الواتساب</label><div class="cl-phone" dir="ltr"><select id="cl-cc" class="bx-input" aria-label="كود الدولة">${window.ccOptions((uid && me.country) || 'EG')}</select><input id="cl-p" class="bx-input" type="tel" dir="ltr" maxlength="22" autocomplete="tel-national" placeholder="01012345678" value="${uid ? esc(me.whatsapp || me.phone || '') : ''}"></div></div>
        ${uid ? '' : `<div class="bx-field"><label for="cl-w">كلمة المرور لحسابك الجديد</label><input id="cl-w" class="bx-input" type="password" dir="ltr" maxlength="72" autocomplete="new-password"><small class="bx-hint">8 أحرف على الأقل.</small></div>
        <label class="cl-ok"><input type="checkbox" id="cl-c"><span>أوافق على <a class="bx-link" href="terms.html" target="_blank">الشروط والأحكام</a> و<a class="bx-link" href="privacy.html" target="_blank">سياسة الخصوصية</a>.</span></label>`}
        <div class="bx-formmsg" aria-live="polite"></div>
        <button class="bs-btn bs-btn-primary" type="submit">${uid ? 'إصدار الشهادة' : 'إنشاء الحساب وإصدار الشهادة'}</button>
      </form>`;
    const f = root.querySelector('form'), q = (s) => f.querySelector(s), n = q('#cl-n'), msg = q('.bx-formmsg');

    // email sign-ups finish from the confirmation message; the certificate is then issued by itself
    const sent = (email) => {
      root.innerHTML = `<div class="bx-panel" role="status" style="max-width:560px;margin:24px auto;text-align:center">
        <h1 tabindex="-1" style="font-size:26px">بقيت خطوة واحدة: أكّد بريدك الإلكتروني</h1>
        <p>أرسلنا رسالة تأكيد إلى <b dir="ltr" style="display:inline-block;max-width:100%;overflow-wrap:anywhere">${esc(email)}</b>. افتحها واضغط زر «تأكيد الحساب»، وستصدر شهادتك تلقائيًا.</p>
        <p class="bx-hint">ستصلك الشهادة في رسالة أخرى، وستجدها أيضًا في حسابك ضمن قسم «شهاداتي». إذا لم تصلك رسالة التأكيد خلال دقائق، فراجع مجلد Spam.</p>
        <div class="bx-btnrow" style="justify-content:center"><a class="bs-btn bs-btn-primary" href="login.html?next=account.html%23certs">تسجيل الدخول</a><button type="button" class="bs-btn bs-btn-secondary">إعادة إرسال الرسالة</button></div>
        <div class="bx-formmsg" aria-live="polite"></div></div>`;
      window.scrollTo({ top: 0 }); root.querySelector('h1').focus({ preventScroll: true });
      const b = root.querySelector('button'), m = root.querySelector('.bx-formmsg');
      b.onclick = async () => { b.disabled = true; try { await sb.auth.resend(email); m.className = 'bx-formmsg ok'; m.textContent = 'أُرسلت الرسالة مرة أخرى.'; } catch (e) { m.className = 'bx-formmsg err'; m.textContent = errText(e); } setTimeout(() => (b.disabled = false), 60000); };
    };

    f.addEventListener('input', () => { msg.textContent = ''; });
    f.onsubmit = async (e) => {
      e.preventDefault();
      const name = n.value.trim().replace(/\s+/g, ' '), b = q('[type=submit]'), iso = q('#cl-cc').value;
      const phone = window.normPhone(iso, q('#cl-p').value.replace(/[٠-٩]/g, (d) => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
      const bad = (t, el) => { msg.className = 'bx-formmsg err'; msg.textContent = t; if (el) q(el).focus(); };
      if (!/\S\s+\S/.test(name) || name.length < 5 || /[<>{}0-9@/]/.test(name)) return bad(ERR['bad name'], '#cl-n');
      const email = uid ? '' : q('#cl-e').value.trim(), pass = uid ? '' : q('#cl-w').value;
      if (!uid && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return bad(ERR['bad email'], '#cl-e');
      if (!phone) return bad(ERR['bad phone'], '#cl-p');
      if (!uid && pass.length < 8) return bad('كلمة المرور يجب ألا تقل عن 8 أحرف.', '#cl-w');
      if (!uid && !q('#cl-c').checked) return bad('يرجى الموافقة على الشروط للمتابعة.', '#cl-c');
      b.disabled = true; msg.className = 'bx-formmsg'; msg.textContent = uid ? 'جارٍ إصدار الشهادة…' : 'جارٍ إنشاء الحساب…';
      try {
        if (!uid) {
          let ref = null; try { ref = localStorage.getItem('biosyn.ref'); } catch {}
          const r = await sb.auth.signUp(email, pass, name, { phone, whatsapp: phone, country: iso, cert_key: key, cert_name: name, ...(ref ? { ref } : {}) });
          // Supabase answers a sign-up for an existing address with an empty identities list
          if (r && !r.access_token && Array.isArray(r.identities) && !r.identities.length) throw new Error('already registered');
          window.track && track('sign_up', { account_type: 'student' });
          if (!r.access_token) return sent(email);
        }
        const c = await sb.rpc('event_certificate_claim', { p_key: key, p_name: name, p_phone: phone });
        location.href = 'certificate.html?c=' + encodeURIComponent(c.code) + (c.state === 'new' ? '&new=1' : ''); return;
      } catch (x) {
        bad(errText(x));
        if (/already registered|login required/i.test(x.message)) msg.insertAdjacentHTML('beforeend', ` <a class="bx-link" href="${login}">تسجيل الدخول</a>`);
      }
      b.disabled = false;
    };
  }
  window.BiosynPages = window.BiosynPages || {};
  window.BiosynPages.claim = page;
})();
