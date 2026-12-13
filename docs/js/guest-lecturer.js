/* "Teach with us" → guest lecturer track.
   A short form plus one demo video of at most three minutes, so the team can judge how the
   person teaches before inviting them. One row per person in guest_applications; the video
   goes straight from the browser to Bunny Stream (TUS) with a short-lived signature from the
   bunny-upload Edge Function, exactly as the recorded-course wizard does. */
(function () {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const esc = window.esc || ((s) => String(s ?? ''));
  const err = (e) => (window.arErr ? window.arErr(e) : e.message);

  const MAX_SECONDS = 185;                      // three minutes, plus a few seconds of grace
  const MAX_BYTES = 1024 * 1024 * 1024;         // 1 GB is already generous for three minutes
  const AUDIENCE = ['طلاب فقط', 'باحثون فقط', 'طلاب وباحثون', 'أعضاء هيئة التدريس فقط', 'مهنيون فقط', 'طلاب وباحثون وأعضاء هيئة تدريس ومهنيون'];
  const fmtSize = (b) => (b >= 1073741824 ? (b / 1073741824).toFixed(1) + ' GB' : Math.max(1, Math.round(b / 1048576)) + ' MB');
  const fmtDur = (s) => `${Math.floor(s / 60)}:${String(Math.round(s % 60)).padStart(2, '0')}`;

  let root, G = null, ready = false, uploading = null;
  let tusLoading = null;
  const loadTus = () => window.tus ? Promise.resolve() : (tusLoading = tusLoading || new Promise((res, rej) => {
    const s = document.createElement('script');
    s.src = 'https://cdn.jsdelivr.net/npm/tus-js-client@4.1.0/dist/tus.min.js';
    s.onload = res; s.onerror = () => rej(new Error('تعذّر تحميل أداة الرفع، حاول مرة أخرى.'));
    document.head.appendChild(s);
  }));

  const say = (t, k) => { const m = $('.bx-formmsg', root); if (m) { m.className = 'bx-formmsg' + (k ? ' ' + k : ''); m.textContent = t; } };

  // Reads the duration in the browser before anything is uploaded, so an over-long take is
  // caught here rather than after a long upload.
  function probe(file) {
    return new Promise((res) => {
      const v = document.createElement('video'), url = URL.createObjectURL(file);
      const done = (d) => { URL.revokeObjectURL(url); res(d); };
      v.preload = 'metadata';
      v.onloadedmetadata = () => done(Number.isFinite(v.duration) ? v.duration : null);
      v.onerror = () => done(null);
      v.src = url;
      setTimeout(() => done(null), 8000); // some containers never report; let the upload proceed
    });
  }

  async function load() {
    const rows = await sb.get('guest_applications', { select: '*', user_id: 'eq.' + sb.user.id, limit: 1 });
    G = rows[0] || null;
  }

  const facultyOptions = () => {
    const F = window.FACULTIES || window.faculties || [];
    const list = Array.isArray(F) ? F : Object.values(F || {});
    return list.map((f) => {
      const v = f && (f.key || f.slug || f.id || f.value || f);
      const n = f && (f.name_ar || f.name || f.label || f.title || f);
      return `<option value="${esc(v)}">${esc(n)}</option>`;
    }).join('');
  };

  function videoState() {
    if (uploading) return '<span class="bx-st bx-st-info">جارٍ الرفع…</span>';
    if (G && G.uploaded) return `<span class="bx-st bx-st-ok">✓ تم الرفع${G.duration_seconds ? ' · ' + fmtDur(G.duration_seconds) : ''}${G.file_name ? ' · ' + esc(G.file_name) : ''}</span>`;
    if (G && G.video_url) return '<span class="bx-st bx-st-ok">✓ رابط محفوظ</span>';
    return '<span class="bx-st">لم يُرفع بعد</span>';
  }

  function drawForm() {
    const g = G || {};
    root.innerHTML = `<form class="bx-form" id="gl-form" novalidate style="gap:20px">
      <div class="bx-form-grid">
        <div class="bx-field"><label for="g-n">الاسم الكامل *</label><input id="g-n" class="bx-input" type="text" value="${esc(g.full_name || '')}" placeholder="الاسم الكامل"></div>
        <div class="bx-field"><label for="g-e">البريد الإلكتروني *</label><input id="g-e" class="bx-input" type="email" dir="ltr" value="${esc(g.email || (sb.user && sb.user.email) || '')}" placeholder="name@example.com"></div>
        <div class="bx-field"><label for="g-p">رقم الهاتف</label><input id="g-p" class="bx-input" type="tel" dir="ltr" value="${esc(g.phone || '')}" placeholder="01xxxxxxxxx"></div>
        <div class="bx-field"><label for="g-af">الجهة أو المسمى الوظيفي</label><input id="g-af" class="bx-input" type="text" value="${esc(g.affiliation || '')}" placeholder="مثال: معيد بقسم الكيمياء الحيوية"></div>
        <div class="bx-field"><label for="g-f">الكلية</label><select id="g-f" class="bx-select"><option value="">اختر الكلية</option>${facultyOptions()}</select></div>
        <div class="bx-field"><label for="g-s">التخصص *</label><input id="g-s" class="bx-input" type="text" value="${esc(g.specialty || '')}" placeholder="مثال: المناعة"></div>
        <div class="bx-field bx-wide"><label for="g-t">الموضوع الذي ستشرحه في الفيديو *</label><input id="g-t" class="bx-input" type="text" value="${esc(g.topic || '')}" placeholder="مثال: كيف يعمل تفاعل PCR"></div>
        <div class="bx-field"><label for="g-a">الجمهور المستهدف</label><select id="g-a" class="bx-select"><option value="">اختر الفئة</option>${AUDIENCE.map((a) => `<option${g.audience === a ? ' selected' : ''}>${a}</option>`).join('')}</select></div>
        <div class="bx-field bx-wide"><label for="g-m">نبذة قصيرة عنك وعن الموضوع</label><textarea id="g-m" class="bx-textarea" placeholder="سطرين عن خبرتك وعن الزاوية التي ستشرح بها الموضوع.">${esc(g.topic_note || '')}</textarea></div>
      </div>

      <div class="bx-field bx-wide">
        <label>فيديو الشرح (٣ دقائق كحد أقصى) *</label>
        <div class="bx-wzvid">
          <div class="bx-wzvid-top"><b class="bx-wzvid-t">فيديو تعريفي تشرح فيه الموضوع</b><span data-state>${videoState()}</span></div>
          ${ready ? `<div class="bx-wzvid-act"><label class="bs-btn bs-btn-ghost bs-btn-sm bx-filebtn">${g.uploaded ? 'استبدال الفيديو' : 'اختر فيديو'}<input type="file" accept="video/*" data-file hidden></label><div class="bx-prog" hidden><i></i></div><small class="bx-hint" data-pct></small></div>` : ''}
          <details class="bx-wzlink"${!ready && !g.video_url ? ' open' : ''}><summary class="bx-hint">${ready ? 'أو ضع رابطًا بدلًا من الرفع' : 'رابط الفيديو'}</summary>
            <div class="bx-btnrow"><input class="bx-input" dir="ltr" data-url value="${esc(g.video_url || '')}" placeholder="https://drive.google.com/…"><button type="button" class="bs-btn bs-btn-ghost bs-btn-sm" data-saveurl>حفظ</button></div>
          </details>
        </div>
        <small class="bx-hint">صوّر بالموبايل أو سجّل شاشتك — المهم أن نسمع شرحك بوضوح. لا يُنشر الفيديو على المنصة، ويُستخدم لتقييم أسلوب الشرح فقط.</small>
      </div>

      <div class="bx-formmsg" aria-live="polite"></div>
      <div class="bx-formfoot">
        <label class="bx-check"><input type="checkbox" id="g-ok"> أوافق على مراجعة الفيديو وبياناتي والتواصل معي بشأن النتيجة.</label>
        <div class="bx-btnrow">
          <button type="button" class="bs-btn bs-btn-ghost bs-btn-lg" id="g-save">حفظ كمسودة</button>
          <button type="submit" class="bs-btn bs-btn-primary bs-btn-lg">إرسال الطلب</button>
        </div>
      </div>
    </form>`;
    if (g.faculty) { const sel = $('#g-f', root); if (sel) sel.value = g.faculty; }
    wire();
  }

  const read = () => ({
    full_name: $('#g-n', root).value.trim(),
    email: $('#g-e', root).value.trim(),
    phone: $('#g-p', root).value.trim() || null,
    affiliation: $('#g-af', root).value.trim() || null,
    faculty: $('#g-f', root).value || null,
    specialty: $('#g-s', root).value.trim() || null,
    topic: $('#g-t', root).value.trim(),
    audience: $('#g-a', root).value || null,
    topic_note: $('#g-m', root).value.trim() || null,
  });

  function missing(row) {
    if (!row.full_name) return 'اكتب اسمك.';
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(row.email)) return 'اكتب بريدًا إلكترونيًا صحيحًا.';
    if (!row.specialty) return 'اكتب تخصصك.';
    if (!row.topic) return 'اكتب الموضوع الذي ستشرحه.';
    return '';
  }

  // The row must exist before a video can be attached to it, so saving comes first.
  async function ensureRow() {
    const row = read();
    const bad = missing(row);
    if (bad) throw new Error(bad);
    if (G) { const r = await sb.update('guest_applications', { id: 'eq.' + G.id }, row); G = (r && r[0]) || { ...G, ...row }; }
    else { const r = await sb.insert('guest_applications', { ...row, user_id: sb.user.id, source: new URLSearchParams(location.search).get('src') || null }); G = r[0]; }
    return G;
  }

  function wire() {
    const box = $('.bx-wzvid', root), st = $('[data-state]', box), fi = $('[data-file]', box);
    const pr = $('.bx-prog', box), pct = $('[data-pct]', box);

    if (fi) fi.onchange = async () => {
      const f = fi.files[0]; if (!f) return;
      if (!/^video\//.test(f.type) && !/\.(mp4|mov|mkv|webm|avi|m4v)$/i.test(f.name)) return say('اختر ملف فيديو.', 'err');
      if (f.size > MAX_BYTES) return say('حجم الفيديو أكبر من 1 جيجابايت. صوّر بجودة أقل أو اقصر.', 'err');
      say('');
      const dur = await probe(f);
      if (dur && dur > MAX_SECONDS) return say(`الفيديو ${fmtDur(dur)} والحد الأقصى ٣ دقائق. اقتطع منه وأعد المحاولة.`, 'err');

      try { await ensureRow(); } catch (x) { return say(x.message, 'err'); }

      fi.disabled = true; pr.hidden = false; pct.textContent = 'جارٍ تجهيز الرفع…';
      uploading = true; st.innerHTML = videoState();
      try {
        await loadTus();
        const a = await sb.fn('bunny-upload', { action: 'create_audition' });
        await new Promise((res, rej) => {
          const up = new window.tus.Upload(f, {
            endpoint: a.endpoint, retryDelays: [0, 3000, 5000, 10000, 20000, 60000], chunkSize: 50 * 1024 * 1024,
            headers: { AuthorizationSignature: a.signature, AuthorizationExpire: String(a.expire), VideoId: a.video_id, LibraryId: String(a.library_id) },
            metadata: { filetype: f.type || 'video/mp4', title: G.topic || 'Audition' },
            onError: rej,
            onProgress: (sent, total) => { const p = Math.floor((sent / total) * 100); $('i', pr).style.width = p + '%'; pct.textContent = `${p}% · ${fmtSize(sent)} من ${fmtSize(total)}`; },
            onSuccess: res,
          });
          up.start();
        });
        uploading = null;
        const patch = { uploaded: true, file_name: f.name.slice(0, 200), size_bytes: f.size, duration_seconds: dur ? Math.round(dur) : null };
        await sb.update('guest_applications', { id: 'eq.' + G.id }, patch);
        Object.assign(G, patch);
        pct.textContent = 'تم الرفع ✓';
      } catch (x) {
        uploading = null;
        pct.textContent = ''; pr.hidden = true;
        say(/not configured/.test(x.message || '') ? 'رفع الفيديو غير متاح الآن، ضع رابطًا بدلًا من الرفع.' : 'توقف الرفع: ' + (x.message || err(x)) + ' — حاول مرة أخرى.', 'err');
      }
      fi.disabled = false; st.innerHTML = videoState();
    };

    $('[data-saveurl]', box).onclick = async () => {
      const v = $('[data-url]', box).value.trim();
      if (v && !/^https:\/\/\S+$/.test(v)) return say('يجب أن يبدأ الرابط بـ https://', 'err');
      if (v && /(youtube\.com|youtu\.be)\//i.test(v)) return say('لا يمكن نقل روابط YouTube. ارفع الملف أو ضع رابط Google Drive.', 'err');
      try {
        await ensureRow();
        await sb.update('guest_applications', { id: 'eq.' + G.id }, { video_url: v || null });
        G.video_url = v || null; st.innerHTML = videoState(); say('تم حفظ الرابط.', 'ok');
        if (v && ready) {
          say('جارٍ نقل الفيديو إلى المنصة…');
          const r = await sb.fn('bunny-upload', { action: 'import_audition' });
          if (r.video_id) { G.uploaded = true; st.innerHTML = videoState(); say('تم نقل الفيديو ✓', 'ok'); }
          else if (r.queued) say('أُرسل وسيُنقل خلال دقائق.', 'ok');
          else say('حُفظ الرابط، لكن النقل التلقائي لم ينجح. تأكد أن الملف مُشارك "Anyone with the link".', 'err');
        }
      } catch (x) { say(x.message || err(x), 'err'); }
    };

    $('#g-save', root).onclick = async () => {
      try { await ensureRow(); say('تم الحفظ. يمكنك المتابعة لاحقًا من نفس الحساب.', 'ok'); }
      catch (x) { say(x.message || err(x), 'err'); }
    };

    $('#gl-form', root).onsubmit = async (e) => {
      e.preventDefault();
      const b = $('button[type=submit]', root);
      if (uploading) return say('انتظر حتى ينتهي الرفع.', 'err');
      if (!$('#g-ok', root).checked) return say('أكّد موافقتك على المراجعة.', 'err');
      try { await ensureRow(); } catch (x) { return say(x.message, 'err'); }
      if (!G.uploaded && !G.video_url) return say('ارفع فيديو الشرح أو ضع رابطًا له.', 'err');
      b.disabled = true; say('جارٍ الإرسال…');
      try {
        await sb.update('guest_applications', { id: 'eq.' + G.id }, { status: 'submitted' });
        G.status = 'submitted';
        window.track && track('lead', { type: 'guest_lecturer' });
        drawStatus();
      } catch (x) { b.disabled = false; say(err(x), 'err'); }
    };
  }

  function drawStatus() {
    const T = {
      submitted: ['وصل طلبك ✓', 'سيشاهد فريق Biosyn الفيديو ويقيّم أسلوب الشرح، ثم يتواصل معك على بريدك. تقديم الطلب لا يعني القبول.'],
      under_review: ['طلبك قيد المراجعة', 'الفريق يشاهد الفيديو الآن.'],
      accepted: ['تم قبولك كمحاضر ضيف 🎉', 'سيتواصل معك الفريق لترتيب أول محاضرة.'],
      rejected: ['لم يُقبل الطلب هذه المرة', 'شكرًا لوقتك. يمكنك التقديم مرة أخرى بفيديو جديد لاحقًا.'],
    }[G.status] || ['', ''];
    root.innerHTML = `<div class="bx-formcard bx-wzdone"><span class="bx-cat-ic" style="width:52px;height:52px"><svg class="ic" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12l5 5L20 7"/></svg></span>
      <h4>${T[0]}</h4><p class="bx-hint">${T[1]}</p>
      <p class="bx-hint">الموضوع: <b>${esc(G.topic || '')}</b></p>
      ${G.review_note ? `<p class="bx-hint">ملاحظة الفريق: ${esc(G.review_note)}</p>` : ''}</div>`;
  }

  async function init() {
    root = $('#guest-wizard');
    if (!root || !window.sb) return;
    if (new URLSearchParams(location.search).get('track') === 'guest') setTimeout(() => root.closest('section').scrollIntoView({ block: 'start' }), 300);
    if (!sb.user) {
      root.innerHTML = `<div class="bx-formcard bx-wzdone"><h4>سجّل دخولك لتبدأ</h4><p class="bx-hint">يُحفظ طلبك والفيديو في حسابك، فيمكنك إكماله لاحقًا ومن أي جهاز.</p>
        <div class="bx-btnrow"><a class="bs-btn bs-btn-primary" href="login.html?mode=signup&next=teach.html?track=guest">إنشاء حساب</a><a class="bs-btn bs-btn-ghost" href="login.html?next=teach.html?track=guest">تسجيل الدخول</a></div></div>`;
      return;
    }
    root.innerHTML = '<div class="bx-loading">جارٍ التحميل…</div>';
    try {
      const [st] = await Promise.all([sb.fn('bunny-upload', { action: 'status' }).catch(() => ({ ready: false })), load()]);
      ready = !!(st && st.ready);
    } catch (e) { root.innerHTML = `<div class="bx-empty-big"><b>تعذّر التحميل</b>${esc(err(e))}</div>`; return; }
    if (G && G.status !== 'draft') return drawStatus();
    drawForm();
    window.addEventListener('beforeunload', (e) => { if (uploading) { e.preventDefault(); e.returnValue = ''; } });
  }
  if (document.readyState === 'complete') init(); else window.addEventListener('load', init);
})();
