/* demo-video.html?t=<token>: an instructor uploads the 3-minute teaching demo from the e-mailed link, without signing in.
   The token is checked by bunny-upload, the file goes straight to Bunny Stream (js/demo-upload.js?v=ca0fa52c, continues after a dropped connection),
   and confirm_invite_demo attaches it to the original request so it shows up in the admin request view next to the CV. */
(function () {
  'use strict';
  const $ = (s) => document.querySelector(s);
  const tok = new URLSearchParams(location.search).get('t') || '';
  const say = (t, k) => { const m = $('#dv-msg'); m.className = 'bx-formmsg' + (k ? ' ' + k : ''); m.textContent = t; };

  async function start() {
    const form = $('#dv-form'), fi = $('#dv-file'), btn = $('#dv-btn'), U = window.DemoUpload;
    let info;
    try { info = await sb.fn('bunny-upload', { action: 'invite_info', token: tok }); }
    catch { form.hidden = true; $('#dv-hi').textContent = 'هذا الرابط غير صالح. افتح الرابط من الرسالة التي وصلتك من Biosyn Eg، أو راسلنا على contact@biosyneg.com.'; return; }
    const first = String(info.name || '').trim().replace(/^((د|أ|م|dr|prof|eng)\s*\.\s*|(dr|prof|eng)\s+)+/i, '').split(/\s+/)[0];
    if (first) $('h1').textContent = `مرحبًا ${first}، ارفع فيديو الشرح`;
    if (info.uploaded) say('وصلنا فيديو منك من قبل ✓ إذا أردت استبداله، فارفع فيديو جديدًا وسيحل محله.', 'ok');

    fi.onchange = async () => {
      const f = fi.files[0]; if (!f) return; say('');
      const err = await U.check(f); say(err || `${f.name} · ${U.fmtSize(f.size)}`, err ? 'err' : '');
    };
    form.addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const f = fi.files[0];
      if (!f) return say('اختر ملف الفيديو أولًا.', 'err');
      const err = await U.check(f); if (err) return say(err, 'err');
      btn.disabled = true; fi.disabled = true; say('جارٍ تجهيز الرفع…');
      try {
        const scope = 'inv:' + tok, slot = await U.slot(scope, f, () => sb.fn('bunny-upload', { action: 'create_invite_demo', token: tok }));
        const bar = $('#dv-prog'); bar.hidden = false;
        await U.send(f, slot, (x) => {
          if (x.waiting) return say('انقطع الاتصال، نحاول مرة أخرى…');
          bar.firstElementChild.style.width = x.pct + '%'; say(`جارٍ الرفع… ${x.pct}% (${x.text}). لا تغلق الصفحة.`);
        });
        say('نتأكد من وصول الفيديو…');
        try { await sb.fn('bunny-upload', { action: 'confirm_invite_demo', token: tok, ref: U.ref(slot) }); }
        catch { U.forget(scope); throw new Error('لم نتمكن من قراءة ملف الفيديو. احفظه بصيغة MP4 ثم ارفعه مرة أخرى.'); }
        U.forget(scope);
        form.innerHTML = '<p class="bx-formmsg ok" style="font-size:16px">وصلنا الفيديو ✓ شكرًا لك. سنراجع طلبك ونتواصل معك قريبًا.</p>';
      } catch (x) {
        btn.disabled = false; fi.disabled = false; if (/محفوظ/.test(x.message)) btn.textContent = 'أكمل الرفع';
        say(x.message || 'حدثت مشكلة. حاول مرة أخرى.', 'err');
      }
    });
  }
  if (window.sb && window.DemoUpload) start(); else document.addEventListener('DOMContentLoaded', start);
})();
