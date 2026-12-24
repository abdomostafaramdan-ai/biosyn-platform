/* claim.html?k=KEY — a participant of a finished programme types name, email and WhatsApp and gets the certificate (no account).
   Always calls the public API with the publishable key, never with a stored (possibly expired) session. */
(function () {
  'use strict';
  const C = window.BIOSYN, key = (new URLSearchParams(location.search).get('k') || '').trim();
  const rpc = async (name, args) => {
    const r = await fetch(`${C.SUPABASE_URL}/rest/v1/rpc/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: C.SUPABASE_KEY, Authorization: 'Bearer ' + C.SUPABASE_KEY }, body: JSON.stringify(args) });
    const d = await r.json().catch(() => null);
    if (!r.ok) throw new Error((d && d.message) || 'request failed');
    return d;
  };
  const ERR = {
    'bad name': 'اكتب اسمك بالكامل (اسمين على الأقل، وبدون أرقام أو رموز).', 'bad email': 'البريد الإلكتروني غير صحيح.', 'bad phone': 'رقم الواتساب غير صحيح. اكتبه كاملًا، ومع كود الدولة إذا كان من خارج مصر.',
    'invalid link': 'هذا الرابط غير صحيح.', 'registration closed': 'انتهى تسجيل بيانات الشهادات لهذا البرنامج. تواصل معنا للمساعدة.', 'certificate revoked': 'هذه الشهادة موقوفة. تواصل معنا للمساعدة.', 'too many requests': 'محاولات كثيرة من نفس الشبكة. حاول مرة أخرى غدًا أو تواصل معنا.',
  };
  const errText = (e) => ERR[Object.keys(ERR).find((k) => String(e.message).includes(k))] || 'تعذّر إتمام العملية. تحقق من اتصالك وحاول مرة أخرى.';
  const day = (v) => new Date(v).toLocaleDateString('ar-EG-u-nu-latn', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });

  async function page() {
    const root = document.querySelector('[data-claim]');
    const fail = (t, s) => { root.innerHTML = `<div class="bx-empty-big" style="margin:40px auto;max-width:560px"><b>${t}</b>${s || ''}</div>`; };
    let p;
    try { p = key ? await rpc('event_program_info', { p_key: key }) : null; } catch (e) { return fail('تعذّر تحميل الصفحة', 'تحقق من اتصالك ثم حدّث الصفحة.'); }
    if (!p) return fail('الرابط غير صحيح', 'افتح الرابط كاملًا كما وصلك من فريق Biosyn Eg.');
    root.innerHTML = `<h1>استخرج شهادة إتمام <span class="bs-latin" dir="ltr">${esc(p.title)}</span></h1>
      <p class="bx-hint cl-meta">من ${day(p.starts_at)} إلى ${day(p.ends_at)}، بإجمالي ${esc(p.hours)} ساعة تدريبية.</p>
      <div class="cl-grid"><form novalidate class="bx-panel">
        ${p.open ? '' : '<div class="bx-banner" style="display:block">تسجيل الشهادات الجديدة مغلق حاليًا. إذا استخرجت شهادتك من قبل، اكتب نفس بياناتك لفتحها.</div>'}
        <div class="bx-field"><label for="cl-n">الاسم كما تريده على الشهادة</label><input id="cl-n" class="bx-input" dir="auto" maxlength="60" autocomplete="name" placeholder="Ahmed Mohamed Ali"><small class="bx-hint">يُفضّل بالإنجليزية كما في جواز السفر. راجعه جيدًا، فلا يمكن تغييره بعد إصدار الشهادة.</small></div>
        <div class="bx-field"><label for="cl-e">البريد الإلكتروني</label><input id="cl-e" class="bx-input" type="email" dir="ltr" maxlength="120" autocomplete="email" placeholder="name@example.com"><small class="bx-hint">ستصلك الشهادة عليه أيضًا.</small></div>
        <div class="bx-field"><label for="cl-p">رقم الواتساب</label><input id="cl-p" class="bx-input" type="tel" dir="ltr" maxlength="22" autocomplete="tel" placeholder="01012345678"></div>
        <div class="bx-formmsg" aria-live="polite"></div>
        <button class="bs-btn bs-btn-primary" type="submit">إصدار الشهادة</button>
      </form><div class="cl-prev"><div class="cx-stage" data-stage></div><p class="bx-hint">معاينة. يظهر رقم الشهادة ورمز QR للتحقق بعد الإصدار.</p></div></div>`;
    const f = root.querySelector('form'), n = f.querySelector('#cl-n'), msg = f.querySelector('.bx-formmsg'), stage = root.querySelector('[data-stage]');

    // live preview on the platform's own certificate template (kept in one place: certificate.html)
    try {
      const doc = new DOMParser().parseFromString(await (await fetch('certificate.html')).text(), 'text/html');
      document.body.appendChild(document.importNode(doc.getElementById('cx-tpl'), true));
      const draw = () => window.BiosynCert.render(stage, { name: n.value.trim().replace(/\s+/g, ' '), course: p.title, kind: p.kind, issued_at: p.issued_at, starts_at: p.starts_at, ends_at: p.ends_at, hours: p.hours, code: '— — — —' }, null);
      let t; n.addEventListener('input', () => { clearTimeout(t); t = setTimeout(draw, 150); });
      addEventListener('resize', () => window.BiosynCert.fit(stage)); draw();
    } catch (e) { root.querySelector('.cl-prev').hidden = true; }

    f.addEventListener('input', () => { msg.textContent = ''; });
    f.onsubmit = async (e) => {
      e.preventDefault();
      const name = n.value.trim(), email = f.querySelector('#cl-e').value.trim(), phone = f.querySelector('#cl-p').value.trim(), b = f.querySelector('[type=submit]');
      const say = (t, k) => { msg.className = 'bx-formmsg ' + (k || 'err'); msg.textContent = t; };
      if (!/\S\s+\S/.test(name) || name.length < 5) { say(ERR['bad name']); n.focus(); return; }
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) { say(ERR['bad email']); f.querySelector('#cl-e').focus(); return; }
      if (phone.replace(/[^0-9٠-٩]/g, '').length < 8) { say(ERR['bad phone']); f.querySelector('#cl-p').focus(); return; }
      b.disabled = true; say('جارٍ إصدار الشهادة…', '');
      try {
        const r = await rpc('event_certificate_claim', { p_key: key, p_name: name, p_email: email, p_phone: phone });
        if (r.code) { location.href = 'certificate.html?c=' + encodeURIComponent(r.code) + (r.state === 'new' ? '&new=1' : ''); return; }
        say('صدرت شهادة بهذا البريد من قبل برقم واتساب مختلف. أرسلنا رابطها إلى نفس البريد، فراجع صندوق الوارد ومجلد Spam.', 'ok');
      } catch (x) { say(errText(x)); }
      b.disabled = false;
    };
  }
  window.BiosynPages = window.BiosynPages || {};
  window.BiosynPages.claim = page;
})();
