/* One uploader for the instructor demo video (sign-up page and the e-mailed link).
   Small pieces, many patient retries, and it picks up where it stopped: after a dropped connection, and after the page is reopened
   with the same file. DemoUpload.slot() finds or asks for the place on Bunny, DemoUpload.send() sends the file. */
(function () {
  'use strict';
  const PIECE = 5 * 1024 * 1024, KEY = 'biosyn.demoUp';
  const MAX_SECONDS = 185, MAX_BYTES = 1024 * 1024 * 1024;
  const fp = (f) => [f.name, f.size, f.lastModified].join('|');
  const read = () => { try { return JSON.parse(localStorage.getItem(KEY) || '{}'); } catch { return {}; } };
  const write = (o) => { try { localStorage.setItem(KEY, JSON.stringify(o)); } catch {} };
  const fmtSize = (b) => (b >= 1073741824 ? (b / 1073741824).toFixed(1) + ' جيجابايت' : Math.max(1, Math.round(b / 1048576)) + ' ميجابايت');
  const fmtDur = (t) => `${Math.floor(t / 60)}:${String(Math.round(t % 60)).padStart(2, '0')}`;
  const probe = (f) => new Promise((res) => {
    const v = document.createElement('video'), u = URL.createObjectURL(f); let end = false;
    const fin = (d) => { if (end) return; end = true; URL.revokeObjectURL(u); res(d); };
    v.preload = 'metadata'; v.onloadedmetadata = () => fin(Number.isFinite(v.duration) ? v.duration : null); v.onerror = () => fin(null);
    v.src = u; setTimeout(() => fin(null), 8000);
  });
  // '' when the file is fine, otherwise what to tell the person
  async function check(f) {
    if (!/^video\//.test(f.type) && !/\.(mp4|mov|m4v|webm|mkv|avi)$/i.test(f.name)) return 'اختر ملف فيديو بصيغة MP4 أو MOV.';
    if (f.size > MAX_BYTES) return `حجم الفيديو ${fmtSize(f.size)}، والحد الأقصى 1 جيجابايت. صوّره بجودة أقل.`;
    const d = await probe(f);
    return d && d > MAX_SECONDS ? `مدة الفيديو ${fmtDur(d)}، والحد الأقصى 3 دقائق. اختصره ثم اختره مرة أخرى.` : '';
  }
  let tusP = null;
  const loadTus = () => window.tus ? Promise.resolve() : (tusP = tusP || new Promise((ok, no) => {
    const s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/tus-js-client@4.1.0/dist/tus.min.js';
    s.onload = ok; s.onerror = () => { tusP = null; no(new Error('تعذّر تحميل أداة الرفع. تأكد من اتصالك بالإنترنت وحاول مرة أخرى.')); }; document.head.appendChild(s);
  }));
  // the same file in the same place continues on the same Bunny video instead of starting a new one
  async function slot(scope, f, ask) {
    const all = read(), o = all[scope];
    if (o && o.fp === fp(f) && o.slot && o.slot.expire * 1000 > Date.now() + 3600e3) return o.slot;
    let s;
    try { s = await ask(); }
    catch (x) { throw new Error(/too many/i.test(x.message) ? 'بلغت الحد اليومي لمحاولات الرفع. حاول غدًا.' : /not configured/i.test(x.message) ? 'رفع الفيديو متوقف مؤقتًا. حاول بعد قليل.' : 'تعذّر تجهيز الرفع. حاول مرة أخرى.'); }
    all[scope] = { fp: fp(f), slot: s }; write(all);
    return s;
  }
  const forget = (scope) => { const all = read(); delete all[scope]; write(all); };
  const ref = (s) => s.library_id + '/' + s.video_id;
  const eta = (sec) => sec < 60 ? 'أقل من دقيقة' : sec < 3600 ? 'حوالي ' + Math.ceil(sec / 60) + ' دقيقة' : 'حوالي ' + (sec / 3600).toFixed(1) + ' ساعة';

  // resolves when every byte has arrived; rejects only after minutes of failed retries (call it again to continue)
  async function send(f, s, onState) {
    await loadTus();
    let lock = null; try { lock = navigator.wakeLock && await navigator.wakeLock.request('screen'); } catch {}
    const warn = (e) => { e.preventDefault(); e.returnValue = ''; };
    window.addEventListener('beforeunload', warn);
    let t0 = 0, b0 = 0;
    try {
      await new Promise((ok, no) => {
        const up = new window.tus.Upload(f, {
          endpoint: s.endpoint, chunkSize: PIECE, retryDelays: [0, 2000, 5000, 10000, 20000, 30000, 60000, 60000, 60000, 60000],
          headers: { AuthorizationSignature: s.signature, AuthorizationExpire: String(s.expire), VideoId: s.video_id, LibraryId: String(s.library_id) },
          metadata: { filetype: f.type || 'video/mp4', title: s.title || 'Instructor demo' },
          fingerprint: () => Promise.resolve('biosyn-demo-' + s.video_id), removeFingerprintOnSuccess: true,
          // the library gives up at once while the phone is offline; wait and try again instead
          onShouldRetry: (e) => { const c = e.originalResponse ? e.originalResponse.getStatus() : 0; if (onState) onState({ waiting: true }); return !c || c >= 500 || c === 409 || c === 423 || c === 429; },
          onError: () => no(new Error('توقف الرفع بسبب انقطاع الاتصال. ما رُفع محفوظ، اضغط الزر ليكمل من حيث توقف.')),
          onProgress: (b, t) => {
            const now = Date.now(); if (!t0) { t0 = now; b0 = b; }
            const v = now - t0 > 4000 && b > b0 ? (b - b0) / ((now - t0) / 1000) : 0;
            if (onState) onState({ pct: Math.floor((b / t) * 100), text: `${fmtSize(b)} من ${fmtSize(t)}${v ? ' · يتبقى ' + eta((t - b) / v) : ''}` });
          },
          onSuccess: ok,
        });
        up.findPreviousUploads().then((p) => { if (p.length) up.resumeFromPreviousUpload(p[0]); up.start(); }, () => up.start());
      });
    } finally { window.removeEventListener('beforeunload', warn); try { lock && lock.release(); } catch {} }
  }
  window.DemoUpload = { check, slot, send, forget, ref, fmtSize };
})();
