/* Certificate page: certificate.html?c=CODE — renders the sheet from the public verify_certificate() RPC */
(function () {
  const AR = /[؀-ۿ]/;
  const MON = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  const d = (v) => { const x = new Date(v); return { d: x.getDate(), m: MON[x.getMonth()], y: x.getFullYear() }; };
  const full = (v) => { const x = d(v); return `${x.d}\u00a0${x.m}\u00a0${x.y}`; };
  // "3 March to 3 June 2026" / "3 to 28 June 2026" / "20 December 2025 to 10 January 2026"
  const range = (a, b) => {
    const A = d(a), B = d(b);
    if (A.y !== B.y) return `${full(a)} to ${full(b)}`;
    if (A.m !== B.m) return `${A.d}\u00a0${A.m} to ${B.d}\u00a0${B.m}\u00a0${B.y}`;
    return A.d === B.d ? full(b) : `${A.d} to ${B.d}\u00a0${B.m}\u00a0${B.y}`;
  };
  const hrs = (h) => { const n = Number(h); if (!(n > 0)) return ''; const r = n >= 10 ? Math.round(n) : Math.round(n * 2) / 2; return r + (r === 1 ? ' Hour' : ' Hours'); };

  function lineFor(r) {
    const h = hrs(r.hours);
    if (r.kind === 'interactive') {
      const when = r.starts_at && r.ends_at ? ` held from ${range(r.starts_at, r.ends_at)}` : r.ends_at ? ` completed on ${full(r.ends_at)}` : '';
      return `This candidate has successfully completed a${h ? ' ' + h : ''} Live Online Training${when}, in`;
    }
    return `This candidate has successfully completed the${h ? ' ' + h : ''} Online Course`;
  }

  function loadQR() {
    if (window.QRCode) return Promise.resolve(true);
    return new Promise((res) => { const s = document.createElement('script'); s.src = 'https://cdnjs.cloudflare.com/ajax/libs/qrcodejs/1.0.0/qrcode.min.js'; s.onload = () => res(true); s.onerror = () => res(false); document.head.appendChild(s); });
  }

  // scale the fixed-size sheet to the available width
  function fit(stage) {
    const box = stage.querySelector('.cx-scale'), cert = box && box.querySelector('.cx-cert');
    if (!cert) return;
    const k = Math.min(1, stage.clientWidth / 1123);
    cert.style.transform = `scale(${k})`; box.style.height = 794 * k + 'px'; box.style.width = 1123 * k + 'px';
  }

  function render(stage, r, url) {
    const node = document.getElementById('cx-tpl').content.firstElementChild.cloneNode(true);
    const f = (k) => node.querySelector(`[data-f="${k}"]`);
    const nm = f('name');
    if (r.name) { nm.textContent = r.name; if (AR.test(r.name)) nm.classList.add('ar'); }
    else { nm.textContent = 'Your name here'; nm.classList.add('empty'); }
    f('line').textContent = lineFor(r);
    const co = f('course'); co.textContent = r.course || '';
    if (AR.test(r.course || '')) co.classList.add('ar'); if ((r.course || '').length > 46) co.classList.add('long');
    f('date').textContent = full(r.issued_at);
    f('code').textContent = r.code;
    f('vurl').textContent = 'biosyneg.com/verify';
    if (r.founding) { const by = node.querySelector('.cx-by'); if (by) by.insertAdjacentHTML('beforeend', ' <span class="cx-founder" data-no-i18n>★ Founding Member</span>'); }
    const box = document.createElement('div'); box.className = 'cx-scale'; box.appendChild(node);
    stage.innerHTML = ''; stage.appendChild(box); fit(stage);
    // shrink a long name until it fits on one line
    requestAnimationFrame(() => { let s = parseFloat(getComputedStyle(nm).fontSize); while (nm.scrollWidth > nm.clientWidth + 1 && s > 30) { s -= 2; nm.style.fontSize = s + 'px'; } });
    if (!url) { f('qr').remove(); return; }   // preview before the certificate exists
    loadQR().then((ok) => { const el = f('qr'); if (ok && window.QRCode) new QRCode(el, { text: url, width: 108, height: 108, colorDark: '#2b0b52', correctLevel: QRCode.CorrectLevel.M }); else el.remove(); });
  }

  // A real PDF file (print dialogs are awkward on phones): the sheet on screen is redrawn on canvas from its own measurements
  const img = (src) => new Promise((res) => { const im = new Image(); im.onload = () => res(im); im.onerror = () => res(null); im.src = src; });
  async function pdf(cert, title, vurl) {
    if (!window.jspdf) await new Promise((res, rej) => { const s = document.createElement('script'); s.src = 'https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js'; s.onload = res; s.onerror = rej; document.head.appendChild(s); });
    if (document.fonts && document.fonts.ready) await document.fonts.ready;
    const K = 2.5, base = cert.getBoundingClientRect(), z = base.width / 1123;
    const cv = document.createElement('canvas'); cv.width = 1123 * K; cv.height = 794 * K;
    const c = cv.getContext('2d'); c.scale(K, K); c.fillStyle = '#fff'; c.fillRect(0, 0, 1123, 794);
    const box = (r) => ({ x: (r.left - base.left) / z, y: (r.top - base.top) / z, w: r.width / z, h: r.height / z });
    const contain = (g, im, b) => { const k = Math.min(b.w / im.width, b.h / im.height), w = im.width * k, h = im.height * k; g.drawImage(im, b.x + (b.w - w) / 2, b.y + (b.h - h) / 2, w, h); };

    const art = cert.querySelector('.cx-art').cloneNode(true);
    art.setAttribute('xmlns', 'http://www.w3.org/2000/svg'); art.setAttribute('width', 1123 * K); art.setAttribute('height', 794 * K);
    const [bg, mark] = await Promise.all([img('data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(art))), img('img/biosyn-mark.png?v=6e76ce27')]);
    if (!bg) throw new Error('art');
    c.drawImage(bg, 0, 0, 1123, 794);
    if (mark) { c.globalAlpha = .13; contain(c, mark, box(cert.querySelector('.cx-wm').getBoundingClientRect())); c.globalAlpha = 1; }

    // the seal
    const st = box(cert.querySelector('.cx-stamp').getBoundingClientRect());
    c.save(); c.translate(st.x + st.w / 2, st.y + st.h / 2); c.scale(st.w / 200, st.h / 200); c.strokeStyle = '#3a2a8c'; c.fillStyle = '#fff';
    [[96, 3], [88, 1.2], [60, 1.2]].forEach(([r, w], i) => { c.beginPath(); c.arc(0, 0, r, 0, Math.PI * 2); if (!i) c.fill(); c.lineWidth = w; c.stroke(); });
    c.fillStyle = '#3a2a8c'; c.font = '700 13.5px Montserrat,Arial,sans-serif'; c.textAlign = 'center'; c.textBaseline = 'alphabetic';
    let ang = -Math.PI; for (const ch of cert.querySelector('.cx-stamp textPath').textContent) { const w = c.measureText(ch).width; c.save(); c.rotate(ang + w / 2 / 74 + Math.PI / 2); c.fillText(ch, 0, -74); c.restore(); ang += (w + 2.2) / 74; }
    c.restore();
    if (mark) { const m = box(cert.querySelector('.cx-mark').getBoundingClientRect()), t = document.createElement('canvas'); t.width = m.w * K; t.height = m.h * K; const g = t.getContext('2d'); contain(g, mark, { x: 0, y: 0, w: t.width, h: t.height }); g.globalCompositeOperation = 'source-in'; g.fillStyle = '#3a2a8c'; g.fillRect(0, 0, t.width, t.height); c.drawImage(t, m.x, m.y, m.w, m.h); }

    // lines and boxes, then every text line where the browser placed it
    cert.querySelectorAll('.cx-name,.cx-slot b').forEach((el) => { const b = box(el.getBoundingClientRect()); c.fillStyle = getComputedStyle(el).borderBottomColor; c.fillRect(b.x, b.y + b.h - 2, b.w, 2); });
    cert.querySelectorAll('.cx-founder').forEach((el) => { const b = box(el.getBoundingClientRect()), r = b.h / 2; c.beginPath(); c.arc(b.x + r, b.y + r, r - 1, Math.PI / 2, Math.PI * 1.5); c.arc(b.x + b.w - r, b.y + r, r - 1, -Math.PI / 2, Math.PI / 2); c.closePath(); c.fillStyle = '#fff8e6'; c.fill(); c.strokeStyle = '#c9962b'; c.lineWidth = 1.5; c.stroke(); });
    const tw = document.createTreeWalker(cert.querySelector('.cx-body'), NodeFilter.SHOW_TEXT), rg = document.createRange();
    for (let n; (n = tw.nextNode());) {
      const el = n.parentElement; if (!n.data.trim() || el.closest('svg,.cx-qr')) continue;
      const cs = getComputedStyle(el), sp = parseFloat(cs.letterSpacing) || 0, lines = [];
      for (let i = 0; i < n.data.length; i++) {
        rg.setStart(n, i); rg.setEnd(n, i + 1); const r = rg.getClientRects()[0]; if (!r) continue;
        const b = box(r); let L = lines[lines.length - 1];
        if (!L || Math.abs(L.y - b.y) > b.h / 2) { L = { y: b.y, h: b.h, l: b.x, r: b.x + b.w, t: '' }; lines.push(L); }
        L.t += n.data[i]; L.l = Math.min(L.l, b.x); L.r = Math.max(L.r, b.x + b.w);
      }
      c.font = `${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily}`; c.fillStyle = cs.color; c.textAlign = 'left';
      for (const L of lines) {
        const m = c.measureText(L.t), as = m.fontBoundingBoxAscent, ds = m.fontBoundingBoxDescent, y = L.y + (as ? (L.h - as - ds) / 2 + as : L.h * .78);
        if (sp && !AR.test(L.t)) { let x = L.l; for (const ch of L.t) { c.fillText(ch, x, y); x += c.measureText(ch).width + sp; } }
        else { c.direction = AR.test(L.t) ? 'rtl' : 'ltr'; c.fillText(L.t.replace(/^\s+|\s+$/g, (w) => (AR.test(L.t) ? '' : w)), L.l, y); }
      }
    }
    const q = cert.querySelector('.cx-qr canvas'), qi = cert.querySelector('.cx-qr img'), qe = qi && qi.offsetWidth ? qi : q;
    let qb = null; if (qe) { qb = box(qe.getBoundingClientRect()); c.imageSmoothingEnabled = false; c.drawImage(q || qi, qb.x, qb.y, qb.w, qb.h); }

    const doc = new window.jspdf.jsPDF({ orientation: 'landscape', unit: 'pt', format: 'a4', compress: true });
    const W = doc.internal.pageSize.getWidth(), H = doc.internal.pageSize.getHeight();
    doc.addImage(cv.toDataURL('image/jpeg', .93), 'JPEG', 0, 0, W, H);
    if (qb) doc.link(qb.x * W / 1123, qb.y * H / 794, 260, qb.h * H / 794, { url: vurl });
    doc.setProperties({ title, author: 'Biosyn Eg', subject: 'Certificate of completion' });
    return doc.output('blob');
  }

  async function page() {
    const stage = $('[data-stage]'), code = (new URLSearchParams(location.search).get('c') || '').trim().toUpperCase();
    const fail = (t, s) => { stage.innerHTML = `<div class="bx-empty-big" style="margin:40px auto;max-width:560px"><b>${t}</b>${s}</div>`; };
    if (!/^[A-Z0-9]{6,20}$/.test(code)) return fail('رابط الشهادة غير مكتمل', 'افتح الشهادة من لوحة حسابك، أو <a class="bx-link" href="verify.html">تحقق برقم الشهادة</a>.');
    let r;
    try { r = await sb.rpc('verify_certificate', { p_code: code }); } catch (e) { return fail('تعذّر تحميل الشهادة', esc(arErr(e))); }
    if (!r || !r.code) return fail('لم نجد شهادة بهذا الرقم', 'تأكد من الرابط، أو <a class="bx-link" href="verify.html">تحقق برقم الشهادة</a>.');
    const url = new URL('certificate.html?c=' + r.code, location.href).href;
    document.title = `${r.name || 'Certificate'} · ${r.course} | Biosyn Eg`;
    render(stage, r, new URL('verify.html?c=' + r.code, location.href).href);
    addEventListener('resize', () => fit(stage));

    const bar = $('[data-bar]'); bar.hidden = false;
    $('[data-sub]', bar).innerHTML = `✓ شهادة صحيحة صادرة من Biosyn Eg · رقم <span class="bs-latin" dir="ltr">${esc(r.code)}</span>`;
    $('[data-print]', bar).onclick = () => window.print();
    $('[data-pdf]', bar).onclick = async (e) => {
      const b = e.currentTarget, t = b.textContent; b.disabled = true; b.textContent = 'جارٍ تجهيز الملف…';
      try {
        const blob = await pdf($('.cx-cert', stage), document.title, new URL('verify.html?c=' + r.code, location.href).href), a = document.createElement('a');
        a.href = URL.createObjectURL(blob); a.download = `Biosyn-certificate-${r.code}.pdf`; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000);
      } catch (x) { window.print(); }
      b.disabled = false; b.textContent = t;
    };
    if (new URLSearchParams(location.search).get('new')) { history.replaceState(null, '', url); $('[data-new]').hidden = false; }
    $('[data-copy]', bar).onclick = async () => { try { await navigator.clipboard.writeText(url); ui.toast('تم نسخ رابط الشهادة.'); } catch { ui.toast(url); } };
    const iss = new Date(r.issued_at);
    $('[data-li]', bar).href = 'https://www.linkedin.com/profile/add?' + new URLSearchParams({ startTask: 'CERTIFICATION_NAME', name: r.course, organizationName: 'Biosyn Eg', issueYear: iss.getFullYear(), issueMonth: iss.getMonth() + 1, certUrl: url, certId: r.code });

    // the owner fixes a missing printed name once (it is frozen after that)
    if (!r.name && sb.user) {
      await sb.auth.ready;
      const mine = await sb.get('certificates', { select: 'id', code: 'eq.' + r.code, user_id: 'eq.' + sb.user.id }).catch(() => []);
      if (mine[0]) {
        const fx = $('[data-fix]'); fx.hidden = false;
        fx.innerHTML = `<b>اكتب اسمك كما تحب أن يظهر على الشهادة</b><p style="margin:6px 0 0">يُفضّل بالإنجليزي كما في جواز السفر. الاسم يُثبَّت بعد الحفظ ولا يمكن تغييره إلا عن طريق الدعم.</p>
          <form novalidate><input class="bx-input" dir="auto" maxlength="80" placeholder="Ahmed Mohamed Ali" aria-label="الاسم على الشهادة"><button class="bs-btn bs-btn-primary" type="submit">حفظ الاسم</button></form><div class="bx-formmsg" aria-live="polite"></div>`;
        $('form', fx).onsubmit = async (e) => {
          e.preventDefault(); const v = $('input', fx).value.trim(), m = $('.bx-formmsg', fx);
          if (v.split(/\s+/).length < 2) { m.className = 'bx-formmsg err'; m.textContent = 'اكتب اسمك بالكامل (اسمين على الأقل).'; return; }
          try { await sb.rpc('set_certificate_name', { p_cert: mine[0].id, p_name: v }); fx.hidden = true; r.name = v; render(stage, r, new URL('verify.html?c=' + r.code, location.href).href); ui.toast('تم تثبيت الاسم على الشهادة ✓'); }
          catch (err) { m.className = 'bx-formmsg err'; m.textContent = arErr(err); }
        };
      }
    }
  }
  window.BiosynPages = window.BiosynPages || {};
  window.BiosynPages.certificate = page;
  window.BiosynCert = { render, fit };
})();
