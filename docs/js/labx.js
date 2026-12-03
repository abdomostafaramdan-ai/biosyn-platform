/* Admin → «LabX»: how labx.biosyneg.com is being used — visitors, NCBI/PubMed searches,
   LabX AI questions and docking runs. Data: labx_admin_stats() over the labx_events table. */
(function () {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const D = window.Dash;
  const n = (v) => Number(v || 0).toLocaleString('en-US');
  const pct = (a, b) => (b ? Math.round((a / b) * 100) : 0);
  const RANGES = [[7, 'آخر 7 أيام'], [30, 'آخر 30 يومًا'], [90, 'آخر 3 شهور'], [365, 'هذه السنة']];
  const KIND = { search: 'بحث', ai: 'سؤال AI', analysis: 'تشغيل إرساء', open: 'فتح نتيجة', visit: 'زيارة' };
  const DBN = { pubmed: 'PubMed', pmc: 'PMC', gene: 'Gene', protein: 'Protein', nuccore: 'Nucleotide', structure: 'Structure', taxonomy: 'Taxonomy', pccompound: 'PubChem', ai: 'LabX AI', '': '—' };
  const when = (t) => { const d = new Date(t), m = Math.round((Date.now() - d) / 60000);
    return m < 1 ? 'الآن' : m < 60 ? `منذ ${m} د` : m < 1440 ? `منذ ${Math.round(m / 60)} س` : d.toLocaleDateString('ar-EG', { day: 'numeric', month: 'short', timeZone: 'Africa/Cairo' }); };
  const delta = (now, prev) => {
    if (!prev) return now ? 'بداية القياس' : '';
    const p = Math.round(((now - prev) / prev) * 100);
    return `${p > 0 ? '▲' : p < 0 ? '▼' : '='} ${Math.abs(p)}% عن الفترة السابقة`;
  };

  // visitors bars + searches line + AI dots
  function chart(series) {
    if (!series.length) return '';
    const W = 760, H = 210, P = 28, max = Math.max(...series.map((s) => Math.max(s.visitors, s.searches)), 1);
    const bw = (W - P * 2) / series.length, y = (v) => H - P - (v / max) * (H - P * 2);
    const step = Math.max(1, Math.ceil(series.length / 12));
    const bars = series.map((s, i) => `<g><rect x="${(P + i * bw + bw * 0.18).toFixed(1)}" y="${y(s.visitors).toFixed(1)}" width="${Math.max(2, bw * 0.64).toFixed(1)}" height="${(H - P - y(s.visitors)).toFixed(1)}" rx="3" class="tx-bar"><title>${s.d}: ${n(s.visitors)} زائر · ${n(s.searches)} بحث · ${n(s.ai)} سؤال AI · ${n(s.analyses)} تشغيل</title></rect>${i % step === 0 ? `<text x="${(P + i * bw + bw / 2).toFixed(1)}" y="${H - 8}" text-anchor="middle" class="tx-ax">${s.d.slice(8)}/${s.d.slice(5, 7)}</text>` : ''}</g>`).join('');
    const line = series.map((s, i) => `${i ? 'L' : 'M'}${(P + i * bw + bw / 2).toFixed(1)},${y(s.searches).toFixed(1)}`).join(' ');
    const dots = series.filter((s) => s.ai).map((s, i0, a) => { const i = series.indexOf(s); return `<circle cx="${(P + i * bw + bw / 2).toFixed(1)}" cy="${y(s.ai).toFixed(1)}" r="3.5" fill="#ffc24d"><title>${s.d}: ${n(s.ai)} سؤال AI</title></circle>`; }).join('');
    return `<svg class="tx-chart" viewBox="0 0 ${W} ${H}" role="img" aria-label="استخدام LabX يوميًا">
      <line x1="${P}" x2="${W - P}" y1="${H - P}" y2="${H - P}" class="tx-grid"/><line x1="${P}" x2="${W - P}" y1="${y(max)}" y2="${y(max)}" class="tx-grid"/>
      <text x="${W - P}" y="${y(max) - 6}" text-anchor="end" class="tx-ax">${n(max)}</text>${bars}<path d="${line}" class="tx-line"/>${dots}</svg>
      <div class="tx-legend"><span><i class="tx-k1"></i>زوار</span><span><i class="tx-k2"></i>عمليات بحث</span><span><i style="background:#ffc24d"></i>أسئلة AI</span></div>`;
  }
  const bars = (rows, label, val = (r) => r.c) => {
    const total = rows.reduce((s, r) => s + Number(val(r) || 0), 0);
    return rows.length
      ? `<ul class="tx-list">${rows.map((r) => `<li><span class="tx-name" dir="auto">${label(r)}</span><span class="tx-num">${n(val(r))}<small>${pct(val(r), total)}%</small></span><i style="width:${Math.max(2, pct(val(r), total))}%"></i></li>`).join('')}</ul>`
      : '<p class="bx-hint">لا توجد بيانات في هذه الفترة.</p>';
  };
  const pmLink = (q) => `https://pubmed.ncbi.nlm.nih.gov/?term=${encodeURIComponent(q)}`;

  window.labxDashboard = async function (main) {
    let days = 30, timer = null;
    const draw = async () => {
      let d;
      try { d = await sb.rpc('labx_admin_stats', { p_days: days }); }
      catch (e) { main.innerHTML = `<div class="bx-formmsg err">${esc(arErr(e))}</div>`; return; }
      const k = d.kpi, st = d.settings;
      const topDb = (d.dbs || []).filter((x) => x.db && x.db !== 'ai');
      main.innerHTML = `
        <div class="tx-head">
          <div><p class="bx-hint" style="margin:0"><span class="bx-live"><i></i></span> استخدام <a class="bx-link" href="https://labx.biosyneg.com/" target="_blank" rel="noopener">labx.biosyneg.com</a> · بتوقيت القاهرة · يتحدّث كل دقيقة</p></div>
          <div class="tx-ranges" role="group" aria-label="الفترة">${RANGES.map(([v, t]) => `<button type="button" class="bx-chip" data-d="${v}" aria-pressed="${v === days}">${t}</button>`).join('')}</div>
        </div>
        <div class="bx-stats tx-kpis">
          ${D.stat('متواجدون الآن', n(k.online), 'آخر 5 دقائق')}
          ${D.stat('زوار اليوم', n(k.today_visitors), 'من منتصف الليل')}
          ${D.stat('زوار الفترة', n(k.visitors), delta(k.visitors, k.visitors_prev))}
          ${D.stat('عمليات بحث', n(k.searches), delta(k.searches, k.searches_prev))}
          ${D.stat('أسئلة LabX AI', n(k.ai), delta(k.ai, k.ai_prev))}
          ${D.stat('تشغيلات إرساء', n(k.analyses), delta(k.analyses, k.analyses_prev))}
        </div>
        ${D.panel('الاستخدام يوميًا', chart(d.series || []))}
        <div class="tx-grid2">
          ${D.panel('أكثر ما يبحث عنه الزوار', bars((d.top || []).slice(0, 12), (r) => `<a class="bx-link" href="${pmLink(r.q)}" target="_blank" rel="noopener" dir="auto">${esc(r.q)}</a>`))}
          ${D.panel('قواعد البيانات المستخدمة', bars(topDb, (r) => esc(DBN[r.db] || r.db)))}
        </div>
        <div class="tx-grid2">
          ${D.panel('من أين يأتي الزوار', bars(d.refs || [], (r) => (r.ref === 'direct' ? 'مباشر / بدون مصدر' : esc(r.ref))))}
          ${D.panel('لغة الصفحة', bars(d.langs || [], (r) => (r.lang === 'en' ? 'الإنجليزية' : 'العربية')))}
        </div>
        ${D.panel('بحث بلا نتائج — فرص محتوى', (d.zero_q || []).length
          ? `<p class="bx-hint" style="margin-top:0">كلمات بحث لم تُرجع أي نتيجة. لو تكررت، غالبًا الزائر بيكتبها بالعربي أو بصيغة غير علمية، وده يستاهل مقال أو دليل على المنصة.</p>${D.table(['الكلمة', 'قاعدة البيانات', 'عدد المرات'], (d.zero_q || []).map((r) => [`<span dir="auto">${esc(r.q)}</span>`, esc(DBN[r.db] || r.db), n(r.c)]))}`
          : '<div class="bx-empty-big"><b>كل عمليات البحث رجّعت نتائج</b>ما فيش كلمات فشلت في هذه الفترة.</div>')}
        ${D.panel('أسئلة LabX AI الأخيرة', (d.ai_recent || []).length
          ? D.table(['السؤال', 'المصادر', 'الزمن', 'متى'], (d.ai_recent || []).map((r) => [
              `<span dir="auto">${esc(r.q)}</span>`,
              r.n ? n(r.n) + ' بحث' : '<span style="color:#f5b84a">بدون إجابة</span>',
              r.ms ? (r.ms / 1000).toFixed(1) + ' ث' : '—', when(r.at)]))
          : '<div class="bx-empty-big"><b>لا توجد أسئلة بعد</b>أول سؤال يتسأل في LabX AI هيظهر هنا.</div>',
          `<span class="bx-hint">متوسط زمن الإجابة: ${k.avg_ai_ms ? (k.avg_ai_ms / 1000).toFixed(1) + ' ث' : '—'}${k.ai_failed ? ` · ${n(k.ai_failed)} سؤال بدون إجابة` : ''}</span>`)}
        ${(d.pdbs || []).length ? D.panel('البنى التي شُغّل عليها إرساء', D.table(['كود البنية (PDB)', 'عدد التشغيلات', 'مركّبات'], (d.pdbs || []).map((r) => [`<a class="bx-link" href="https://www.rcsb.org/structure/${encodeURIComponent(r.q)}" target="_blank" rel="noopener" dir="ltr">${esc(r.q)}</a>`, n(r.c), n(r.compounds)]))) : ''}
        ${D.panel('إعدادات LabX AI', `
          <p class="bx-hint" style="margin-top:0">LabX AI بيحوّل سؤال الزائر لاستعلام PubMed، يقرأ الملخصات، ويكتب إجابة بمصادر. كل سؤال بيستهلك من الحصة المجانية لمفتاح Gemini نفسه المستخدم في مساعد الدعم.</p>
          <form id="lxSet" class="bx-form" style="max-width:520px">
            <label class="bx-check"><input type="checkbox" id="lxOn" ${st.ai_enabled ? 'checked' : ''}> تشغيل LabX AI على الموقع</label>
            <div class="bx-field"><label for="lxDay">الحد اليومي للزائر الواحد</label><input class="bx-input" id="lxDay" type="number" min="1" max="500" value="${st.ai_daily_limit}"></div>
            <div class="bx-field"><label for="lxAll">الحد اليومي لكل الزوار</label><input class="bx-input" id="lxAll" type="number" min="10" max="20000" value="${st.ai_global_limit}">
              <small class="bx-hint">استُهلك اليوم: ${n(st.ai_used_today)} من ${n(st.ai_global_limit)}. لما يخلص، الزائر يشوف رسالة إن الحد اتملّى ويفضل البحث العادي شغال.</small></div>
            <button class="bx-btn" type="submit">حفظ الإعدادات</button><span id="lxMsg" class="bx-hint"></span>
          </form>`)}
        ${D.panel('آخر النشاط', D.table(['النوع', 'التفاصيل', 'قاعدة البيانات', 'النتائج', 'متى'], (d.recent || []).map((r) => [
          esc(KIND[r.kind] || r.kind), `<span dir="auto">${esc(r.q || '—')}</span>`, esc(DBN[r.db] || r.db || '—'),
          r.n == null ? '—' : n(r.n), when(r.at)]), 'لا يوجد نشاط بعد'))}`;

      $$('[data-d]', main).forEach((b) => b.addEventListener('click', () => { days = +b.dataset.d; draw(); }));
      const f = $('#lxSet', main);
      if (f) f.addEventListener('submit', async (e) => {
        e.preventDefault();
        const msg = $('#lxMsg', main), btn = $('button', f);
        btn.disabled = true; msg.textContent = 'جارٍ الحفظ…';
        try {
          await sb.rpc('labx_admin_settings', { p_ai_enabled: $('#lxOn', main).checked, p_daily: +$('#lxDay', main).value, p_global: +$('#lxAll', main).value });
          msg.textContent = 'اتحفظ ✓';
        } catch (err) { msg.textContent = arErr(err); }
        btn.disabled = false;
      });
    };
    await draw();
    timer = setInterval(() => { if (document.body.contains(main)) draw(); else clearInterval(timer); }, 60000);
  };
})();
