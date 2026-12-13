/* demo-video.html?t=<token>: an instructor who applied before the video field existed uploads their
   3-minute teaching demo from the emailed link, without signing in. The token is checked by bunny-upload,
   the file goes straight to Bunny Stream over TUS, and confirm_invite_demo attaches it to their original
   request so it shows up in the admin request view next to the CV. */
(function () {
  'use strict';
  const $ = (s) => document.querySelector(s);
  const MAX_SECONDS = 185, MAX_BYTES = 1024 * 1024 * 1024;
  const tok = new URLSearchParams(location.search).get('t') || '';
  const fmtDur = (t) => `${Math.floor(t / 60)}:${String(Math.round(t % 60)).padStart(2, '0')}`;
  const fmtSize = (b) => (b >= 1073741824 ? (b / 1073741824).toFixed(1) + ' جيجا' : Math.max(1, Math.round(b / 1048576)) + ' ميجا');
  const say = (t, k) => { const m = $('#dv-msg'); m.className = 'bx-formmsg' + (k ? ' ' + k : ''); m.textContent = t; };
  const done = (t) => { $('#dv-form').innerHTML = `<p class="bx-formmsg ok" style="font-size:16px">${t}</p>`; };

  const probe = (f) => new Promise((res) => {
    const v = document.createElement('video'), u = URL.createObjectURL(f); let end = false;
    const fin = (d) => { if (end) return; end = true; URL.revokeObjectURL(u); res(d); };
    v.preload = 'metadata'; v.onloadedmetadata = () => fin(Number.isFinite(v.duration) ? v.duration : null); v.onerror = () => fin(null);
    v.src = u; setTimeout(() => fin(null), 8000);
  });
  let tusP = null;
  const loadTus = () => window.tus ? Promise.resolve() : (tusP = tusP || new Promise((ok, no) => {
    const s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/tus-js-client@4.1.0/dist/tus.min.js';
    s.onload = ok; s.onerror = () => { tusP = null; no(new Error('تعذّر تحميل أداة الرفع، حدّث الصفحة وحاول تاني.')); }; document.head.appendChild(s);
  }));

  async function start() {
    const form = $('#dv-form'), fi = $('#dv-file'), btn = $('#dv-btn');
    let info;
    try { info = await sb.fn('bunny-upload', { action: 'invite_info', token: tok }); }
    catch { form.hidden = true; say(''); $('#dv-hi').textContent = 'الرابط ده مش صالح. افتح الرابط من الإيميل اللي وصلك من Biosyn بالظبط، أو راسلنا على contact@biosyneg.com.'; return; }
    const first = String(info.name || '').trim().split(/\s+/)[0];
    if (first) $('h1').textContent = `أهلًا ${first}، ارفع فيديو الشرح`;
    if (info.uploaded) say('وصلنا فيديو منك قبل كده ✓ لو عايز تبدّله ارفع فيديو جديد وهيحل محله.', 'ok');

    fi.onchange = async () => {
      const f = fi.files[0]; if (!f) return; say('');
      if (f.size > MAX_BYTES) return say(`الفيديو حجمه ${fmtSize(f.size)} والحد الأقصى 1 جيجا. صوّره بجودة 1080p أو أقل.`, 'err');
      const d = await probe(f);
      if (d && d > MAX_SECONDS) say(`الفيديو مدته ${fmtDur(d)} والحد الأقصى 3 دقائق. قصّه وارفعه تاني.`, 'err');
      else say(`${f.name} · ${fmtSize(f.size)}${d ? ' · ' + fmtDur(d) : ''}`);
    };

    form.addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const f = fi.files[0];
      if (!f) return say('اختار ملف الفيديو الأول.', 'err');
      if (!/^video\//.test(f.type) && !/\.(mp4|mov|m4v|webm|mkv|avi)$/i.test(f.name)) return say('اختار ملف فيديو (MP4 أو MOV).', 'err');
      if (f.size > MAX_BYTES) return say(`الفيديو حجمه ${fmtSize(f.size)} والحد الأقصى 1 جيجا.`, 'err');
      const d = await probe(f);
      if (d && d > MAX_SECONDS) return say(`الفيديو مدته ${fmtDur(d)} والحد الأقصى 3 دقائق. قصّه وارفعه تاني.`, 'err');
      btn.disabled = true; fi.disabled = true; say('جارٍ تجهيز الرفع…');
      try {
        await loadTus();
        let a;
        try { a = await sb.fn('bunny-upload', { action: 'create_invite_demo', token: tok }); }
        catch (x) { throw new Error(/too many/i.test(x.message) ? 'وصلت للحد اليومي لمحاولات الرفع، حاول بكرة.' : 'تعذّر تجهيز الرفع، حاول مرة تانية بعد شوية.'); }
        const bar = $('#dv-prog'); bar.hidden = false;
        await new Promise((ok, no) => {
          const up = new window.tus.Upload(f, {
            endpoint: a.endpoint, retryDelays: [0, 3000, 5000, 10000, 20000, 60000], chunkSize: 50 * 1024 * 1024,
            headers: { AuthorizationSignature: a.signature, AuthorizationExpire: String(a.expire), VideoId: a.video_id, LibraryId: String(a.library_id) },
            metadata: { filetype: f.type || 'video/mp4', title: 'Instructor demo' },
            onError: () => no(new Error('الرفع وقف، اتأكد من النت واضغط «ارفع الفيديو» تاني.')),
            onProgress: (s, t) => { const p = Math.floor((s / t) * 100); bar.firstElementChild.style.width = p + '%'; say(`جارٍ الرفع… ${p}% (${fmtSize(s)} من ${fmtSize(t)})، متقفلش الصفحة.`); },
            onSuccess: ok,
          });
          up.start();
        });
        await sb.fn('bunny-upload', { action: 'confirm_invite_demo', token: tok, ref: a.library_id + '/' + a.video_id });
        done('تم رفع الفيديو ✓ شكرًا لك، وصل لفريق Biosyn مع طلبك وهنتواصل معاك قريب.');
      } catch (x) {
        btn.disabled = false; fi.disabled = false; say(x.message || 'حصلت مشكلة، حاول مرة تانية.', 'err');
      }
    });
  }
  if (window.sb) start(); else document.addEventListener('DOMContentLoaded', start);
})();
